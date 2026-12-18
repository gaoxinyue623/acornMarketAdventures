## 轻量级数据驱动 NPC 对话面板
## 继承自 Control（挂载于 MinigameLayer 下），支持读取 JSON 对话树、打字机逐字显现、动态分支选项、
## 橡果扣费/奖励、思维手账能力标签埋点，以及对话结束后无缝衔接唤起其他面板（如老橡树金库）。
class_name DialoguePanel
extends Control

## 默认对话数据 JSON 路径
const DEFAULT_DIALOGUE_JSON: String = "res://data/dialogues/market_npcs.json"
## 打字机每秒显示字符数
@export_range(10.0, 120.0, 2.0) var chars_per_second: float = 38.0

var game_id: String = "dialogue"
var _difficulty: int = 1
var _context: Dictionary = {}
var _is_closed: bool = false
## 防止按下 E 打开面板的同一帧误触发跳过打字机
var _input_ready: bool = false

## 当前加载的单个 NPC 完整字典数据
var _npc_data: Dictionary = {}
## 当前所在的对话节点字典
var _current_node: Dictionary = {}
## 当前节点的句子数组与句下标
var _current_lines: Array = []
var _line_index: int = 0

## 打字机进度状态
var _is_typing: bool = false
var _typed_chars_float: float = 0.0
var _total_chars_in_line: int = 0

@onready var _portrait_rect: TextureRect = $BottomAnchor/Margin/DialogBox/ContentRow/PortraitFrame/PortraitRect
@onready var _portrait_fallback: Label = $BottomAnchor/Margin/DialogBox/ContentRow/PortraitFrame/FallbackLabel
@onready var _name_label: Label = $BottomAnchor/Margin/DialogBox/ContentRow/TextColumn/HeaderRow/NameLabel
@onready var _close_btn: Button = $BottomAnchor/Margin/DialogBox/ContentRow/TextColumn/HeaderRow/CloseBtn
@onready var _body_label: Label = $BottomAnchor/Margin/DialogBox/ContentRow/TextColumn/BodyLabel
@onready var _choices_box: VBoxContainer = $BottomAnchor/Margin/DialogBox/ContentRow/TextColumn/ChoicesBox
@onready var _next_btn: Button = $BottomAnchor/Margin/DialogBox/ContentRow/TextColumn/FooterRow/NextBtn


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_next_btn.pressed.connect(_on_advance_pressed)
	_close_btn.pressed.connect(_close_dialogue)
	set_deferred("_input_ready", true)

	# 支持 F6 单场景独立运行预览（默认预览柏叔对话）
	if get_parent() == get_tree().root and _npc_data.is_empty():
		start_game(1, {"npc_id": "uncle_bo", "dialogue_json_path": DEFAULT_DIALOGUE_JSON})


func _process(delta: float) -> void:
	if not _is_typing:
		return

	_typed_chars_float += chars_per_second * delta
	var shown: int = floori(_typed_chars_float)
	if shown >= _total_chars_in_line:
		_finish_typing_current_line()
	else:
		_body_label.visible_characters = shown


func _unhandled_input(event: InputEvent) -> void:
	if not _input_ready or _is_closed:
		return

	if event.is_action_pressed("ui_cancel"):
		_close_dialogue()
		get_viewport().set_input_as_handled()
		return

	# 当选项按钮未显示时，允许按 E / 空格键加速打字或推进下一句
	if event.is_action_pressed("interact") or event.is_action_pressed("ui_accept"):
		if _is_typing or _next_btn.visible:
			_on_advance_pressed()
			get_viewport().set_input_as_handled()


# ==============================================================================
# UIManager 标准启动接口与 JSON 解析
# ==============================================================================

func start_game(difficulty: int = 1, context: Dictionary = {}) -> void:
	_difficulty = difficulty
	_context = context.duplicate(true)

	var json_path: String = str(_context.get("dialogue_json_path", DEFAULT_DIALOGUE_JSON))
	if json_path.is_empty():
		json_path = DEFAULT_DIALOGUE_JSON
	var npc_id: String = str(_context.get("npc_id", "uncle_bo"))

	if not _load_npc_from_json(json_path, npc_id):
		_close_dialogue()
		return

	_apply_npc_header()
	var entry_node_id: String = str(_npc_data.get("entry_node", "intro"))
	_enter_dialogue_node(entry_node_id)


func _load_npc_from_json(json_path: String, npc_id: String) -> bool:
	if not FileAccess.file_exists(json_path):
		push_error("[DialoguePanel] 找不到对话 JSON 文件: %s" % json_path)
		return false

	var raw_text: String = FileAccess.get_file_as_string(json_path)
	var parsed: Variant = JSON.parse_string(raw_text)
	if not (parsed is Dictionary):
		push_error("[DialoguePanel] JSON 格式解析失败: %s" % json_path)
		return false

	var root_dict: Dictionary = parsed as Dictionary
	var npcs_dict: Dictionary = root_dict.get("npcs", {})
	if not npcs_dict.has(npc_id):
		push_error("[DialoguePanel] JSON 中不存在 npc_id '%s'" % npc_id)
		return false

	_npc_data = npcs_dict[npc_id]
	return true


func _apply_npc_header() -> void:
	_name_label.text = str(_npc_data.get("display_name", "集市居民"))
	var portrait_path: String = str(_npc_data.get("portrait_path", ""))

	if not portrait_path.is_empty() and ResourceLoader.exists(portrait_path):
		var tex: Texture2D = load(portrait_path) as Texture2D
		_portrait_rect.texture = tex
		_portrait_rect.visible = (tex != null)
		_portrait_fallback.visible = (tex == null)
	else:
		_portrait_rect.texture = null
		_portrait_rect.visible = false
		_portrait_fallback.visible = true


