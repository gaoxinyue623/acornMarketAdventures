## 本地存档管理器（Autoload: SaveManager）
## 负责将当前天数、全局难度、双货币与金库流水、六维能力雷达数据序列化为 JSON 持久化至 user://acorn_save.json。
## 注意：作为 Autoload 单例挂载时，不声明同名 class_name，避免 Godot 4 单例命名冲突。
extends Node

## 本地存档文件路径（Godot user:// 跨平台沙盒持久化目录）
const SAVE_FILE_PATH: String = "user://acorn_save.json"

## 存档数据结构版本号（便于后续版本平滑迁移扩展）
const SAVE_VERSION: int = 1

## 是否正在执行读档恢复（读档期间屏蔽信号触发的自动回写，避免无效重复落盘）
var _is_loading: bool = false

## 当前帧是否已排队静默自动存档（合并同一帧内的多次信号触发）
var _auto_save_queued: bool = false


func _ready() -> void:
	EventBus.day_advanced.connect(_on_day_advanced)
	EventBus.minigame_finished.connect(_on_minigame_finished)


# ==============================================================================
# 核心公开接口：存档 / 读档 / 检测 / 删除
# ==============================================================================

## 将当前游戏进度序列化为 JSON 并写入 user://acorn_save.json
func save_game() -> bool:
	var save_data: Dictionary = {
		"version": SAVE_VERSION,
		"saved_at_unix": int(Time.get_unix_time_from_system()),
		"current_day": EconomyManager.get_current_day(),
		"difficulty": EventBus.global_difficulty,
		"economy": EconomyManager.export_save_data(),
		"inventory": InventoryManager.export_save_data(),
		"market": _build_market_payload(),
		"analytics": AnalyticsManager.export_save_data(),
	}

	var json_text: String = JSON.stringify(save_data, "\t")
	var file: FileAccess = FileAccess.open(SAVE_FILE_PATH, FileAccess.WRITE)
	if file == null:
		push_error(
			"[SaveManager] 写入存档失败，无法打开路径 '%s'，错误码: %d"
			% [SAVE_FILE_PATH, FileAccess.get_open_error()]
		)
		return false

	file.store_string(json_text)
	file.flush()
	return true


## 组装 market 存档段：除持久新闻效应外，明确落盘“当日新闻 today_news”与“当日物价 current_prices”，
## 保证读档后晨报弹窗与商店价格与存档时完全一致（不再重新随机抽取）。
func _build_market_payload() -> Dictionary:
	var payload: Dictionary = MarketManager.export_save_data()

	# 双保险：即使 MarketManager 日后调整导出结构，也确保这两个字段一定写入存档
	if not payload.has("today_news"):
		payload["today_news"] = MarketManager.get_today_news()
	if not payload.has("current_prices"):
		payload["current_prices"] = MarketManager.get_all_prices()
	return payload


## 从 user://acorn_save.json 读取并恢复游戏状态；成功返回 true，失败或无存档返回 false
func load_game() -> bool:
	if not has_save():
		push_warning("[SaveManager] 未检测到本地存档文件: %s" % SAVE_FILE_PATH)
		return false

	var file: FileAccess = FileAccess.open(SAVE_FILE_PATH, FileAccess.READ)
	if file == null:
		push_error(
			"[SaveManager] 读取存档失败，无法打开路径 '%s'，错误码: %d"
			% [SAVE_FILE_PATH, FileAccess.get_open_error()]
		)
		return false

	var raw_text: String = file.get_as_text()
	if raw_text.strip_edges().is_empty():
		push_warning("[SaveManager] 存档文件内容为空: %s" % SAVE_FILE_PATH)
		return false

	var json := JSON.new()
	var parse_err: Error = json.parse(raw_text)
	if parse_err != OK or typeof(json.data) != TYPE_DICTIONARY:
		push_error(
			"[SaveManager] 存档 JSON 解析失败（行 %d）: %s"
			% [json.get_error_line(), json.get_error_message()]
		)
		return false

	var data: Dictionary = json.data
	_is_loading = true

	var loaded_day: int = maxi(1, int(data.get("current_day", 1)))
	var loaded_difficulty: int = clampi(int(data.get("difficulty", 1)), 1, 3)

	# 兼容嵌套结构 ("economy" / "analytics") 与顶层扁平字段兜底
	var economy_payload: Dictionary = (
		data.get("economy", data) if typeof(data.get("economy", data)) == TYPE_DICTIONARY else {}
	)
	var analytics_payload: Dictionary = (
		data.get("analytics", data) if typeof(data.get("analytics", data)) == TYPE_DICTIONARY else {}
	)
	var market_payload: Dictionary = (
		data.get("market", {}) if typeof(data.get("market", {})) == TYPE_DICTIONARY else {}
	)
	# 背包：旧存档没有该字段时按空背包处理（restore_save_data 内部会做好类型兜底）
	var inventory_payload: Dictionary = (
		data.get("inventory", {}) if typeof(data.get("inventory", {})) == TYPE_DICTIONARY else {}
	)

	EventBus.set_global_difficulty(loaded_difficulty)
	EconomyManager.restore_save_data(economy_payload, loaded_day)
	InventoryManager.restore_save_data(inventory_payload)
	_restore_market_section(market_payload, loaded_day)
	AnalyticsManager.restore_save_data(analytics_payload)

	_is_loading = false
	return true


