## 《橡果集市奇遇记》动态杂货铺弹窗脚本
## 继承自 Control，作为弹窗挂载于 MinigameLayer 下；
## 实时读取 MarketManager 当日物价与 InventoryManager 持仓成本，
## 支持买入 / 卖出，并在浮盈卖出时产出 #机会成本、#预算控制 思维手账埋点。
## 注意：作为场景根节点挂载时使用 class_name，供 UIManager 的 has_method 分支识别。
class_name ShopPanel
extends Control

# ==============================================================================
# 货架商品配置
# ==============================================================================

## 货架展示顺序（与 MarketManager.BASE_PRICES 的六种集市商品一一对应）
const ITEM_ORDER: Array[String] = ["flour", "honey", "herb", "torch", "cloak", "amber"]

## 商品分类标签：必需 = 维持生活的基础物资，贸易 = 适合低买高卖的进阶货物
const ITEM_CATEGORY: Dictionary = {
	"flour": "必需",
	"honey": "贸易",
	"herb": "必需",
	"torch": "必需",
	"cloak": "贸易",
	"amber": "贸易",
}

## 跌价达到该阈值（百分比）时买入即判定为“抄底”
const DIP_BUY_TREND_THRESHOLD: float = -10.0

## 浮盈卖出奖励的思维手账标签与分值
const TAG_OPPORTUNITY_COST: String = "#机会成本"
const TAG_BUDGET_CONTROL: String = "#预算控制"
const OPPORTUNITY_COST_POINTS: int = 5
const BUDGET_CONTROL_POINTS: int = 3

## 成交音效（与 assets/audio/README.md 中约定的商店购买音效一致）
const TRADE_SFX_PATH: String = "res://assets/audio/sfx/shop_buy.wav"

# ==============================================================================
# 五色板（与 ui/theme/ui_palette.gd 完全一致，此处直接内联避免依赖全局类名缓存）
# ==============================================================================

const COLOR_INK: Color = Color(0.2902, 0.2157, 0.1569, 1.0)
const COLOR_INK_SOFT: Color = Color(0.44, 0.34, 0.25, 1.0)
const COLOR_PARCHMENT_DEEP: Color = Color(0.9608, 0.9176, 0.8235, 1.0)
const COLOR_COIN: Color = Color(0.9569, 0.7686, 0.1882, 1.0)
const COLOR_GREEN: Color = Color(0.4196, 0.6824, 0.4314, 1.0)
const COLOR_CORAL: Color = Color(0.9098, 0.4784, 0.3647, 1.0)

## 由 UIManager 传入的模块 ID、难度与上下文（关闭时原样回传给 EventBus.minigame_finished）
var game_id: String = "shop"
var _difficulty: int = 1
var _context: Dictionary = {}
var _is_closed: bool = false

## 每行商品控件的引用：{ item_id: { price, trend, position, buy, sell } }
var _rows: Dictionary = {}

## 行底板样式（所有商品行复用，避免重复建对象）
var _row_style: StyleBoxFlat = null

## 已发放过交易埋点的“天数 + 商品”组合，防止同一天对同一商品反复刷分
## 用 static 保存，面板关闭重开后仍然生效
static var _tag_awarded_keys: Dictionary = {}

@onready var _wallet_label: Label = $CenterContainer/PanelContainer/VBox/WalletLabel
@onready var _section_label: Label = $CenterContainer/PanelContainer/VBox/SectionLabel
@onready var _item_list: VBoxContainer = $CenterContainer/PanelContainer/VBox/ItemScroll/ItemList
@onready var _tip_label: Label = $CenterContainer/PanelContainer/VBox/TipLabel
@onready var _close_btn: Button = $CenterContainer/PanelContainer/VBox/BottomRow/CloseBtn
@onready var _toast_layer: Control = $ToastLayer


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_close_btn.pressed.connect(_on_close_pressed)

	# 物价 / 钱包 / 背包任一变动都实时刷新整张货架
	EventBus.market_price_updated.connect(_on_market_price_updated)
	EventBus.acorns_changed.connect(_on_acorns_changed)
	InventoryManager.inventory_changed.connect(_on_inventory_changed)

	_row_style = _make_row_style()
	_build_item_rows()
	_refresh_all()


## 兼容 UIManager 动态实例化后统一调用的启动接口
func start_game(difficulty: int = 1, context: Dictionary = {}) -> void:
	_difficulty = difficulty
	_context = context.duplicate(true)
	_refresh_all()


# ==============================================================================
# 货架动态构建
# ==============================================================================

## 清空并重建全部商品行（仅在打开面板时执行一次，后续只刷新文本）
func _build_item_rows() -> void:
	for child: Node in _item_list.get_children():
		child.queue_free()
	_rows.clear()

	for item_id: String in ITEM_ORDER:
		_item_list.add_child(_build_item_row(item_id))


