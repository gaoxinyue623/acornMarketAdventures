## 《魔法管道连接》独立解谜小游戏控制器
## 继承自 MinigameBase：根据难度动态生成 3x3 / 4x4 / 5x5 保证有解的可旋转导流管网格，
## 通过 BFS 实时刷新水流连通着色，连通左上角【泉水起点】与右下角【橡果花终点】后延迟 0.5 秒自动通关结算。
class_name PipeConnectGame
extends MinigameBase

@export_group("独立运行调试（F6 单场景测试用）")
@export var auto_start_when_standalone: bool = true
@export_range(1, 3, 1) var standalone_debug_difficulty: int = Difficulty.EXPLORE

## 难度到网格边长 N 的标准映射（1 -> 3x3, 2 -> 4x4, 3 -> 5x5）
const DIFFICULTY_GRID_SIZES: Dictionary = {
	Difficulty.EXPLORE: 3,
	Difficulty.ADVANCED: 4,
	Difficulty.HARDCORE: 5,
}

## 四个方向在二维网格 (row, col) 上的偏移量（0=上, 1=右, 2=下, 3=左）
const DIR_OFFSETS: Array[Vector2i] = [
	Vector2i(-1, 0), # Dir.UP
	Vector2i(0, 1),  # Dir.RIGHT
	Vector2i(1, 0),  # Dir.DOWN
	Vector2i(0, -1), # Dir.LEFT
]

var _rng := RandomNumberGenerator.new()
var _grid_size: int = 3
var _move_count: int = 0
var _is_completing: bool = false
## 二维格子引用：_tiles[row][col] -> PipeTile
var _tiles: Array = []

@onready var _title_label: Label = $CenterContainer/BoardPanel/Margin/RootVBox/HeaderRow/TitleBox/TitleLabel
@onready var _subtitle_label: Label = $CenterContainer/BoardPanel/Margin/RootVBox/HeaderRow/TitleBox/SubtitleLabel
@onready var _moves_label: Label = $CenterContainer/BoardPanel/Margin/RootVBox/HeaderRow/MovesLabel
@onready var _debug_bar: HBoxContainer = $CenterContainer/BoardPanel/Margin/RootVBox/HeaderRow/DebugBar
@onready var _pipe_grid: GridContainer = $CenterContainer/BoardPanel/Margin/RootVBox/GridCenter/PipeGrid
@onready var _status_label: Label = $CenterContainer/BoardPanel/Margin/RootVBox/FooterRow/StatusLabel
@onready var _reset_btn: Button = $CenterContainer/BoardPanel/Margin/RootVBox/FooterRow/ResetBtn
@onready var _close_btn: Button = $CenterContainer/BoardPanel/Margin/RootVBox/FooterRow/CloseBtn


func _ready() -> void:
	super._ready()
	if game_id.is_empty():
		game_id = "pipe_connect"

	_rng.randomize()
	_reset_btn.pressed.connect(_on_reroll_board_pressed)
	_close_btn.pressed.connect(abort_game)
	_setup_debug_buttons()

	if auto_start_when_standalone and get_parent() == get_tree().root and not is_running:
		start_game(standalone_debug_difficulty, {"standalone_preview": true})


# ==============================================================================
# 重写 MinigameBase 生命周期入口
# ==============================================================================

func _on_game_started(difficulty: int, context: Dictionary) -> void:
	var custom_seed: int = int(context.get("seed", 0))
	if custom_seed != 0:
		_rng.seed = custom_seed
	else:
		_rng.randomize()

	_grid_size = int(DIFFICULTY_GRID_SIZES.get(difficulty, 3))
	_move_count = 0
	_is_completing = false

	_debug_bar.visible = bool(context.get("standalone_preview", false))
	_update_header_texts()
	_generate_solvable_board()
	_evaluate_bfs_connectivity()


# ==============================================================================
# 保证 100% 有解的随机管道关卡生成算法
# ==============================================================================

