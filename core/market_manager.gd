## 每日晨报与动态物价管理器（Autoload: MarketManager）
## 负责加载奇幻森林晨报事件，监听 EventBus.day_advanced 自动抽取当日新闻、
## 叠加多日持续效应与 ±8% 日常微幅波动，计算集市商品实时价格并广播刷新信号。
## 注意：作为 Autoload 单例挂载时，不声明同名 class_name，避免 Godot 4 单例命名冲突。
extends Node

## 晨报数据配置路径
const DAILY_NEWS_JSON_PATH: String = "res://data/events/daily_news.json"

## 集市标识（广播 EventBus.market_price_updated 时传入）
const MARKET_ID: String = "acorn_market"

## 日常微幅随机波动幅度（±8%）
const DAILY_FLUCTUATION_RATIO: float = 0.08

## 多日新闻叠加后的总倍率安全区间，防止物价极端失真
const MIN_COMBINED_MODIFIER: float = 0.45
const MAX_COMBINED_MODIFIER: float = 2.25

## 集市核心商品基准价（单位：普通橡果）
const BASE_PRICES: Dictionary = {
	"flour": 12,
	"honey": 20,
	"herb": 18,
	"torch": 15,
	"cloak": 40,
	"amber": 65,
}

## 商品中文展示名称映射
const ITEM_NAMES: Dictionary = {
	"flour": "面粉",
	"honey": "蜂蜜",
	"herb": "森林草药",
	"torch": "火把",
	"cloak": "暖绒披风",
	"amber": "古树琥珀",
}

## 当日各商品实际价格：{ "flour": int, ... }
var current_prices: Dictionary = {}

## 已加载的晨报事件池
var _news_catalog: Array[Dictionary] = []

## 当日晨报新闻字典
var _today_news: Dictionary = {}

## 正在生效中的新闻条目（支持 duration_days 1~2 天）：[{ "news": Dictionary, "remaining_days": int }]
var _active_effects: Array[Dictionary] = []

## 上一次抽取的新闻 ID（用于避免连续两天抽到同一条新闻）
var _last_news_id: String = ""

## 当前已同步的游戏内天数
var _current_day: int = 1

## 独立随机数生成器
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	_load_daily_news_catalog()
	EventBus.day_advanced.connect(_on_day_advanced)
	_initialize_day_one_market()


# ==============================================================================
# 对外公开查询与控制接口
# ==============================================================================

## 查询指定商品当日实际价格（若未收录则返回基准价或 1）
func get_price(item_id: String) -> int:
	if current_prices.has(item_id):
		return maxi(1, int(current_prices[item_id]))
	if BASE_PRICES.has(item_id):
		return maxi(1, int(BASE_PRICES[item_id]))
	push_warning("[MarketManager] 查询未知商品价格: %s" % item_id)
	return 1


## 查询指定商品基准价
func get_base_price(item_id: String) -> int:
	if BASE_PRICES.has(item_id):
		return maxi(1, int(BASE_PRICES[item_id]))
	return 1


## 查询指定商品相对基准价的涨跌百分比（例如 +25.0 表示上涨 25.0%，-15.0 表示下跌 15.0%）
## 方便 UI 直接根据正负值显示红/绿箭头与百分比文本
func get_price_trend(item_id: String) -> float:
	if not BASE_PRICES.has(item_id):
		return 0.0
	var base_price: int = maxi(1, int(BASE_PRICES[item_id]))
	var today_price: int = get_price(item_id)
	var pct: float = (float(today_price - base_price) / float(base_price)) * 100.0
	return snappedf(pct, 0.1)


## 获取今日晨报新闻字典的只读副本
func get_today_news() -> Dictionary:
	return _today_news.duplicate(true)


## 获取当前所有仍在生效中的新闻事件列表（含 2 天持续事件的第 2 天余波）
func get_active_news_effects() -> Array[Dictionary]:
	return _active_effects.duplicate(true)


## 获取所有受管商品的今日价格快照字典
func get_all_prices() -> Dictionary:
	return current_prices.duplicate()


## 获取商品中文展示名称
func get_item_name(item_id: String) -> String:
	return str(ITEM_NAMES.get(item_id, item_id))


