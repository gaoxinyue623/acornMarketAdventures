## 集市建筑与秘境机关小游戏触发器
## 继承自 Area2D，可作为独立交互组件挂载于市集摊位、老橡树柜台或秘境石碑机关下。
## 玩家靠近并按交互键后，通过 EventBus.minigame_requested 解耦唤起对应小游戏。
class_name PuzzleTrigger
extends Area2D

## 当本触发器唤起的小游戏成功通关时发出（便于父级机关播放开门动画、发放宝箱等）
signal puzzle_completed(result: Dictionary)
## 当玩家进入/离开本触发器焦点时发出（便于驱动自定义高亮描边或气泡动画）
signal focus_changed(is_focused: bool, prompt: String)

@export_group("小游戏唤起配置")
## 目标小游戏唯一标识（例如 "finance_market_trade"、"logic_pipe_connect"）
@export var minigame_id: String = "logic_pipe_connect"

## 小游戏难度等级（1=探索轻松向, 2=进阶策略向, 3=挑战硬核向）
@export_range(1, 3, 1) var difficulty: int = MinigameBase.Difficulty.EXPLORE

## 是否优先跟随主菜单选定的全局难度（EventBus.global_difficulty）
@export var follow_global_difficulty: bool = true

## 玩家靠近时展示的交互提示文案
@export var prompt_text: String = "按 [E] 调查机关"

@export_group("触发规则与扩展上下文")
## 是否为一次性机关（开启后通关一次即锁定，不再重复触发）
@export var one_shot: bool = false

## 透传给小游戏的附加业务参数（如集市 ID "acorn_central"、关联道具或特殊规则）
@export var extra_context: Dictionary = {}

## 可选的场景内悬浮提示标签（未指定时自动尝试查找子节点 "PromptLabel"）
@export var prompt_label: Label

## 是否已完成通关
var is_completed: bool = false

## 是否正在等待当前唤起的小游戏返回结果
var _awaiting_minigame_result: bool = false


func _ready() -> void:
	if prompt_label == null:
		prompt_label = get_node_or_null("PromptLabel") as Label

	if is_instance_valid(prompt_label):
		prompt_label.text = prompt_text
		prompt_label.visible = false

	EventBus.minigame_finished.connect(_on_minigame_finished)


# ==============================================================================
# Player 交互协议接口（interact / can_interact / set_focused / get_interaction_prompt）
# ==============================================================================

## 供 Player 检测当前触发器是否允许交互
func can_interact() -> bool:
	if _awaiting_minigame_result:
		return false
	if one_shot and is_completed:
		return false
	return not minigame_id.strip_edges().is_empty()


## 供 Player 读取当前交互提示词
func get_interaction_prompt() -> String:
	return prompt_text


## 玩家获得/失去该机关交互焦点时的视觉反馈
func set_focused(is_focused: bool) -> void:
	var active_focus: bool = is_focused and can_interact()
	if is_instance_valid(prompt_label):
		prompt_label.text = prompt_text
		prompt_label.visible = active_focus
	focus_changed.emit(active_focus, prompt_text)


## 玩家按下 E / 空格键时由 Player 调用的核心入口
func interact(interactor: Node2D = null) -> void:
	if not can_interact():
		return

	_awaiting_minigame_result = true
	set_focused(false)

	var context: Dictionary = extra_context.duplicate(true)
	context["trigger_path"] = str(get_path())
	context["trigger_name"] = name
	context["prompt_text"] = prompt_text
	if is_instance_valid(interactor):
		context["interactor_name"] = interactor.name

	var active_difficulty: int = (
		EventBus.global_difficulty if follow_global_difficulty else difficulty
	)
	EventBus.minigame_requested.emit(
		minigame_id.strip_edges(),
		clampi(active_difficulty, MinigameBase.Difficulty.EXPLORE, MinigameBase.Difficulty.HARDCORE),
		context
	)


# ==============================================================================
# 小游戏结算回调
# ==============================================================================

func _on_minigame_finished(result: Dictionary) -> void:
	if not _awaiting_minigame_result:
		return

	var result_context: Dictionary = result.get("context", {})
	if str(result_context.get("trigger_path", "")) != str(get_path()):
		return

	_awaiting_minigame_result = false

	if bool(result.get("is_win", false)):
		is_completed = true
		puzzle_completed.emit(result)