func _generate_solvable_board() -> void:
	# 清理旧格子
	for child: Node in _pipe_grid.get_children():
		child.queue_free()
	_tiles.clear()

	_pipe_grid.columns = _grid_size
	var cell_px: float = clampf(360.0 / float(_grid_size), 68.0, 112.0)

	# 1. 使用随机自回避 DFS 搜索一条从 (0, 0) 到 (N-1, N-1) 的连通主路径
	var start_cell := Vector2i(0, 0)
	var goal_cell := Vector2i(_grid_size - 1, _grid_size - 1)
	var solution_path: Array[Vector2i] = _find_random_path(start_cell, goal_cell)

	# 记录主路径每个格子的必经开口集合
	var path_index_map: Dictionary = {}
	for idx: int in range(solution_path.size()):
		path_index_map[solution_path[idx]] = idx

	# 2. 为整个 N x N 网格确定管型与“正确解旋转态”，随后打乱旋转角
	var kinds_matrix: Array = []
	var solved_rots_matrix: Array = []

	for r: int in range(_grid_size):
		var kind_row: Array[int] = []
		var rot_row: Array[int] = []
		for c: int in range(_grid_size):
			var pos := Vector2i(r, c)
			if path_index_map.has(pos):
				var p_idx: int = int(path_index_map[pos])
				var spec: Vector2i = _pick_pipe_for_path_node(solution_path, p_idx)
				kind_row.append(spec.x)
				rot_row.append(spec.y)
			else:
				kind_row.append(_pick_random_filler_kind())
				rot_row.append(_rng.randi_range(0, 3))
		kinds_matrix.append(kind_row)
		solved_rots_matrix.append(rot_row)

	# 确保至少出现一个十字管丰富视觉与分流体验（选在非起终点的干扰格或中间路径上）
	_ensure_at_least_one_cross_pipe(kinds_matrix, start_cell, goal_cell)

	# 3. 实例化 PipeTile 控件并打乱初始旋转角度
	for r: int in range(_grid_size):
		var tile_row: Array[PipeTile] = []
		for c: int in range(_grid_size):
			var tile := PipeTile.new()
			tile.custom_minimum_size = Vector2(cell_px, cell_px)
			var pos := Vector2i(r, c)
			var kind: PipeTile.PipeKind = int(kinds_matrix[r][c]) as PipeTile.PipeKind
			var rand_rot: int = _rng.randi_range(0, 3)
			tile.setup_tile(pos, kind, rand_rot, pos == start_cell, pos == goal_cell)
			tile.tile_rotated.connect(_on_tile_rotated)
			_pipe_grid.add_child(tile)
			tile_row.append(tile)
		_tiles.append(tile_row)

	# 4. 防止随机打乱后开局恰好已经连通：若开局已连通，强制扭转主路径上若干非十字管
	if _is_goal_currently_connected():
		for pos: Vector2i in solution_path:
			var t: PipeTile = _get_tile(pos)
			if t != null and t.pipe_kind != PipeTile.PipeKind.CROSS:
				var solved_rot: int = int(solved_rots_matrix[pos.x][pos.y])
				t.setup_tile(pos, t.pipe_kind, (solved_rot + 1) % 4, t.is_source, t.is_goal)


## 随机化 DFS 寻找从起点到终点的弯曲不自交路径
func _find_random_path(start_pos: Vector2i, goal_pos: Vector2i) -> Array[Vector2i]:
	var best_path: Array[Vector2i] = []
	var desired_min_len: int = _grid_size * 2

	for _try: int in range(12):
		var visited: Dictionary = {start_pos: true}
		var current_path: Array[Vector2i] = [start_pos]
		if _dfs_walk(start_pos, goal_pos, visited, current_path):
			if current_path.size() >= desired_min_len:
				return current_path
			if current_path.size() > best_path.size():
				best_path = current_path.duplicate()

	if not best_path.is_empty():
		return best_path

	# 确定性 L 形兜底路径
	var fallback: Array[Vector2i] = []
	for c: int in range(_grid_size):
		fallback.append(Vector2i(0, c))
	for r: int in range(1, _grid_size):
		fallback.append(Vector2i(r, _grid_size - 1))
	return fallback


func _dfs_walk(
	curr: Vector2i,
	goal: Vector2i,
	visited: Dictionary,
	path: Array[Vector2i]
) -> bool:
	if curr == goal:
		return true

	var dirs: Array[int] = [0, 1, 2, 3]
	for i: int in range(dirs.size() - 1, 0, -1):
		var j: int = _rng.randi_range(0, i)
		var tmp: int = dirs[i]
		dirs[i] = dirs[j]
		dirs[j] = tmp

	for d: int in dirs:
		var nxt: Vector2i = curr + DIR_OFFSETS[d]
		if _is_in_bounds(nxt) and not visited.has(nxt):
			visited[nxt] = true
			path.append(nxt)
			if _dfs_walk(nxt, goal, visited, path):
				return true
			path.pop_back()
			visited.erase(nxt)
	return false