## 重置集市为第 1 天初始状态（用于主菜单开启全新冒险）
func reset_market() -> void:
	_current_day = 1
	_last_news_id = ""
	_today_news.clear()
	_active_effects.clear()
	current_prices.clear()
	_initialize_day_one_market()


## 导出供 SaveManager 序列化的晨报与物价快照
func export_save_data() -> Dictionary:
	return {
		"current_day": _current_day,
		"last_news_id": _last_news_id,
		"today_news": _today_news.duplicate(true),
		"active_effects": _active_effects.duplicate(true),
		"current_prices": current_prices.duplicate(true),
	}


## 从存档字典恢复晨报与当日物价（兼容旧存档缺少 market 字段的情况）
func restore_save_data(data: Dictionary, restored_day: int = 1) -> void:
	_current_day = maxi(1, restored_day)
	if data.is_empty() or not data.has("current_prices"):
		_last_news_id = ""
		_active_effects.clear()
		_advance_market_for_day(_current_day, false)
		return

	_last_news_id = str(data.get("last_news_id", ""))
	var raw_today: Variant = data.get("today_news", {})
	_today_news = raw_today.duplicate(true) if typeof(raw_today) == TYPE_DICTIONARY else {}

	_active_effects.clear()
	var raw_effects: Variant = data.get("active_effects", [])
	if typeof(raw_effects) == TYPE_ARRAY:
		for entry: Variant in raw_effects:
			if typeof(entry) == TYPE_DICTIONARY:
				_active_effects.append((entry as Dictionary).duplicate(true))

	current_prices.clear()
	var raw_prices: Variant = data.get("current_prices", {})
	var parsed_prices: Dictionary = raw_prices if typeof(raw_prices) == TYPE_DICTIONARY else {}
	for item_id: String in BASE_PRICES.keys():
		var fallback_price: int = int(BASE_PRICES[item_id])
		current_prices[item_id] = maxi(1, int(parsed_prices.get(item_id, fallback_price)))

	EventBus.market_price_updated.emit(MARKET_ID)


# ==============================================================================
# 内部新闻加载、抽取与物价计算逻辑
# ==============================================================================

func _load_daily_news_catalog() -> void:
	_news_catalog.clear()
	if not FileAccess.file_exists(DAILY_NEWS_JSON_PATH):
		push_warning("[MarketManager] 未找到晨报配置文件: %s" % DAILY_NEWS_JSON_PATH)
		return

	var file: FileAccess = FileAccess.open(DAILY_NEWS_JSON_PATH, FileAccess.READ)
	if file == null:
		push_error("[MarketManager] 无法读取晨报配置文件: %s" % DAILY_NEWS_JSON_PATH)
		return

	var json := JSON.new()
	var err: Error = json.parse(file.get_as_text())
	if err != OK or typeof(json.data) != TYPE_DICTIONARY:
		push_error(
			"[MarketManager] 晨报 JSON 解析失败（行 %d）: %s"
			% [json.get_error_line(), json.get_error_message()]
		)
		return

	var root_data: Dictionary = json.data
	var raw_list: Variant = root_data.get("news_events", [])
	if typeof(raw_list) != TYPE_ARRAY:
		push_warning("[MarketManager] daily_news.json 缺少 news_events 数组")
		return

	for raw_item: Variant in raw_list:
		if typeof(raw_item) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = raw_item
		var news_id: String = str(entry.get("id", "")).strip_edges()
		if news_id.is_empty():
			continue
		var normalized_mods: Dictionary = {}
		var raw_mods: Variant = entry.get("price_modifiers", {})
		if typeof(raw_mods) == TYPE_DICTIONARY:
			for k: Variant in (raw_mods as Dictionary).keys():
				normalized_mods[str(k)] = maxf(0.1, float((raw_mods as Dictionary)[k]))

		_news_catalog.append({
			"id": news_id,
			"title": str(entry.get("title", "集市日常播报")),
			"content": str(entry.get("content", "")),
			"price_modifiers": normalized_mods,
			"duration_days": clampi(int(entry.get("duration_days", 1)), 1, 2),
			"insight_hint": str(entry.get("insight_hint", "")),
		})


func _initialize_day_one_market() -> void:
	var init_day: int = maxi(1, EconomyManager.get_current_day())
	_advance_market_for_day(init_day, false)


