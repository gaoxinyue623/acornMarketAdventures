## 《橡果集市奇遇记》老橡树金库弹窗脚本
## 继承自 Control，挂载于 MinigameLayer 下，实现存取橡果、延迟满足埋点与跨日复利发芽结算。
class_name VaultPanel
extends Control

## 每次快捷存取的固定橡果数额
const TRANSFER_STEP: int = 50
## 成功存款时奖励的延迟满足能力分值
const DELAYED_GRATIFICATION_POINTS: int = 5

## 由 UIManager 传入的模块 ID、难度与上下文（关闭时原样回传给 EventBus.minigame_finished）
var game_id: String = "vault"
var _difficulty: int = 1
var _context: Dictionary = {}
var _is_closed: bool = false

@onready var _wallet_label: Label = $CenterContainer/PanelContainer/VBox/WalletLabel
@onready var _savings_label: Label = $CenterContainer/PanelContainer/VBox/SavingsLabel
@onready var _rate_label: Label = $CenterContainer/PanelContainer/VBox/RateLabel
@onready var _tip_label: Label = $CenterContainer/PanelContainer/VBox/TipLabel
@onready var _deposit_btn: Button = $CenterContainer/PanelContainer/VBox/DepositBtn
@onready var _withdraw_btn: Button = $CenterContainer/PanelContainer/VBox/WithdrawBtn
@onready var _next_day_btn: Button = $CenterContainer/PanelContainer/VBox/NextDayBtn
@onready var _close_btn: Button = $CenterContainer/PanelContainer/VBox/CloseBtn
@onready var _sprout_dialog: AcceptDialog = $SproutDialog


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_deposit_btn.pressed.connect(_on_deposit_pressed)
	_withdraw_btn.pressed.connect(_on_withdraw_pressed)
	_next_day_btn.pressed.connect(_on_next_day_pressed)
	_close_btn.pressed.connect(_on_close_pressed)

	EventBus.acorns_changed.connect(_on_balance_signal)
	EventBus.vault_savings_changed.connect(_on_balance_signal)

	_refresh_ui()


## 兼容 UIManager 动态实例化后统一调用的启动接口
func start_game(difficulty: int = 1, context: Dictionary = {}) -> void:
	_difficulty = difficulty
	_context = context.duplicate(true)
	_refresh_ui()


# ==============================================================================
# 界面实时刷新
# ==============================================================================

func _on_balance_signal(_new_amount: int, _delta: int) -> void:
	_refresh_ui()


func _refresh_ui() -> void:
	if not is_node_ready():
		return

	var rate_percent: float = EconomyManager.interest_rate * 100.0
	var rate_str: String = (
		"%d%%" % roundi(rate_percent)
		if is_equal_approx(rate_percent, roundf(rate_percent))
		else "%.1f%%" % rate_percent
	)

	_wallet_label.text = "钱包橡果余额：%d 枚" % EconomyManager.acorns
	_savings_label.text = "金库存款余额：%d 枚" % EconomyManager.vault_savings
	_rate_label.text = "当前每日发芽利率：%s" % rate_str

	# 根据实时余额动态更新按钮可用态，交互更直观
	_deposit_btn.disabled = (EconomyManager.acorns < TRANSFER_STEP)
	_withdraw_btn.disabled = (EconomyManager.vault_savings < TRANSFER_STEP)


# ==============================================================================
# 按钮交互逻辑
# ==============================================================================

## 1. 存入 50 橡果 -> 扣减钱包转入金库，并记录能力标签 #延迟满足 +5
func _on_deposit_pressed() -> void:
	if EconomyManager.deposit_to_vault(TRANSFER_STEP):
		EventBus.insight_tag_earned.emit(
			AnalyticsManager.TAG_DELAYED_GRATIFICATION,
			DELAYED_GRATIFICATION_POINTS
		)
		_tip_label.text = "已存入 %d 枚橡果！获得思维手账记录【#延迟满足 +%d】。" % [
			TRANSFER_STEP,
			DELAYED_GRATIFICATION_POINTS,
		]
	else:
		_tip_label.text = "钱包里的橡果不足 %d 枚，暂时无法存入。" % TRANSFER_STEP
	_refresh_ui()


## 2. 取出 50 橡果 -> 从金库提取回随身钱包
func _on_withdraw_pressed() -> void:
	if EconomyManager.withdraw_from_vault(TRANSFER_STEP):
		_tip_label.text = "已从老橡树金库取出 %d 枚橡果至随身钱包。" % TRANSFER_STEP
	else:
		_tip_label.text = "金库存款不足 %d 枚，无法取出。" % TRANSFER_STEP
	_refresh_ui()


## 3. 结束今天（推进到下一天） -> 结算复利发芽 + 推进天数 + 弹窗提示发芽数量
func _on_next_day_pressed() -> void:
	var sprouted_acorns: int = EconomyManager.apply_daily_interest()
	var next_day: int = EconomyManager.get_current_day() + 1
	EventBus.day_advanced.emit(next_day)

	var msg: String = "今天金库发芽了 %d 枚橡果！" % sprouted_acorns
	_tip_label.text = "已进入第 %d 天 —— %s" % [next_day, msg]
	_refresh_ui()

	_sprout_dialog.title = "第 %d 天 · 老橡树发芽播报" % next_day
	_sprout_dialog.dialog_text = msg
	_sprout_dialog.popup_centered()


## 4. 关闭金库弹窗 -> 通知全局恢复玩家移动并销毁自身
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
