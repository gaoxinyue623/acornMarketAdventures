## 《魔法管道连接》单个可旋转管道格子控件
## 继承自 Control，支持点击顺时针 90° 平滑旋转动画、通水变色渲染，以及泉水起点/橡果花终点徽章绘制。
class_name PipeTile
extends Control

## 玩家点击该管道格子完成一次顺时针 90° 旋转时发出
signal tile_rotated(grid_pos: Vector2i)

## 四个标准正交方向枚举（顺时针顺序：上0、右1、下2、左3，方便旋转取模）
enum Dir {
	UP = 0,
	RIGHT = 1,
	DOWN = 2,
	LEFT = 3,
}

## 三种魔力导流管类型
enum PipeKind {
	STRAIGHT, ## 直线管（基准态：左右连通）
	ELBOW,    ## 90° 弯管（基准态：上右连通）
	CROSS,    ## 十字四通管（四向全通）
}

var grid_pos: Vector2i = Vector2i.ZERO
var pipe_kind: PipeKind = PipeKind.STRAIGHT
## 逻辑顺时针旋转步数（0 ~ 3，每步 90°）
var rotation_step: int = 0
## 当前是否已被泉水通过 BFS 连通注满
var is_wet: bool = false
var is_source: bool = false
var is_goal: bool = false
var interaction_locked: bool = false

## 用于顺时针旋转补间动画的累计弧度（只增不减，避免 270° -> 0° 逆向回转）
var _visual_angle_rad: float = 0.0
var _is_hovered: bool = false
var _rot_tween: Tween = null


func _ready() -> void:
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	mouse_entered.connect(func() -> void:
		_is_hovered = true
		queue_redraw()
	)
	mouse_exited.connect(func() -> void:
		_is_hovered = false
		queue_redraw()
	)


## 初始化管道格子的坐标、类型、初始朝向及起终点标记
func setup_tile(
	pos: Vector2i,
	kind: PipeKind,
	initial_rot: int,
	as_source: bool = false,
	as_goal: bool = false
) -> void:
	grid_pos = pos
	pipe_kind = kind
	rotation_step = posmod(initial_rot, 4)
	_visual_angle_rad = float(rotation_step) * (PI * 0.5)
	is_source = as_source
	is_goal = as_goal
	is_wet = as_source
	interaction_locked = false
	queue_redraw()


## 更新通水状态并触发重绘
func set_wet_state(wet: bool) -> void:
	if is_wet != wet:
		is_wet = wet
		queue_redraw()


## 返回当前旋转朝向下该管子开放的所有端口方向数组（元素为 Dir 枚举值）
func get_open_dirs() -> Array[int]:
	var base_dirs: Array[int] = get_base_dirs_for_kind(pipe_kind)
	var rotated: Array[int] = []
	for d: int in base_dirs:
		rotated.append((d + rotation_step) % 4)
	return rotated


## 判断当前格子是否在指定方向 dir 上有开口
func has_open_dir(dir: int) -> bool:
	return get_open_dirs().has(dir)


## 静态工具：获取指定管型在 rotation_step = 0 时的基准开口方向
static func get_base_dirs_for_kind(kind: PipeKind) -> Array[int]:
	match kind:
		PipeKind.STRAIGHT:
			var dirs_s: Array[int] = [Dir.LEFT, Dir.RIGHT]
			return dirs_s
		PipeKind.ELBOW:
			var dirs_e: Array[int] = [Dir.UP, Dir.RIGHT]
			return dirs_e
		PipeKind.CROSS:
			var dirs_c: Array[int] = [Dir.UP, Dir.RIGHT, Dir.DOWN, Dir.LEFT]
			return dirs_c
		_:
			var empty: Array[int] = []
			return empty


func _gui_input(event: InputEvent) -> void:
	if interaction_locked:
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			rotate_clockwise()
			accept_event()


## 顺时针旋转 90° 并播放平滑旋转反馈
func rotate_clockwise() -> void:
	rotation_step = (rotation_step + 1) % 4
	var target_angle: float = _visual_angle_rad + (PI * 0.5)

	if _rot_tween != null and _rot_tween.is_valid():
		_rot_tween.kill()
	_rot_tween = create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_rot_tween.tween_method(_set_visual_angle, _visual_angle_rad, target_angle, 0.12)

	tile_rotated.emit(grid_pos)


func _set_visual_angle(rad: float) -> void:
	_visual_angle_rad = rad
	queue_redraw()


# ==============================================================================
# 绘本水彩风格矢量管道绘制
# ==============================================================================