# ==============================================================================
# 对话节点流转与打字机控制
# ==============================================================================

func _enter_dialogue_node(node_id: String) -> void:
	var nodes_dict: Dictionary = _npc_data.get("nodes", {})
	if not nodes_dict.has(node_id):
		_close_dialogue()
		return

	_current_node = nodes_dict[node_id]
	_current_lines = _current_node.get("lines", [])
	_line_index = 0

	if _current_lines.is_empty():
		_handle_node_end_or_choices()
	else:
		_start_typing_line(str(_current_lines[0]))


func _start_typing_line(line_text: String) -> void:
	_clear_choice_buttons()
	_choices_box.visible = false
	_next_btn.visible = true
	_next_btn.text = "继续 ▸"

	_body_label.text = line_text
	_total_chars_in_line = line_text.length()
	_typed_chars_float = 0.0
	_body_label.visible_characters = 0
	_is_typing = true


func _finish_typing_current_line() -> void:
	_is_typing = false
	_body_label.visible_characters = -1

	var is_last_line: bool = (_line_index >= _current_lines.size() - 1)
	if is_last_line:
		_handle_node_end_or_choices()
	else:
		_next_btn.visible = true
		_next_btn.text = "下一句 ▸"
		_next_btn.grab_focus()


func _handle_node_end_or_choices() -> void:
	var choices: Array = _current_node.get("choices", [])
	if not choices.is_empty():
		_next_btn.visible = false
		_build_choice_buttons(choices)
		return

	# 无分支选项时：检查是否配置了后续联动面板（例如打开老橡树金库）
	var follow_up: Dictionary = _current_node.get("trigger_minigame", {})
	_next_btn.visible = true
	_next_btn.text = "前往体验 ▸" if not follow_up.is_empty() else "结束对话"
	_next_btn.grab_focus()


func _on_advance_pressed() -> void:
	if _is_typing:
		_finish_typing_current_line()
		return

	if _line_index < _current_lines.size() - 1:
		_line_index += 1
		_start_typing_line(str(_current_lines[_line_index]))
		return

	# 已读完最后一句且无选项：执行节点尾部钩子（如有）并关闭对话
	var follow_up: Dictionary = _current_node.get("trigger_minigame", {})
	_close_dialogue(follow_up)


# ==============================================================================
# 动态选项生成与数值/事件触发处理
# ==============================================================================

func _build_choice_buttons(choices: Array) -> void:
	_clear_choice_buttons()
	_choices_box.visible = true

	var first_btn: Button = null
	for raw_choice: Variant in choices:
		if not (raw_choice is Dictionary):
			continue
		var choice_dict: Dictionary = raw_choice as Dictionary
		var btn := Button.new()
		btn.text = str(choice_dict.get("text", "选择"))
		btn.custom_minimum_size = Vector2(0, 38)
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.pressed.connect(_on_choice_selected.bind(choice_dict))
		_choices_box.add_child(btn)
		if first_btn == null:
			first_btn = btn

	if is_instance_valid(first_btn):
		first_btn.grab_focus()


func _on_choice_selected(choice: Dictionary) -> void:
	# 1. 处理橡果花费校验（如赤狐 60 橡果买石头）
	var cost_acorns: int = int(choice.get("cost_acorns", 0))
	if cost_acorns > 0:
		var reason: String = str(choice.get("cost_reason", "对话选项支出"))
		if not EconomyManager.spend_acorns(cost_acorns, reason):
			var fail_node: String = str(choice.get("insufficient_node", ""))
			if not fail_node.is_empty():
				_enter_dialogue_node(fail_node)
			else:
				_close_dialogue()
			return

	# 2. 处理橡果直接奖励（如有配置 reward_acorns）
	var reward_acorns: int = int(choice.get("reward_acorns", 0))
	if reward_acorns > 0:
		EconomyManager.add_acorns(reward_acorns, "对话奇遇奖励")

	# 3. 派发思维手账能力标签积分（如 #风险识别、#逻辑推理）
	var tags_dict: Dictionary = choice.get("tags", {})
	for raw_tag: Variant in tags_dict.keys():
		var pts: int = int(tags_dict[raw_tag])
		if pts != 0:
			EventBus.insight_tag_earned.emit(str(raw_tag), pts)

	# 4. 判断直接唤起小游戏/面板 或 进入下一对话节点
	var direct_minigame: Dictionary = choice.get("trigger_minigame", {})
	var next_node_id: String = str(choice.get("next_node", ""))

	if not next_node_id.is_empty():
		_enter_dialogue_node(next_node_id)
	elif not direct_minigame.is_empty():
		_close_dialogue(direct_minigame)
	else:
		_close_dialogue()


func _clear_choice_buttons() -> void:
	for child: Node in _choices_box.get_children():
		child.queue_free()


## 关闭对话面板；若携带 follow_up_minigame，则在释放当前弹窗占用后无缝唤起目标面板
func _close_dialogue(follow_up_minigame: Dictionary = {}) -> void:
	if _is_closed:
		return
	_is_closed = true

	# 先发出 minigame_finished 清空 UIManager._active_minigame 锁，再触发后续模块
	EventBus.minigame_finished.emit({
		"game_id": game_id,
		"difficulty": _difficulty,
		"is_win": true,
		"score": 0,
		"tags_earned": {},
		"context": _context,
	})
	queue_free()

	if not follow_up_minigame.is_empty():
		var target_game_id: String = str(follow_up_minigame.get("game_id", ""))
		var target_diff: int = int(follow_up_minigame.get("difficulty", 1))
		var target_ctx: Dictionary = follow_up_minigame.get("context", {})
		if not target_game_id.is_empty():
			EventBus.minigame_requested.emit.call_deferred(target_game_id, target_diff, target_ctx)
