## 玩家角色控制器（2D 俯视角 8 方向平滑移动 + 交互检测）
## 挂载于玩家场景根节点 CharacterBody2D，支持 WASD/方向键移动，靠近可交互对象按 E/空格触发交互。
class_name Player
extends CharacterBody2D

## 玩家当前锁定的可交互目标发生变更时触发（可用于 HUD 或头顶气泡刷新提示词）
signal interact_target_changed(target: Node, prompt_text: String)

@export_group("移动手感参数")
## 最大移动速度（像素/秒）
@export_range(50.0, 600.0, 10.0) var move_speed: float = 180.0
## 起步加速度（像素/秒²，数值越大起步越干脆）
@export_range(200.0, 4000.0, 50.0) var acceleration: float = 1400.0
## 松开按键后的减速摩擦力（像素/秒²，营造温润不滑步的吉卜力风手感）
@export_range(200.0, 4000.0, 50.0) var friction: float = 1600.0

@export_group("交互检测配置")
## 交互检测区域引用（留空时自动查找子节点 "InteractionArea"）
@export var interaction_area: Area2D
## 是否让交互检测区随玩家朝向微调偏移（方便在密集摊位中精准选中面前的目标）
@export var follow_facing_direction: bool = true
## 交互检测区朝向偏移距离（像素）
@export_range(0.0, 64.0, 2.0) var interaction_reach_offset: float = 14.0

## 当前角色面朝方向（默认朝下，供后续 AnimatedSprite2D / AnimationTree 状态机读取）
var facing_direction: Vector2 = Vector2.DOWN

## 当前处于交互范围内的所有候选对象（需实现 interact 方法）
var _nearby_interactables: Array[Node2D] = []

## 当前距离最近、优先级最高的可交互对象
var _focused_target: Node2D = null

## 小游戏进行期间锁定角色移动与重复交互
var _input_locked: bool = false

## 可选的角色精灵节点（自动识别子节点 PlayerSprite，用于左右翻转与行走微颠动画）
var _player_sprite: Sprite2D = null
var _sprite_base_y: float = -22.0


func _ready() -> void:
	# 2D 俯视角游戏必须切换为 FLOATING 模式，避免默认平台跳跃（GROUNDED）模式的地板/斜坡法线干扰
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING

	_player_sprite = get_node_or_null("PlayerSprite") as Sprite2D
	if is_instance_valid(_player_sprite):
		_sprite_base_y = _player_sprite.position.y

	_ensure_default_input_map()
	_setup_interaction_area()

	EventBus.minigame_requested.connect(_on_minigame_requested)
	EventBus.minigame_finished.connect(_on_minigame_finished)


func _physics_process(delta: float) -> void:
	if _input_locked:
		velocity = velocity.move_toward(Vector2.ZERO, friction * delta)
		move_and_slide()
		return

	_handle_movement(delta)
	_refresh_focused_target()


func _unhandled_input(event: InputEvent) -> void:
	if _input_locked:
		return

	if event.is_action_pressed("interact"):
		_try_interact()
		get_viewport().set_input_as_handled()


# ==============================================================================
# 8 方向平滑移动逻辑
# ==============================================================================

func _handle_movement(delta: float) -> void:
	# Input.get_vector 自动完成斜向归一化，保证斜走速度与正交移动一致
	var input_dir: Vector2 = Input.get_vector("move_left", "move_right", "move_up", "move_down")

	if input_dir != Vector2.ZERO:
		facing_direction = input_dir.normalized()
		velocity = velocity.move_toward(facing_direction * move_speed, acceleration * delta)

		if follow_facing_direction and is_instance_valid(interaction_area):
			interaction_area.position = facing_direction * interaction_reach_offset

		if is_instance_valid(_player_sprite):
			if absf(input_dir.x) > 0.05:
				_player_sprite.flip_h = (input_dir.x < 0.0)
			var bob: float = absf(sin(float(Time.get_ticks_msec()) * 0.015)) * 3.0
			_player_sprite.position.y = _sprite_base_y - bob
	else:
		velocity = velocity.move_toward(Vector2.ZERO, friction * delta)
		if is_instance_valid(_player_sprite):
			_player_sprite.position.y = move_toward(_player_sprite.position.y, _sprite_base_y, 30.0 * delta)

	move_and_slide()


# ==============================================================================
# Area2D 交互检测与触发逻辑
# ==============================================================================