## 构建单行商品卡片：名称+分类 | 单价+涨跌 | 持仓与均价 | 买入/卖出按钮
func _build_item_row(item_id: String) -> PanelContainer:
	var row := PanelContainer.new()
	row.name = "Row_%s" % item_id
	row.custom_minimum_size = Vector2(0, 56)
	row.add_theme_stylebox_override("panel", _row_style)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 10)
	row.add_child(hbox)

	# ---- 名称 + 分类标签 ----
	var name_box := VBoxContainer.new()
	name_box.custom_minimum_size = Vector2(148, 0)
	name_box.alignment = BoxContainer.ALIGNMENT_CENTER
	name_box.add_theme_constant_override("separation", 0)
	hbox.add_child(name_box)

	var name_label := Label.new()
	name_label.text = MarketManager.get_item_name(item_id)
	name_label.add_theme_color_override("font_color", COLOR_INK)
	name_label.add_theme_font_size_override("font_size", 17)
	name_box.add_child(name_label)

	var category: String = str(ITEM_CATEGORY.get(item_id, "贸易"))
	var category_label := Label.new()
	category_label.text = "[%s]" % category
	category_label.add_theme_color_override(
		"font_color",
		COLOR_GREEN if category == "必需" else COLOR_CORAL
	)
	category_label.add_theme_font_size_override("font_size", 12)
	name_box.add_child(category_label)

	# ---- 今日单价 + 涨跌标记 ----
	var price_box := VBoxContainer.new()
	price_box.custom_minimum_size = Vector2(128, 0)
	price_box.alignment = BoxContainer.ALIGNMENT_CENTER
	price_box.add_theme_constant_override("separation", 0)
	hbox.add_child(price_box)

	var price_label := Label.new()
	price_label.text = "单价 0 橡果"
	price_label.add_theme_color_override("font_color", COLOR_INK)
	price_label.add_theme_font_size_override("font_size", 16)
	price_box.add_child(price_label)

	var trend_label := Label.new()
	trend_label.text = "—"
	trend_label.add_theme_color_override("font_color", COLOR_INK_SOFT)
	trend_label.add_theme_font_size_override("font_size", 13)
	price_box.add_child(trend_label)

	# ---- 我的库存 / 买入均价 ----
	var position_label := Label.new()
	position_label.text = "持有: 0 | 均价: —"
	position_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	position_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	position_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	position_label.add_theme_color_override("font_color", COLOR_INK_SOFT)
	position_label.add_theme_font_size_override("font_size", 14)
	hbox.add_child(position_label)

	# ---- 买入 1 / 卖出 1 ----
	var buy_btn := Button.new()
	buy_btn.text = "买入 1"
	buy_btn.custom_minimum_size = Vector2(96, 40)
	buy_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	buy_btn.focus_mode = Control.FOCUS_NONE
	buy_btn.pressed.connect(_on_buy_pressed.bind(item_id))
	hbox.add_child(buy_btn)

	var sell_btn := Button.new()
	sell_btn.text = "卖出 1"
	sell_btn.custom_minimum_size = Vector2(96, 40)
	sell_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sell_btn.focus_mode = Control.FOCUS_NONE
	sell_btn.pressed.connect(_on_sell_pressed.bind(item_id))
	hbox.add_child(sell_btn)

	_rows[item_id] = {
		"price": price_label,
		"trend": trend_label,
		"position": position_label,
		"buy": buy_btn,
		"sell": sell_btn,
	}

	return row


## 商品行共用的羊皮纸卡片底：圆角 + 深棕勾线，符合全局绘本风规范
func _make_row_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = COLOR_PARCHMENT_DEEP
	style.border_color = COLOR_INK
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.content_margin_left = 12.0
	style.content_margin_right = 12.0
	style.content_margin_top = 6.0
	style.content_margin_bottom = 6.0
	return style


# ==============================================================================
# 实时刷新
# ==============================================================================

func _on_market_price_updated(_market_id: String) -> void:
	_refresh_all()


func _on_acorns_changed(_new_amount: int, _delta: int) -> void:
	_refresh_all()


func _on_inventory_changed(_item_id: String) -> void:
	_refresh_all()


