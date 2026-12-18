## 《橡果集市奇遇记》每日晨报弹窗
## 继承自 Control，挂载于 MinigameLayer 下，播报当天头条新闻与集市行情涨跌速览。
## 额外负责“连续读报 → 随后完成低买高卖套利 → 点亮【#机会成本】”的思维手账埋点判定。
class_name NewsPanel
extends Control

## 触发【#机会成本】洞察所需的连续读报天数
const REQUIRED_CONSECUTIVE_READ_DAYS: int = 2
## 读报后完成一次低买高卖可获得的洞察分值
const OPPORTUNITY_COST_POINTS: int = 5
## 可触发“低买高卖”埋点的套利类小游戏 ID
const ARBITRAGE_GAME_IDS: Array[String] = ["finance_market_trade", "market_trade"]
## 新闻数据缺失时的兜底播报
const FALLBACK_HEADLINE: String = "橡果集市风和日丽的一天"
const FALLBACK_BODY: String = "清晨的微风拂过橡果广场，各家摊位照常开张迎客。今日林间暂无特殊大事件传出，正是比价挑货的好时机。"

# ==============================================================================
# 跨实例保留的读报状态（弹窗 queue_free 后仍存活于脚本上，无需额外 Autoload）
# ==============================================================================

## 最近一次阅读晨报的游戏天数（-1 表示尚未读报）
static var _last_read_day: int = -1
## 当前连续读报天数
static var _consecutive_read_days: int = 0
## 是否已具备“读报后套利”的洞察奖励资格
static var _arbitrage_insight_pending: bool = false

var game_id: String = "daily_news"
var _difficulty: int = 1
var _context: Dictionary = {}
var _is_closed: bool = false
var _display_day: int = 1
var _row_style: StyleBoxFlat

@onready var _masthead_label: Label = $CenterContainer/PanelContainer/VBox/MastheadLabel
@onready var _headline_label: Label = $CenterContainer/PanelContainer/VBox/HeadlineLabel
@onready var _body_label: Label = $CenterContainer/PanelContainer/VBox/BodyLabel
@onready var _price_list: VBoxContainer = $CenterContainer/PanelContainer/VBox/PriceScroll/PriceList
@onready var _tip_label: Label = $CenterContainer/PanelContainer/VBox/TipLabel
@onready var _known_btn: Button = $CenterContainer/PanelContainer/VBox/KnownBtn


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_row_style = _build_row_style()
	_known_btn.pressed.connect(_on_known_pressed)

	_refresh_from_market()
	_known_btn.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_on_known_pressed()
		get_viewport().set_input_as_handled()


## 兼容 UIManager 动态实例化后统一调用的启动接口
## context 可携带 "day"（指定播报天数）与 "source"（触发来源），便于金库跨日后自动播报
func start_game(difficulty: int = 1, context: Dictionary = {}) -> void:
	_difficulty = difficulty
	_context = context.duplicate(true)
	_refresh_from_market()


# ==============================================================================
# 界面渲染
# ==============================================================================

func _refresh_from_market() -> void:
	if not is_node_ready():
		return

	var news: Dictionary = MarketManager.get_today_news()
	if news.is_empty():
		news = {
			"title": FALLBACK_HEADLINE,
			"content": FALLBACK_BODY,
			"insight_hint": "",
			"day": EconomyManager.get_current_day(),
		}

	_display_day = maxi(1, int(_context.get("day", news.get("day", EconomyManager.get_current_day()))))
	register_report_read(_display_day)

	_masthead_label.text = "橡果集市晨报 · 第 %d 天" % _display_day
	_headline_label.text = str(news.get("title", FALLBACK_HEADLINE))
	_body_label.text = str(news.get("content", FALLBACK_BODY))

	_rebuild_price_rows()
	_refresh_tip(str(news.get("insight_hint", "")))


## 今日行情速览：按涨跌幅绝对值从高到低排列，涨幅暖红、跌幅森林绿、持平显示破折号
func _rebuild_price_rows() -> void:
	for child: Node in _price_list.get_children():
		_price_list.remove_child(child)
		child.queue_free()

	var entries: Array[Dictionary] = []
	for item_id: String in MarketManager.BASE_PRICES.keys():
		entries.append({
			"name": MarketManager.get_item_name(item_id),
			"price": MarketManager.get_price(item_id),
			"trend": MarketManager.get_price_trend(item_id),
		})

	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var trend_a: float = absf(float(a["trend"]))
		var trend_b: float = absf(float(b["trend"]))
		if is_equal_approx(trend_a, trend_b):
			return str(a["name"]) < str(b["name"])
		return trend_a > trend_b
	)

	for entry: Dictionary in entries:
		_price_list.add_child(_build_price_row(entry))