func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	var center: Vector2 = size * 0.5
	var half_min: float = minf(size.x, size.y) * 0.5

	# 1. 绘制格子羊皮纸底砖与悬停高亮边框
	var tile_bg: Color = (
		Color(0.95, 0.98, 0.93, 1.0) if is_wet else UIPalette.PARCHMENT_BG
	)
	if _is_hovered and not interaction_locked:
		tile_bg = tile_bg.lightened(0.04)

	var tile_style := StyleBoxFlat.new()
	tile_style.bg_color = tile_bg
	tile_style.border_color = (
		UIPalette.COIN_WARM_YELLOW
		if (_is_hovered and not interaction_locked)
		else Color(UIPalette.INK_DARK_BROWN.r, UIPalette.INK_DARK_BROWN.g, UIPalette.INK_DARK_BROWN.b, 0.55)
	)
	tile_style.set_border_width_all(3 if (_is_hovered and not interaction_locked) else 2)
	tile_style.set_corner_radius_all(8)
	draw_style_box(tile_style, rect.grow(-2.0))

	# 2. 在局部旋转坐标系下绘制魔力导流管道（深棕外描边 + 干/湿内芯水流）
	var outer_w: float = clampf(half_min * 0.48, 16.0, 28.0)
	var inner_w: float = outer_w * 0.62
	var arm_len: float = half_min - 3.0

	var pipe_fill_color: Color = (
		UIPalette.FOREST_SOFT_GREEN if is_wet else Color(0.83, 0.76, 0.65, 1.0)
	)
	var stream_core_color: Color = UIPalette.COIN_WARM_YELLOW

	draw_set_transform(center, _visual_angle_rad, Vector2.ONE)
	var base_dirs: Array[int] = get_base_dirs_for_kind(pipe_kind)

	# 先画全部管道深棕外轮廓层
	draw_circle(Vector2.ZERO, outer_w * 0.5, UIPalette.INK_DARK_BROWN)
	for d: int in base_dirs:
		var vec: Vector2 = _dir_to_vec(d) * arm_len
		draw_line(Vector2.ZERO, vec, UIPalette.INK_DARK_BROWN, outer_w, true)
		# 管口法兰环细节
		var flange_center: Vector2 = _dir_to_vec(d) * (arm_len - 4.0)
		var perp: Vector2 = Vector2(-_dir_to_vec(d).y, _dir_to_vec(d).x) * (outer_w * 0.58)
		draw_line(flange_center - perp, flange_center + perp, UIPalette.INK_DARK_BROWN, 5.0, true)

	# 再画管道内部水道层（连通后立即变为森林嫩绿 + 暖金魔力流光）
	draw_circle(Vector2.ZERO, inner_w * 0.5, pipe_fill_color)
	for d: int in base_dirs:
		var vec: Vector2 = _dir_to_vec(d) * arm_len
		draw_line(Vector2.ZERO, vec, pipe_fill_color, inner_w, true)
		if is_wet:
			draw_line(Vector2.ZERO, vec, stream_core_color, inner_w * 0.34, true)
	if is_wet:
		draw_circle(Vector2.ZERO, inner_w * 0.24, stream_core_color)

	# 恢复未旋转坐标系以绘制正立的【泉水起点】与【橡果花终点】标志
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_draw_endpoint_badge(center, half_min)


func _draw_endpoint_badge(center: Vector2, half_min: float) -> void:
	var font: Font = get_theme_default_font()
	var badge_r: float = clampf(half_min * 0.36, 13.0, 20.0)

	if is_source:
		draw_circle(center, badge_r + 2.5, UIPalette.INK_DARK_BROWN)
		draw_circle(center, badge_r, Color(0.32, 0.68, 0.78, 1.0))
		draw_circle(center - Vector2(3, 3), badge_r * 0.32, Color(0.88, 0.98, 1.0, 0.85))
		if font != null:
			_draw_centered_text(font, center + Vector2(0, half_min * 0.68), "泉水起点", 11, UIPalette.INK_DARK_BROWN)
	elif is_goal:
		var flower_color: Color = (
			UIPalette.COIN_WARM_YELLOW if is_wet else UIPalette.CORAL_TERRACOTTA
		)
		draw_circle(center, badge_r + 2.5, UIPalette.INK_DARK_BROWN)
		draw_circle(center, badge_r, flower_color)
		draw_circle(center, badge_r * 0.42, UIPalette.FOREST_SOFT_GREEN if is_wet else UIPalette.PARCHMENT_BG)
		if font != null:
			var label_str: String = "盛开啦!" if is_wet else "橡果花"
			_draw_centered_text(font, center + Vector2(0, half_min * 0.68), label_str, 11, UIPalette.INK_DARK_BROWN)


func _draw_centered_text(font: Font, pos: Vector2, txt: String, fsize: int, col: Color) -> void:
	var tsize: Vector2 = font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize)
	var bg_rect := Rect2(pos.x - tsize.x * 0.5 - 4.0, pos.y - tsize.y * 0.75, tsize.x + 8.0, tsize.y + 2.0)
	draw_rect(bg_rect, Color(UIPalette.PARCHMENT_BG.r, UIPalette.PARCHMENT_BG.g, UIPalette.PARCHMENT_BG.b, 0.88), true)
	draw_string(font, Vector2(pos.x - tsize.x * 0.5, pos.y), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, col)


static func _dir_to_vec(dir: int) -> Vector2:
	match dir:
		Dir.UP:
			return Vector2.UP
		Dir.RIGHT:
			return Vector2.RIGHT
		Dir.DOWN:
			return Vector2.DOWN
		Dir.LEFT:
			return Vector2.LEFT
		_:
			return Vector2.ZERO