## 刷新钱包、货架每一行的单价 / 涨跌 / 持仓 / 按钮可用态，以及底部提示
func _refresh_all() -> void:
	if not is_node_ready():
		return

	_wallet_label.text = "当前钱包橡果: %d" % EconomyManager.acorns
	_section_label.text = "今日货架 · 第 %d 天 · 共 %d 种商品" % [
		EconomyManager.get_current_day(),
		ITEM_ORDER.size(),
	]

	var dip_names: Array[String] = []

	for item_id: String in ITEM_ORDER:
		if not _rows.has(item_id):
			continue

		var row: Dictionary = _rows[item_id]
		var price: int = MarketManager.get_price(item_id)
		var trend: float = MarketManager.get_price_trend(item_id)
		var count: int = InventoryManager.get_count(item_id)
		var avg_cost: float = InventoryManager.get_avg_cost(item_id)

		(row["price"] as Label).text = "单价 %d 橡果" % price

		var trend_label: Label = row["trend"] as Label
		trend_label.text = _format_trend(trend)
		trend_label.add_theme_color_override("font_color", _trend_color(trend))

		(row["position"] as Label).text = _format_position(count, avg_cost)

		# 库存为 0 时禁用卖出；钱包不够时禁用买入（处理函数内仍保留余额兜底校验）
		var sell_btn: Button = row["sell"] as Button
		sell_btn.disabled = count <= 0
		var buy_btn: Button = row["buy"] as Button
		buy_btn.disabled = EconomyManager.acorns < price

		if trend <= DIP_BUY_TREND_THRESHOLD:
			dip_names.append(MarketManager.get_item_name(item_id))

	_refresh_tip(dip_names)


## 底部提示条：今日晨报头条 + 当前跌价商品的抄底提醒
func _refresh_tip(dip_names: Array[String]) -> void:
	var news_title: String = str(MarketManager.get_today_news().get("title", "")).strip_edges()
	var tip: String = "今日晨报：%s" % news_title if not news_title.is_empty() else "买卖请比一比今日单价与自己的买入均价。"

	if not dip_names.is_empty():
		tip += "　抄底提醒：%s 今日跌超 10%%，是补货的好时机！" % "、".join(PackedStringArray(dip_names))

	_tip_label.text = tip


## 涨跌文本：上涨暖红 ↑ +40%，下跌森林绿 ↓ -25%，持平为一个破折号
func _format_trend(trend: float) -> String:
	if is_zero_approx(trend):
		return "—"
	var pct_text: String = _format_percent(absf(trend))
	if trend > 0.0:
		return "↑ +%s%%" % pct_text
	return "↓ -%s%%" % pct_text


## 涨跌配色：涨 = 暖红（CORAL），跌 = 森林绿（GREEN），平 = 深棕
func _trend_color(trend: float) -> Color:
	if is_zero_approx(trend):
		return COLOR_INK_SOFT
	return COLOR_CORAL if trend > 0.0 else COLOR_GREEN


## 持仓文本：持有: 2 | 均价: 18
func _format_position(count: int, avg_cost: float) -> String:
	if count <= 0:
		return "持有: 0 | 均价: —"
	return "持有: %d | 均价: %s" % [count, _format_percent(avg_cost)]


## 数值格式化：整数去掉无意义的 “.0” 尾巴
func _format_percent(value: float) -> String:
	if is_equal_approx(value, roundf(value)):
		return "%d" % roundi(value)
	return "%.1f" % value


# ==============================================================================
# 买入 / 卖出交互
# ==============================================================================

## 买入 1 件：先校验钱包余额 -> 扣款 -> 入背包（按成交价计入加权均价）
func _on_buy_pressed(item_id: String) -> void:
	var price: int = MarketManager.get_price(item_id)
	var item_name: String = MarketManager.get_item_name(item_id)

	if EconomyManager.acorns < price:
		_set_tip(
			"橡果不够啦：%s 今日单价 %d 枚，钱包只剩 %d 枚。"
			% [item_name, price, EconomyManager.acorns],
			COLOR_CORAL
		)
		_show_toast("橡果不足", COLOR_CORAL)
		return

	if not EconomyManager.spend_acorns(price, "在杂货铺买入 1 件%s" % item_name):
		return

	InventoryManager.add_item(item_id, 1, price)
	_play_trade_sfx()

	var trend: float = MarketManager.get_price_trend(item_id)
	if trend <= DIP_BUY_TREND_THRESHOLD:
		_set_tip(
			"抄底好时机！%s 已跌 %.0f%%，你以 %d 枚橡果入手 1 件。"
			% [item_name, absf(trend), price],
			COLOR_GREEN
		)
		_show_toast("抄底好时机！", COLOR_GREEN)
	else:
		_set_tip("买入 %s ×1，花费 %d 枚橡果。" % [item_name, price], COLOR_INK)
		_show_toast("买入 %s ×1" % item_name, COLOR_INK)

	_refresh_all()