func _on_day_advanced(new_day: int) -> void:
	if _is_save_restoring():
		return
	_advance_market_for_day(maxi(1, new_day), true)


func _advance_market_for_day(target_day: int, emit_update_signal: bool) -> void:
	_current_day = target_day

	# 1. 递减既有持续新闻剩余天数，移除已到期条目
	var retained_effects: Array[Dictionary] = []
	for effect: Dictionary in _active_effects:
		var rem: int = int(effect.get("remaining_days", 1)) - 1
		if rem > 0:
			var updated_effect: Dictionary = effect.duplicate(true)
			updated_effect["remaining_days"] = rem
			retained_effects.append(updated_effect)
	_active_effects = retained_effects

	# 2. 随机抽取今日 1 条不重复晨报（严格避免与昨日连续重复）
	var picked_news: Dictionary = _pick_non_repeating_news()
	if not picked_news.is_empty():
		_last_news_id = str(picked_news.get("id", ""))
		_today_news = picked_news.duplicate(true)
		_today_news["day"] = _current_day
		_active_effects.append({
			"news": _today_news.duplicate(true),
			"remaining_days": clampi(int(_today_news.get("duration_days", 1)), 1, 2),
		})
	else:
		_today_news = {
			"id": "calm_market_day",
			"day": _current_day,
			"title": "橡果集市风和日丽的一天",
			"content": "清晨的微风拂过橡果广场，各家摊位照常开张迎客。今日林间暂无特殊大事件传出，正是比价挑货的好时机。",
			"price_modifiers": {},
			"duration_days": 1,
			"insight_hint": "#预算控制",
		}

	# 3. 重新计算所有商品当日价格（新闻倍率 + ±8% 微幅波动，保底 >= 1）
	_recalculate_daily_prices()

	# 4. 通知商店与集市 UI 刷新
	if emit_update_signal:
		EventBus.market_price_updated.emit(MARKET_ID)


func _pick_non_repeating_news() -> Dictionary:
	if _news_catalog.is_empty():
		return {}
	if _news_catalog.size() == 1:
		return _news_catalog[0]

	var active_ids: Dictionary = {}
	for effect: Dictionary in _active_effects:
		var news_dict: Dictionary = effect.get("news", {})
		var eid: String = str(news_dict.get("id", ""))
		if not eid.is_empty():
			active_ids[eid] = true

	# 优先避开昨日新闻和仍在生效的多日新闻；若候选不足则仅避开昨日新闻
	var preferred_candidates: Array[Dictionary] = []
	var non_repeat_candidates: Array[Dictionary] = []

	for item: Dictionary in _news_catalog:
		var item_id: String = str(item.get("id", ""))
		if item_id == _last_news_id:
			continue
		non_repeat_candidates.append(item)
		if not active_ids.has(item_id):
			preferred_candidates.append(item)

	var pool: Array[Dictionary] = preferred_candidates if not preferred_candidates.is_empty() else non_repeat_candidates
	if pool.is_empty():
		pool = _news_catalog

	var chosen_idx: int = _rng.randi_range(0, pool.size() - 1)
	return pool[chosen_idx]


func _recalculate_daily_prices() -> void:
	for item_id: String in BASE_PRICES.keys():
		var base_price: int = maxi(1, int(BASE_PRICES[item_id]))
		var combined_modifier: float = 1.0

		for effect: Dictionary in _active_effects:
			var news_dict: Dictionary = effect.get("news", {})
			var mods: Dictionary = news_dict.get("price_modifiers", {})
			if mods.has(item_id):
				combined_modifier *= float(mods[item_id])

		combined_modifier = clampf(combined_modifier, MIN_COMBINED_MODIFIER, MAX_COMBINED_MODIFIER)
		var daily_fluctuation: float = _rng.randf_range(
			1.0 - DAILY_FLUCTUATION_RATIO,
			1.0 + DAILY_FLUCTUATION_RATIO
		)
		var computed_price: int = roundi(float(base_price) * combined_modifier * daily_fluctuation)
		current_prices[item_id] = maxi(1, computed_price)


func _is_save_restoring() -> bool:
	var save_mgr: Node = get_node_or_null("/root/SaveManager")
	if save_mgr != null and "_is_loading" in save_mgr:
		return bool(save_mgr.get("_is_loading"))
	return false