func _setup_interaction_area() -> void:
	if interaction_area == null:
		interaction_area = get_node_or_null("InteractArea") as Area2D
	if interaction_area == null:
		interaction_area = get_node_or_null("InteractionArea") as Area2D

	if interaction_area == null:
		push_warning("[Player] 未找到 InteractArea 子节点，交互功能将不可用。")
		return

	# 同时监听 Area2D（如机关触发器）与 PhysicsBody2D（如实体 NPC）
	interaction_area.area_entered.connect(_on_candidate_entered)
	interaction_area.area_exited.connect(_on_candidate_exited)
	interaction_area.body_entered.connect(_on_candidate_entered)
	interaction_area.body_exited.connect(_on_candidate_exited)


func _on_candidate_entered(node: Node2D) -> void:
	if node == self or not _is_interactable(node):
		return
	if not _nearby_interactables.has(node):
		_nearby_interactables.append(node)
		_refresh_focused_target()


func _on_candidate_exited(node: Node2D) -> void:
	if _nearby_interactables.has(node):
		_nearby_interactables.erase(node)
		_refresh_focused_target()


## 判定节点是否为有效可交互对象（鸭子类型约定：拥有 interact 方法）
func _is_interactable(node: Node) -> bool:
	if node == null or not is_instance_valid(node):
		return false
	if not node.has_method("interact"):
		return false
	if node.has_method("can_interact") and not bool(node.call("can_interact")):
		return false
	return true


## 从范围内候选中筛选距离交互中心最近的目标，并处理焦点切换通知
func _refresh_focused_target() -> void:
	var best_target: Node2D = null
	var min_dist_sq: float = INF
	var origin: Vector2 = interaction_area.global_position if is_instance_valid(interaction_area) else global_position

	for i: int in range(_nearby_interactables.size() - 1, -1, -1):
		var candidate: Node2D = _nearby_interactables[i]
		if not is_instance_valid(candidate):
			_nearby_interactables.remove_at(i)
			continue
		if candidate.has_method("can_interact") and not bool(candidate.call("can_interact")):
			continue

		var dist_sq: float = origin.distance_squared_to(candidate.global_position)
		if dist_sq < min_dist_sq:
			min_dist_sq = dist_sq
			best_target = candidate

	if best_target == _focused_target:
		return

	# 通知旧目标失去焦点
	if is_instance_valid(_focused_target) and _focused_target.has_method("set_focused"):
		_focused_target.call("set_focused", false)

	_focused_target = best_target

	# 通知新目标获得焦点并提取提示文本
	var prompt: String = ""
	if is_instance_valid(_focused_target):
		if _focused_target.has_method("set_focused"):
			_focused_target.call("set_focused", true)
		if _focused_target.has_method("get_interaction_prompt"):
			prompt = str(_focused_target.call("get_interaction_prompt"))

	interact_target_changed.emit(_focused_target, prompt)


func _try_interact() -> void:
	_refresh_focused_target()
	if is_instance_valid(_focused_target) and _is_interactable(_focused_target):
		_focused_target.call("interact", self)


# ==============================================================================
# 事件总线联动与输入兜底注册
# ==============================================================================

func _on_minigame_requested(_game_id: String, _difficulty: int, _context: Dictionary) -> void:
	_input_locked = true
	velocity = Vector2.ZERO


func _on_minigame_finished(_result: Dictionary) -> void:
	_input_locked = false
	_refresh_focused_target()


## 自动兜底注册输入映射：若项目设置中尚未手动配置对应 Action，则自动绑定 WASD/方向键 与 E/空格
func _ensure_default_input_map() -> void:
	var default_bindings: Dictionary = {
		&"move_left": [KEY_A, KEY_LEFT],
		&"move_right": [KEY_D, KEY_RIGHT],
		&"move_up": [KEY_W, KEY_UP],
		&"move_down": [KEY_S, KEY_DOWN],
		&"interact": [KEY_E, KEY_SPACE],
	}
	for action_name: StringName in default_bindings.keys():
		var key_list: Array = default_bindings[action_name]
		_register_key_action(action_name, key_list)


func _register_key_action(action_name: StringName, keys: Array) -> void:
	if InputMap.has_action(action_name):
		return

	InputMap.add_action(action_name)
	for raw_key: Variant in keys:
		var key_event := InputEventKey.new()
		key_event.physical_keycode = int(raw_key) as Key
		InputMap.action_add_event(action_name, key_event)