## 卖出 1 件：先扣背包（不足则中断）-> 按今日单价回款 -> 对比均价给出盈亏反馈
func _on_sell_pressed(item_id: String) -> void:
	var item_name: String = MarketManager.get_item_name(item_id)
	if InventoryManager.get_count(item_id) <= 0:
		_set_tip("背包里没有可卖的%s，先去货架买一件吧。" % item_name, COLOR_INK)
		return

	var avg_cost: float = InventoryManager.get_avg_cost(item_id)
	var price: int = MarketManager.get_price(item_id)

	if not InventoryManager.remove_item(item_id, 1):
		return

	EconomyManager.add_acorns(price, "在杂货铺卖出 1 件%s" % item_name)
	_play_trade_sfx()

	if float(price) > avg_cost:
		var profit: int = roundi(float(price) - avg_cost)
		_set_tip(
			"卖出 %s ×1，回款 %d 枚橡果，比均价 %s 高出 %d 枚 —— 低买高卖成功！"
			% [item_name, price, _format_percent(avg_cost), profit],
			COLOR_GREEN
		)
		_show_toast("赚了 +%d 橡果！" % profit, COLOR_COIN)
		_award_trade_insights(item_id)
	elif float(price) < avg_cost:
		var loss: int = roundi(avg_cost - float(price))
		_set_tip(
			"卖出 %s ×1，回款 %d 枚橡果，比均价 %s 少了 %d 枚。"
			% [item_name, price, _format_percent(avg_cost), loss],
			COLOR_CORAL
		)
		_show_toast("亏了 -%d 橡果" % loss, COLOR_CORAL)
	else:
		_set_tip("卖出 %s ×1，回款 %d 枚橡果，刚好保本。" % [item_name, price], COLOR_INK)
		_show_toast("保本卖出", COLOR_INK)

	_refresh_all()


## 浮盈卖出才发思维手账埋点；同一游戏日内的同一商品只计一次，避免反复买卖刷分
func _award_trade_insights(item_id: String) -> void:
	var cache_key: String = "%d|%s" % [EconomyManager.get_current_day(), item_id]
	if _tag_awarded_keys.has(cache_key):
		return
	_tag_awarded_keys[cache_key] = true

	EventBus.insight_tag_earned.emit(TAG_OPPORTUNITY_COST, OPPORTUNITY_COST_POINTS)
	EventBus.insight_tag_earned.emit(TAG_BUDGET_CONTROL, BUDGET_CONTROL_POINTS)


## 清空埋点去重缓存（供主菜单开启新周目 / 自动化测试调用）
static func reset_trade_insight_cache() -> void:
	_tag_awarded_keys.clear()


## 播放成交音效（缺失音效文件时静默跳过，不影响交易）
func _play_trade_sfx() -> void:
	if ResourceLoader.exists(TRADE_SFX_PATH):
		AudioManager.play_sfx(TRADE_SFX_PATH)


# ==============================================================================
# 提示与浮字
# ==============================================================================

func _set_tip(text: String, color: Color) -> void:
	_tip_label.text = text
	_tip_label.add_theme_color_override("font_color", color)


## 面板中央向上飘散并淡出的浮动提示（“抄底好时机！” / “赚了 +X 橡果！”）
func _show_toast(text: String, color: Color) -> void:
	if not is_node_ready():
		return

	var toast := Label.new()
	toast.text = text
	toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	toast.add_theme_color_override("font_color", color)
	toast.add_theme_color_override("font_outline_color", COLOR_INK)
	toast.add_theme_constant_override("outline_size", 6)
	toast.add_theme_font_size_override("font_size", 22)
	_toast_layer.add_child(toast)

	var layer_size: Vector2 = _toast_layer.size
	toast.size = Vector2(maxf(240.0, layer_size.x * 0.34), 44.0)
	var start_pos := Vector2(
		(layer_size.x - toast.size.x) * 0.5,
		layer_size.y * 0.60
	)
	toast.position = start_pos
	toast.modulate.a = 1.0

	var tween := create_tween()
	tween.set_parallel(true)

	# GDScript 不支持链式调用跨行，这里先取到 Tweener 再单独设置缓动曲线
	var move_tweener: PropertyTweener = tween.tween_property(
		toast,
		"position:y",
		start_pos.y - 76.0,
		1.0
	)
	move_tweener.set_trans(Tween.TRANS_SINE)
	move_tweener.set_ease(Tween.EASE_OUT)

	var fade_tweener: PropertyTweener = tween.tween_property(toast, "modulate:a", 0.0, 0.9)
	fade_tweener.set_delay(0.5)
	tween.chain().tween_callback(toast.queue_free)


# ==============================================================================
# 关闭弹窗
# ==============================================================================

func _on_close_pressed() -> void:
	if _is_closed:
		return
	_is_closed = true

	EventBus.minigame_finished.emit({
		"game_id": game_id,
		"difficulty": _difficulty,
		"is_win": true,
		"score": 0,
		"tags_earned": {},
		"context": _context,
	})
	queue_free()
