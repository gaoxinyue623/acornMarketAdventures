## 全局事件总线（Autoload: EventBus）
## 负责跨系统、跨场景与小游戏之间的解耦通信。
## 注意：作为 Autoload 单例挂载时，刻意不声明同名 class_name，避免 Godot 4 单例命名冲突。
extends Node

# ==============================================================================
# 货币与金库信号
# ==============================================================================

## 普通橡果（日常零钱）数量变动时触发
@warning_ignore("unused_signal")
signal acorns_changed(new_amount: int, delta: int)

## 金橡果（高阶稀有资产）数量变动时触发
@warning_ignore("unused_signal")
signal gold_acorns_changed(new_amount: int, delta: int)

## 老橡树金库存款余额变动时触发（存取款、每日复利结算）
@warning_ignore("unused_signal")
signal vault_savings_changed(new_amount: int, delta: int)

# ==============================================================================
# 角色状态与时间推进信号
# ==============================================================================

## 玩家行动体力变动时触发（关联探索与机会成本决策）
@warning_ignore("unused_signal")
signal energy_changed(new_energy: int, max_energy: int)

## 游戏内天数推进到新的一天时触发
@warning_ignore("unused_signal")
signal day_advanced(new_day: int)

# ==============================================================================
# 市集经济与思维手账信号
# ==============================================================================

## 指定集市行情/物价指数刷新时触发
@warning_ignore("unused_signal")
signal market_price_updated(market_id: String)

## 玩家通过财商决策或逻辑解谜获得思维洞察标签积分时触发
@warning_ignore("unused_signal")
signal insight_tag_earned(tag: String, points: int)

# ==============================================================================
# 独立小游戏生命周期信号
# ==============================================================================

## 请求唤起指定小游戏（difficulty: 1=探索轻松向, 2=进阶, 3=挑战硬核向）
@warning_ignore("unused_signal")
signal minigame_requested(game_id: String, difficulty: int, context: Dictionary)

## 小游戏结算完毕并准备销毁自身时抛出标准结果字典
@warning_ignore("unused_signal")
signal minigame_finished(result: Dictionary)

# ==============================================================================
# 全局难度与会话配置状态
# ==============================================================================

## 全局游戏难度变更时触发（1=探索模式, 2=进阶模式, 3=挑战模式）
@warning_ignore("unused_signal")
signal global_difficulty_changed(new_difficulty: int)

## 当前全局选定难度（默认 1 = 探索模式）
var global_difficulty: int = 1


## 更新全局难度并广播信号
func set_global_difficulty(new_difficulty: int) -> void:
	global_difficulty = clampi(new_difficulty, 1, 3)
	global_difficulty_changed.emit(global_difficulty)

