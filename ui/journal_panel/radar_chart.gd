## 六维思维能力雷达图自定义绘图控件
## 继承自 Control，基于 Godot 4 _draw() 实时绘制正六边形刻度网格、轴向标签与暖金色半透明能力多边形。
class_name RadarChart
extends Control

## 同心六边形网格层数（25%, 50%, 75%, 100%）
const GRID_RING_STEPS: int = 4
## 0 分时的中心最小保底可视比例（避免六顶点完全重合导致多边形三角剖分退化）
const MIN_VISUAL_RATIO: float = 0.07

## 固定顺时针展示的六大能力维度
var _dimensions: Array[String] = [
	AnalyticsManager.TAG_BUDGET_CONTROL,
	AnalyticsManager.TAG_DELAYED_GRATIFICATION,
	AnalyticsManager.TAG_OPPORTUNITY_COST,
	AnalyticsManager.TAG_LOGICAL_REASONING,
	AnalyticsManager.TAG_SPATIAL_PLANNING,
	AnalyticsManager.TAG_RISK_IDENTIFICATION,
]

## 各维度原始分数字典
var _scores: Dictionary = {}
## 各维度归一化比例字典（0.0 ~ 1.0）
var _normalized: Dictionary = {}
## 当前最高分主导标签（用于高亮对应文字）
var _dominant_tag: String = ""


func _ready() -> void:
	resized.connect(queue_redraw)


## 注入 AnalyticsManager.get_radar_report() 返回的数据并触发重绘
func set_radar_data(report: Dictionary) -> void:
	_scores = report.get("scores", {}).duplicate()
	_normalized = report.get("normalized", {}).duplicate()
	_dominant_tag = str(report.get("dominant_tag", ""))
	queue_redraw()


func _draw() -> void:
	var dim_count: int = _dimensions.size()
	if dim_count < 3:
		return

	var center: Vector2 = size * 0.5
	var max_radius: float = minf(size.x * 0.31, size.y * 0.36)
	if max_radius <= 12.0:
		return

	# 1. 绘制最外层六边形柔和羊皮纸底盘
	var outer_ring: PackedVector2Array = _build_ring_points(center, max_radius, dim_count, false)
	draw_colored_polygon(outer_ring, Color(0.95, 0.90, 0.79, 0.65))

	# 2. 绘制 4 层同心正六边形刻度网格线
	for step_idx: int in range(1, GRID_RING_STEPS + 1):
		var ring_ratio: float = float(step_idx) / float(GRID_RING_STEPS)
		var closed_ring: PackedVector2Array = _build_ring_points(
			center,
			max_radius * ring_ratio,
			dim_count,
			true
		)
		var is_outer: bool = (step_idx == GRID_RING_STEPS)
		var grid_alpha: float = 0.45 if is_outer else 0.18
		var line_width: float = 2.0 if is_outer else 1.2
		var grid_color := Color(
			UIPalette.INK_DARK_BROWN.r,
			UIPalette.INK_DARK_BROWN.g,
			UIPalette.INK_DARK_BROWN.b,
			grid_alpha
		)
		draw_polyline(closed_ring, grid_color, line_width, true)

	# 3. 绘制从中心辐射至六个顶点的轴线
	var spoke_color := Color(
		UIPalette.INK_DARK_BROWN.r,
		UIPalette.INK_DARK_BROWN.g,
		UIPalette.INK_DARK_BROWN.b,
		0.24
	)
	for i: int in range(dim_count):
		var dir: Vector2 = _get_axis_direction(i, dim_count)
		draw_line(center, center + dir * max_radius, spoke_color, 1.2, true)

	# 4. 绘制当前能力得分动态多边形（柔和暖金色半透明填充 + 深棕圆润描边）
	var data_polygon := PackedVector2Array()
	for i: int in range(dim_count):
		var tag: String = _dimensions[i]
		var raw_ratio: float = clampf(float(_normalized.get(tag, 0.0)), 0.0, 1.0)
		var visual_ratio: float = maxf(MIN_VISUAL_RATIO, raw_ratio)
		var dir: Vector2 = _get_axis_direction(i, dim_count)
		data_polygon.append(center + dir * (max_radius * visual_ratio))

	var fill_gold := Color(
		UIPalette.COIN_WARM_YELLOW.r,
		UIPalette.COIN_WARM_YELLOW.g,
		UIPalette.COIN_WARM_YELLOW.b,
		0.46
	)
	draw_colored_polygon(data_polygon, fill_gold)

	var closed_data_outline := PackedVector2Array(data_polygon)
	closed_data_outline.append(data_polygon[0])
	draw_polyline(closed_data_outline, UIPalette.INK_DARK_BROWN, 2.6, true)

	# 在六个数据顶点绘制绘本感双层圆点锚钉
	for pt: Vector2 in data_polygon:
		draw_circle(pt, 5.0, UIPalette.INK_DARK_BROWN)
		draw_circle(pt, 3.0, UIPalette.COIN_WARM_YELLOW)

	# 5. 绘制六个维度的名称与当前分值标签
	_draw_dimension_labels(center, max_radius, dim_count)


func _draw_dimension_labels(center: Vector2, max_radius: float, dim_count: int) -> void:
	var font: Font = get_theme_default_font()
	if font == null:
		return

	var font_size: int = 14
	var label_gap: float = 18.0

	for i: int in range(dim_count):
		var tag: String = _dimensions[i]
		var score: int = int(_scores.get(tag, 0))
		var label_text: String = "%s (%d)" % [tag, score]
		var dir: Vector2 = _get_axis_direction(i, dim_count)
		var anchor: Vector2 = center + dir * (max_radius + label_gap)
		var text_size: Vector2 = font.get_string_size(
			label_text,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			font_size
		)

		var draw_pos: Vector2 = anchor
		# 按顶点方位智能对齐：正上/正下水平居中，右侧左对齐，左侧右对齐
		if absf(dir.x) < 0.25:
			draw_pos.x -= text_size.x * 0.5
			draw_pos.y += -4.0 if dir.y < 0.0 else text_size.y * 0.85
		elif dir.x > 0.0:
			draw_pos.x += 4.0
			draw_pos.y += text_size.y * 0.32
		else:
			draw_pos.x -= (text_size.x + 4.0)
			draw_pos.y += text_size.y * 0.32

		var is_top_tag: bool = (not _dominant_tag.is_empty() and tag == _dominant_tag and score > 0)
		var text_color: Color = (
			UIPalette.FOREST_SOFT_GREEN.darkened(0.22)
			if is_top_tag
			else UIPalette.INK_DARK_BROWN
		)
		draw_string(
			font,
			draw_pos,
			label_text,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			font_size,
			text_color
		)


## 计算第 index 个轴的单位方向向量（0 号轴朝正上方 -90°，顺时针排列）
func _get_axis_direction(index: int, total: int) -> Vector2:
	var angle: float = -PI * 0.5 + float(index) * (TAU / float(total))
	return Vector2(cos(angle), sin(angle))


## 构造指定半径的正多边形顶点数组
func _build_ring_points(
	center: Vector2,
	radius: float,
	sides: int,
	close_loop: bool
) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i: int in range(sides):
		pts.append(center + _get_axis_direction(i, sides) * radius)
	if close_loop and pts.size() > 0:
		pts.append(pts[0])
	return pts