## 根据路径前后相邻节点方向，推导所需的管型（x）与正确解旋转步数（y）
func _pick_pipe_for_path_node(path: Array[Vector2i], idx: int) -> Vector2i:
	if idx == 0:
		var out_dir: int = _offset_to_dir(path[1] - path[0])
		# 起点使用弯管或直线管，保证必须旋转对齐才能出水
		if _rng.randf() < 0.5:
			var rot_s: int = 0 if (out_dir == PipeTile.Dir.LEFT or out_dir == PipeTile.Dir.RIGHT) else 1
			return Vector2i(PipeTile.PipeKind.STRAIGHT, rot_s)
		else:
			return Vector2i(PipeTile.PipeKind.ELBOW, out_dir)

	if idx == path.size() - 1:
		var in_dir: int = _offset_to_dir(path[idx - 1] - path[idx])
		if _rng.randf() < 0.5:
			var rot_s2: int = 0 if (in_dir == PipeTile.Dir.LEFT or in_dir == PipeTile.Dir.RIGHT) else 1
			return Vector2i(PipeTile.PipeKind.STRAIGHT, rot_s2)
		else:
			return Vector2i(PipeTile.PipeKind.ELBOW, in_dir)

	var d1: int = _offset_to_dir(path[idx - 1] - path[idx])
	var d2: int = _offset_to_dir(path[idx + 1] - path[idx])

	# 两方向相差 2 为直线贯通，否则为 90° 弯折（小概率升级为十字管）
	if abs(d1 - d2) == 2:
		if _grid_size >= 4 and _rng.randf() < 0.14:
			return Vector2i(PipeTile.PipeKind.CROSS, 0)
		var s_rot: int = 0 if (d1 == PipeTile.Dir.LEFT or d1 == PipeTile.Dir.RIGHT) else 1
		return Vector2i(PipeTile.PipeKind.STRAIGHT, s_rot)
	else:
		for candidate_rot: int in range(4):
			var e_d1: int = (PipeTile.Dir.UP + candidate_rot) % 4
			var e_d2: int = (PipeTile.Dir.RIGHT + candidate_rot) % 4
			if (e_d1 == d1 and e_d2 == d2) or (e_d1 == d2 and e_d2 == d1):
				return Vector2i(PipeTile.PipeKind.ELBOW, candidate_rot)
		return Vector2i(PipeTile.PipeKind.CROSS, 0)


func _pick_random_filler_kind() -> int:
	var roll: float = _rng.randf()
	if roll < 0.44:
		return PipeTile.PipeKind.STRAIGHT
	elif roll < 0.88:
		return PipeTile.PipeKind.ELBOW
	return PipeTile.PipeKind.CROSS


func _ensure_at_least_one_cross_pipe(
	kinds_matrix: Array,
	start_cell: Vector2i,
	goal_cell: Vector2i
) -> void:
	for r: int in range(_grid_size):
		for c: int in range(_grid_size):
			if int(kinds_matrix[r][c]) == PipeTile.PipeKind.CROSS:
				return

	# 若全盘未随机出十字管，在中心附近非起终点格放置一个十字管（十字管四向全通，绝不破坏原有可解性）
	var half_idx: int = floori(float(_grid_size) * 0.5)
	var mid := Vector2i(half_idx, half_idx)
	if mid == start_cell or mid == goal_cell:
		mid = Vector2i(0, _grid_size - 1)
	kinds_matrix[mid.x][mid.y] = PipeTile.PipeKind.CROSS


# ==============================================================================
# BFS（广度优先搜索）实时水流连通检测与通关触发
# ==============================================================================

func _on_tile_rotated(_pos: Vector2i) -> void:
	if _is_completing or not is_running:
		return

	_move_count += 1
	_moves_label.text = "旋转步数：%d" % _move_count
	_evaluate_bfs_connectivity()


func _evaluate_bfs_connectivity() -> void:
	var wet_set: Dictionary = _run_bfs_from_source()
	var wet_count: int = wet_set.size()

	for r: int in range(_grid_size):
		for c: int in range(_grid_size):
			var pos := Vector2i(r, c)
			var tile: PipeTile = _get_tile(pos)
			if tile != null:
				tile.set_wet_state(wet_set.has(pos))

	var goal_pos := Vector2i(_grid_size - 1, _grid_size - 1)
	if wet_set.has(goal_pos) and not _is_completing:
		_trigger_victory_sequence()
	else:
		_status_label.text = "已通水管道：%d 节 —— 点击任意管道顺时针旋转 90°，将泉水引向右下角橡果花！" % wet_count
		_status_label.add_theme_color_override("font_color", UIPalette.INK_DARK_BROWN)


