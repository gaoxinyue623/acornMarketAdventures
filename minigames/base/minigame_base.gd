## 统一小游戏解耦基类
## 所有财商交易博弈、逻辑接管解谜等小游戏均继承自本类。
## 以 Control 节点形态作为弹窗/覆盖层挂载，通过 EventBus 与主世界彻底解耦。
class_name MinigameBase
extends Control

## 难度分级枚举（面向全年龄段的分层挑战设计）
enum Difficulty {
	EXPLORE = 1,   ## 1 = 探索轻松向（无严苛惩罚，侧重机制体验）
	ADVANCED = 2,  ## 2 = 进阶策略向（引入资源限制或步骤效率要求）
	HARDCORE = 3,  ## 3 = 挑战硬核向（高复杂度博弈或最优解挑战）
}

## 小游戏唯一标识（例如 "finance_market_trade"、"logic_pipe_connect"）
@export var game_id: String = ""

## 当前运行难度（1 ~ 3）
var current_difficulty: int = Difficulty.EXPLORE

## 外部传入的上下文参数（如当前所在集市 ID、机关节点 ID、种子或奖励倍率）
var current_context: Dictionary = {}

## 标记当前小游戏是否处于活跃进行态，防止重复结算
var is_running: bool = false

## 记录开局毫秒时间戳，用于统计解题耗时
var _start_ticks_msec: int = 0


func _ready() -> void:
	# 默认铺满父容器/视口，方便作为模态覆盖层使用
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


# ==============================================================================
# 标准外部生命周期接口
# ==============================================================================

## 启动小游戏的标准入口
## difficulty: 1=探索轻松向, 2=进阶, 3=挑战硬核向
## context: 主场景透传的上下文数据字典（结算时原样回传，避免引用外部节点）
func start_game(difficulty: int = Difficulty.EXPLORE, context: Dictionary = {}) -> void:
	current_difficulty = clampi(difficulty, Difficulty.EXPLORE, Difficulty.HARDCORE)
	current_context = context.duplicate(true)
	is_running = true
	_start_ticks_msec = Time.get_ticks_msec()

	_on_game_started(current_difficulty, current_context)


## 结束并结算小游戏的标准出口
## is_win: 是否通关成功
## score: 本局表现得分
## tags_earned: 本局获得的思维能力标签及积分，例如 { "#逻辑推理": 5, "#空间规划": 3 }
func finish_game(is_win: bool, score: int, tags_earned: Dictionary = {}) -> void:
	if not is_running:
		return
	is_running = false

	var elapsed_sec: float = float(Time.get_ticks_msec() - _start_ticks_msec) / 1000.0
	var earned_copy: Dictionary = tags_earned.duplicate()

	# 自动将本局赢得的思维洞察标签同步派发给 AnalyticsManager
	for raw_tag: Variant in earned_copy.keys():
		var points: int = int(earned_copy[raw_tag])
		if points != 0:
			EventBus.insight_tag_earned.emit(str(raw_tag), points)

	var result: Dictionary = {
		"game_id": game_id,
		"difficulty": current_difficulty,
		"is_win": is_win,
		"score": score,
		"tags_earned": earned_copy,
		"duration_sec": snappedf(elapsed_sec, 0.01),
		"context": current_context,
	}

	_on_game_finished(result)
	EventBus.minigame_finished.emit(result)
	queue_free()


## 玩家主动放弃/中途退出小游戏时的便捷封装
func abort_game() -> void:
	finish_game(false, 0, {})


# ==============================================================================
# 供子类重写的虚函数钩子（Virtual Hooks）
# ==============================================================================

## 子类重写此方法：根据 difficulty 与 context 初始化棋盘、行情数据或关卡布局
func _on_game_started(_difficulty: int, _context: Dictionary) -> void:
	pass


## 子类重写此方法：在抛出 minigame_finished 并销毁自身前执行收尾逻辑（如停止音效/计时器）
func _on_game_finished(_result: Dictionary) -> void:
	pass