func _build_price_row(entry: Dictionary) -> PanelContainer:
	var rounded_trend: int = roundi(float(entry["trend"]))

	var row := PanelContainer.new()
	row.add_theme_stylebox_override("panel", _row_style)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 12)
	row.add_child(hbox)

	var name_label := Label.new()
	name_label.text = str(entry["name"])
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.add_theme_font_size_override("font_size", 15)
	name_label.add_theme_color_override("font_color", UIPalette.INK_DARK_BROWN)
	hbox.add_child(name_label)

	var price_label := Label.new()
	price_label.text = "%d 橡果" % int(entry["price"])
	price_label.custom_minimum_size = Vector2(96, 0)
	price_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	price_label.add_theme_font_size_override("font_size", 15)
	price_label.add_theme_color_override("font_color", UIPalette.INK_DARK_BROWN)
	hbox.add_child(price_label)

	var trend_label := Label.new()
	trend_label.text = _format_trend(rounded_trend)
	trend_label.custom_minimum_size = Vector2(86, 0)
	trend_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	trend_label.add_theme_font_size_override("font_size", 15)
	trend_label.add_theme_color_override("font_color", _trend_color(rounded_trend))
	hbox.add_child(trend_label)

	return row


func _format_trend(rounded_trend: int) -> String:
	if rounded_trend == 0:
		return "—"
	if rounded_trend > 0:
		return "↑ +%d%%" % rounded_trend
	return "↓ %d%%" % rounded_trend


func _trend_color(rounded_trend: int) -> Color:
	if rounded_trend > 0:
		return UIPalette.CORAL_TERRACOTTA
	if rounded_trend < 0:
		return UIPalette.FOREST_SOFT_GREEN
	return Color(0.44, 0.34, 0.25, 1.0)


func _build_row_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.2902, 0.2157, 0.1569, 0.07)
	style.set_corner_radius_all(8)
	style.content_margin_left = 12.0
	style.content_margin_top = 6.0
	style.content_margin_right = 12.0
	style.content_margin_bottom = 6.0
	return style


func _refresh_tip(insight_hint: String) -> void:
	var lines: Array[String] = []
	var hint: String = insight_hint.strip_edges()
	if not hint.is_empty():
		lines.append("今日播报关键词：%s" % hint)

	if _arbitrage_insight_pending:
		lines.append(
			"已连续读报 %d 天！今天完成一次低买高卖，即可点亮【%s +%d】。"
			% [_consecutive_read_days, AnalyticsManager.TAG_OPPORTUNITY_COST, OPPORTUNITY_COST_POINTS]
		)
	else:
		lines.append(
			"连续读报进度：%d / %d 天（连续读报后完成低买高卖，可点亮【%s】）。"
			% [
				mini(_consecutive_read_days, REQUIRED_CONSECUTIVE_READ_DAYS),
				REQUIRED_CONSECUTIVE_READ_DAYS,
				AnalyticsManager.TAG_OPPORTUNITY_COST,
			]
		)

	_tip_label.text = "\n".join(lines)


# ==============================================================================
# 读报 / 套利埋点判定（静态状态，供 HUD 与 UIManager 复用）
# ==============================================================================

## 记录玩家在某一天阅读了晨报：维护连续天数，并在达到 2 天后开启套利奖励资格
static func register_report_read(day: int) -> void:
	var read_day: int = maxi(1, day)
	if read_day == _last_read_day:
		return

	if read_day == _last_read_day + 1:
		_consecutive_read_days += 1
	else:
		_consecutive_read_days = 1
	_last_read_day = read_day

	if _consecutive_read_days >= REQUIRED_CONSECUTIVE_READ_DAYS:
		_arbitrage_insight_pending = true


## 套利小游戏结算回调：若此前已连续读报，则点亮【#机会成本】并重置读报周期，防止原地刷分
static func notify_arbitrage_settled(settled_game_id: String, is_win: bool) -> void:
	if not is_win or not ARBITRAGE_GAME_IDS.has(settled_game_id):
		return
	if not _arbitrage_insight_pending:
		return

	_arbitrage_insight_pending = false
	_consecutive_read_days = 0
	_last_read_day = -1
	EventBus.insight_tag_earned.emit(AnalyticsManager.TAG_OPPORTUNITY_COST, OPPORTUNITY_COST_POINTS)


## 查询当前是否存在待兑现的“读报 + 套利”洞察资格
static func has_pending_arbitrage_insight() -> bool:
	return _arbitrage_insight_pending


## 重置读报埋点状态（用于主菜单开启全新冒险）
static func reset_read_progress() -> void:
	_last_read_day = -1
	_consecutive_read_days = 0
	_arbitrage_insight_pending = false


# ==============================================================================
# 关闭弹窗
# ==============================================================================

func _on_known_pressed() -> void:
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