## 标准 BFS：从左上角 (0, 0) 出发，仅在相邻两格【双向端口互相咬合对齐】时扩展水流
func _run_bfs_from_source() -> Dictionary:
	var start_pos := Vector2i(0, 0)
	var visited_wet: Dictionary = {start_pos: true}
	var queue: Array[Vector2i] = [start_pos]

	while not queue.is_empty():
		var curr_pos: Vector2i = queue.pop_front()
		var curr_tile: PipeTile = _get_tile(curr_pos)
		if curr_tile == null:
			continue

		for dir: int in curr_tile.get_open_dirs():
			var next_pos: Vector2i = curr_pos + DIR_OFFSETS[dir]
			if not _is_in_bounds(next_pos) or visited_wet.has(next_pos):
				continue

			var next_tile: PipeTile = _get_tile(next_pos)
			var opposite_dir: int = (dir + 2) % 4
			if next_tile != null and next_tile.has_open_dir(opposite_dir):
				visited_wet[next_pos] = true
				queue.append(next_pos)

	return visited_wet


func _is_goal_currently_connected() -> bool:
	var wet_set: Dictionary = _run_bfs_from_source()
	return wet_set.has(Vector2i(_grid_size - 1, _grid_size - 1))


## 连通成功后锁定棋盘，展示通水绽放效果，延迟 0.5 秒自动调用 finish_game 结算
func _trigger_victory_sequence() -> void:
	_is_completing = true
	_reset_btn.disabled = true

	for r: int in range(_grid_size):
		for c: int in range(_grid_size):
			var t: PipeTile = _get_tile(Vector2i(r, c))
			if t != null:
				t.interaction_locked = true

	var par_moves: int = _grid_size * _grid_size + 2
	var final_score: int = clampi(100 - maxi(0, _move_count - par_moves) * 3, 55, 100)

	_status_label.text = "★ 魔力清泉成功连通！橡果花正在绽放……（得分：%d）" % final_score
	_status_label.add_theme_color_override("font_color", UIPalette.FOREST_SOFT_GREEN.darkened(0.2))

	await get_tree().create_timer(0.5).timeout
	if not is_inside_tree():
		return

	# 若在无 UIManager 挂载的 F6 单场景独立测试模式下，直接补发橡果奖励；主城模式下由 UIManager 统一监听发放
	if bool(current_context.get("standalone_preview", false)):
		var preview_bonus: int = maxi(10, roundi(float(final_score) * 0.25 * float(current_difficulty)))
		EconomyManager.add_acorns(preview_bonus, "魔法管道连接测试通关奖励")

	_reset_btn.disabled = false
	finish_game(true, final_score, {"#空间规划": 10, "#逻辑推理": 10})


# ==============================================================================
# 界面辅助方法
# ==============================================================================

func _update_header_texts() -> void:
	var diff_titles: Dictionary = {
		1: "难度Ⅰ·轻松探索 (3×3)",
		2: "难度Ⅱ·进阶规划 (4×4)",
		3: "难度Ⅲ·硬核迷阵 (5×5)",
	}
	_title_label.text = "《魔法管道连接》· %s" % str(diff_titles.get(current_difficulty, "3×3"))
	_subtitle_label.text = "连通左上角【泉水起点】与右下角【橡果花】，滋养集市中心喷泉！"
	_moves_label.text = "旋转步数：0"
	_reset_btn.disabled = false


func _on_reroll_board_pressed() -> void:
	if _is_completing or not is_running:
		return
	_move_count = 0
	_moves_label.text = "旋转步数：0"
	_generate_solvable_board()
	_evaluate_bfs_connectivity()


func _setup_debug_buttons() -> void:
	for lv: int in [1, 2, 3]:
		var btn := Button.new()
		btn.text = "%d×%d" % [lv + 2, lv + 2]
		var target_diff: int = lv
		btn.pressed.connect(func() -> void:
			if not _is_completing:
				start_game(target_diff, {"standalone_preview": true})
		)
		_debug_bar.add_child(btn)


func _is_in_bounds(pos: Vector2i) -> bool:
	return pos.x >= 0 and pos.x < _grid_size and pos.y >= 0 and pos.y < _grid_size


func _get_tile(pos: Vector2i) -> PipeTile:
	if not _is_in_bounds(pos) or pos.x >= _tiles.size():
		return null
	var row: Array = _tiles[pos.x]
	if pos.y >= row.size():
		return null
	return row[pos.y] as PipeTile


static func _offset_to_dir(delta: Vector2i) -> int:
	if delta == Vector2i(-1, 0):
		return PipeTile.Dir.UP
	elif delta == Vector2i(0, 1):
		return PipeTile.Dir.RIGHT
	elif delta == Vector2i(1, 0):
		return PipeTile.Dir.DOWN
	return PipeTile.Dir.LEFT
