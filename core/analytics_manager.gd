## 思维手账与多维能力埋点系统（Autoload: AnalyticsManager）
## 静默追踪玩家在交易、储蓄、探索与机关解谜中的行为倾向，生成多维能力雷达报告。
extends Node

## 核心思维能力维度标签常量
const TAG_BUDGET_CONTROL: String = "#预算控制"
const TAG_DELAYED_GRATIFICATION: String = "#延迟满足"
const TAG_OPPORTUNITY_COST: String = "#机会成本"
const TAG_LOGICAL_REASONING: String = "#逻辑推理"
const TAG_SPATIAL_PLANNING: String = "#空间规划"
const TAG_RISK_IDENTIFICATION: String = "#风险识别"

## 默认雷达图固定维度顺序（顺时针展示顺序）
const CORE_DIMENSIONS: Array[String] = [
	TAG_BUDGET_CONTROL,
	TAG_DELAYED_GRATIFICATION,
	TAG_OPPORTUNITY_COST,
	TAG_LOGICAL_REASONING,
	TAG_SPATIAL_PLANNING,
	TAG_RISK_IDENTIFICATION,
]

## 雷达图满刻度参考基准分（用于 UI 归一化绘制，随玩家成长可动态放大）
@export_range(10, 10000, 10) var radar_benchmark_score: int = 100

## 各维度累计得分字典：{ "#维度名": int }
var _dimension_scores: Dictionary = {}

## 洞察获取事件日志，便于手账面板回溯玩家高光决策时刻
var _insight_logs: Array[Dictionary] = []


func _ready() -> void:
	_init_dimensions()
	EventBus.insight_tag_earned.connect(_on_insight_tag_earned)


## 初始化六大核心思维维度，确保雷达图初始结构完整
func _init_dimensions() -> void:
	for tag: String in CORE_DIMENSIONS:
		if not _dimension_scores.has(tag):
			_dimension_scores[tag] = 0


## 查询单个维度的当前原始得分
func get_dimension_score(tag: String) -> int:
	var normalized_tag: String = _normalize_tag(tag)
	return int(_dimension_scores.get(normalized_tag, 0))


## 生成供《思维手账》UI 渲染的能力雷达分析报告
## 返回结构包含各维度原始分、0.0~1.0 归一化比例、总分及主导思维标签
func get_radar_report() -> Dictionary:
	var scores_copy: Dictionary = _dimension_scores.duplicate()
	var normalized_ratios: Dictionary = {}

	var total_points: int = 0
	var peak_score: int = 0
	var dominant_tag: String = ""

	for tag: String in scores_copy.keys():
		var score: int = int(scores_copy[tag])
		total_points += score
		if score > peak_score:
			peak_score = score
			dominant_tag = tag

	# 动态刻度上限：既保证初期小分值有增长感，也避免后期超出 1.0 破框
	var effective_ceiling: float = float(maxi(radar_benchmark_score, peak_score))
	for tag: String in scores_copy.keys():
		var score: int = int(scores_copy[tag])
		normalized_ratios[tag] = clampf(float(score) / effective_ceiling, 0.0, 1.0)

	return {
		"scores": scores_copy,
		"normalized": normalized_ratios,
		"ceiling": int(effective_ceiling),
		"total_points": total_points,
		"dominant_tag": dominant_tag,
		"recent_logs": _insight_logs.slice(maxi(0, _insight_logs.size() - 20)),
	}


## 重置所有能力埋点数据（用于开启新周目存档）
func reset_analytics() -> void:
	_dimension_scores.clear()
	_insight_logs.clear()
	_init_dimensions()


## 导出供 SaveManager 序列化的六维能力得分与洞察日志
func export_save_data() -> Dictionary:
	return {
		"dimension_scores": _dimension_scores.duplicate(true),
		"insight_logs": _insight_logs.duplicate(true),
	}


## 从存档字典恢复六维能力标签得分与日志
func restore_save_data(data: Dictionary) -> void:
	reset_analytics()

	var raw_scores: Variant = data.get("dimension_scores", {})
	if typeof(raw_scores) == TYPE_DICTIONARY:
		var scores_dict: Dictionary = raw_scores
		for raw_key: Variant in scores_dict.keys():
			var normalized_key: String = _normalize_tag(str(raw_key))
			if not normalized_key.is_empty():
				_dimension_scores[normalized_key] = maxi(0, int(scores_dict[raw_key]))

	var raw_logs: Variant = data.get("insight_logs", [])
	if typeof(raw_logs) == TYPE_ARRAY:
		var logs_array: Array = raw_logs
		for item: Variant in logs_array:
			if typeof(item) == TYPE_DICTIONARY:
				var entry: Dictionary = item
				_insight_logs.append({
					"tag": _normalize_tag(str(entry.get("tag", ""))),
					"points": int(entry.get("points", 0)),
					"total_after": int(entry.get("total_after", 0)),
					"timestamp_unix": int(entry.get("timestamp_unix", 0)),
				})


# ==============================================================================
# 信号回调与内部处理
# ==============================================================================

func _on_insight_tag_earned(tag: String, points: int) -> void:
	var normalized_tag: String = _normalize_tag(tag)
	if normalized_tag.is_empty() or points == 0:
		return

	var current_score: int = int(_dimension_scores.get(normalized_tag, 0))
	var updated_score: int = maxi(0, current_score + points)
	_dimension_scores[normalized_tag] = updated_score

	_insight_logs.append({
		"tag": normalized_tag,
		"points": points,
		"total_after": updated_score,
		"timestamp_unix": int(Time.get_unix_time_from_system()),
	})


## 统一标准化标签格式，自动补全 "#" 前缀
func _normalize_tag(raw_tag: String) -> String:
	var cleaned: String = raw_tag.strip_edges()
	if cleaned.is_empty():
		return ""
	if not cleaned.begins_with("#"):
		cleaned = "#" + cleaned
	return cleaned
