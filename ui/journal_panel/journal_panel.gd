## 《橡果集市奇遇记》思维手账与多维能力报告弹窗
## 继承自 Control，挂载于 MinigameLayer 下，读取 AnalyticsManager 数据驱动六边形雷达图与冒险称号评价。
class_name JournalPanel
extends Control

## 各主导能力标签对应的冒险称号与评语映射
const TITLE_EVALUATIONS: Dictionary = {
	AnalyticsManager.TAG_BUDGET_CONTROL: "【精打细算的集市新星】你擅长衡量性价比与满减凑整，每一枚橡果都花在刀刃上！",
	AnalyticsManager.TAG_DELAYED_GRATIFICATION: "【耐心播撒的橡树守望者】你深谙时间与复利发芽的力量，懂得为长远丰收积蓄能量。",
	AnalyticsManager.TAG_OPPORTUNITY_COST: "【洞悉全局的商路博弈家】你总能在有限本金与背篓容量间找到效率最高的最优解。",
	AnalyticsManager.TAG_LOGICAL_REASONING: "【抽丝剥茧的森林神探】面对纷杂证词与迷雾，你总能用严密逻辑排除干扰、直击真相。",
	AnalyticsManager.TAG_SPATIAL_PLANNING: "【巧思妙构的秘境机关师】空间与路径在你眼中井然有序，总能规划出精巧通畅的布局。",
	AnalyticsManager.TAG_RISK_IDENTIFICATION: "【明察秋毫的反欺诈鉴宝师】虚假暴利难逃你的慧眼，稳健风控是你行走集市的护身符。",
}

var game_id: String = "journal"
var _difficulty: int = 1
var _context: Dictionary = {}
var _is_closed: bool = false

@onready var _summary_label: Label = $CenterContainer/PanelContainer/VBox/SummaryLabel
@onready var _radar_chart: RadarChart = $CenterContainer/PanelContainer/VBox/RadarChart
@onready var _evaluation_label: Label = $CenterContainer/PanelContainer/VBox/EvaluationLabel
@onready var _close_btn: Button = $CenterContainer/PanelContainer/VBox/CloseBtn


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_close_btn.pressed.connect(_on_close_pressed)
	EventBus.insight_tag_earned.connect(_on_insight_updated)

	_refresh_report()
	_close_btn.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_on_close_pressed()
		get_viewport().set_input_as_handled()


## 兼容 UIManager 动态实例化调用的标准启动接口
func start_game(difficulty: int = 1, context: Dictionary = {}) -> void:
	_difficulty = difficulty
	_context = context.duplicate(true)
	_refresh_report()


func _on_insight_updated(_tag: String, _points: int) -> void:
	_refresh_report()


## 拉取 AnalyticsManager 雷达数据，刷新图形与底部冒险称号评价
func _refresh_report() -> void:
	if not is_node_ready():
		return

	var report: Dictionary = AnalyticsManager.get_radar_report()
	_radar_chart.set_radar_data(report)

	var total_points: int = int(report.get("total_points", 0))
	var dominant_tag: String = str(report.get("dominant_tag", ""))
	_summary_label.text = "累计收集思维洞察：%d 点（刻度上限：%d）" % [
		total_points,
		int(report.get("ceiling", 100)),
	]

	if total_points <= 0 or dominant_tag.is_empty():
		_evaluation_label.text = "当前冒险评价：【初入集市的见习旅人】快去集市摊位交易或前往老橡树金库储蓄，点亮你的第一枚思维印记吧！"
	else:
		var eval_desc: String = str(
			TITLE_EVALUATIONS.get(
				dominant_tag,
				"【多才多艺的橡果冒险家】你在历练中不断成长，展现出敏锐的综合判断力。"
			)
		)
		_evaluation_label.text = "当前冒险评价：%s" % eval_desc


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