## 恢复集市段（当日新闻 + 物价）。
## 向后兼容：早期存档可能没有 market / today_news / current_prices 字段，
## 此时不报错、按存档天数重新生成一条今日新闻与对应物价。
func _restore_market_section(market_payload: Dictionary, loaded_day: int) -> void:
	var has_news: bool = _is_valid_dict_payload(market_payload.get("today_news", null))
	var has_prices: bool = _is_valid_dict_payload(market_payload.get("current_prices", null))

	if not has_news or not has_prices:
		push_warning(
			"[SaveManager] 存档缺少当日新闻/物价字段（旧版存档），已按第 %d 天重新生成当日行情"
			% loaded_day
		)
		MarketManager.restore_save_data({}, loaded_day)
		return

	MarketManager.restore_save_data(market_payload, loaded_day)


## 判断存档字段是否为“非空字典”（用于识别旧存档缺失或字段损坏的情况）
func _is_valid_dict_payload(raw: Variant) -> bool:
	if typeof(raw) != TYPE_DICTIONARY:
		return false
	return not (raw as Dictionary).is_empty()


## 检查本地是否存在有效（非空）存档文件
func has_save() -> bool:
	if not FileAccess.file_exists(SAVE_FILE_PATH):
		return false
	var file: FileAccess = FileAccess.open(SAVE_FILE_PATH, FileAccess.READ)
	if file == null:
		return false
	return file.get_length() > 2


## 删除本地存档文件 user://acorn_save.json
func delete_save() -> void:
	if not FileAccess.file_exists(SAVE_FILE_PATH):
		return

	var abs_path: String = ProjectSettings.globalize_path(SAVE_FILE_PATH)
	var err: Error = DirAccess.remove_absolute(abs_path)
	if err != OK:
		push_warning("[SaveManager] 删除存档文件失败，路径: %s，错误码: %d" % [abs_path, err])


## 读取存档摘要信息（供主菜单悬停提示使用，不污染当前运行时状态）
func peek_save_summary() -> Dictionary:
	if not has_save():
		return {}

	var file: FileAccess = FileAccess.open(SAVE_FILE_PATH, FileAccess.READ)
	if file == null:
		return {}

	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK or typeof(json.data) != TYPE_DICTIONARY:
		return {}

	var data: Dictionary = json.data
	var econ: Dictionary = data.get("economy", {}) if typeof(data.get("economy", {})) == TYPE_DICTIONARY else {}
	return {
		"current_day": maxi(1, int(data.get("current_day", 1))),
		"difficulty": clampi(int(data.get("difficulty", 1)), 1, 3),
		"acorns": int(econ.get("acorns", 0)),
		"vault_savings": int(econ.get("vault_savings", 0)),
	}


# ==============================================================================
# 自动静默存档回调（延迟至帧末执行，确保同信号链上的奖励发放与天数刷新均已完成）
# ==============================================================================

func _on_day_advanced(_new_day: int) -> void:
	if _is_loading:
		return
	_queue_silent_auto_save()


func _on_minigame_finished(_result: Dictionary) -> void:
	if _is_loading:
		return
	_queue_silent_auto_save()


func _queue_silent_auto_save() -> void:
	if _auto_save_queued:
		return
	_auto_save_queued = true
	_flush_silent_auto_save.call_deferred()


func _flush_silent_auto_save() -> void:
	_auto_save_queued = false
	if _is_loading:
		return
	save_game()
