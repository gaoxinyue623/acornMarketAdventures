## 双货币与老橡树金库系统（Autoload: EconomyManager）
## 统一管理玩家日常现金流（普通橡果）、高阶资产（金橡果）、老橡树复利储蓄与交易流水。
extends Node

## 流水类型常量定义
const TX_INCOME: String = "INCOME"
const TX_EXPENSE: String = "EXPENSE"
const TX_DEPOSIT: String = "VAULT_DEPOSIT"
const TX_WITHDRAW: String = "VAULT_WITHDRAW"
const TX_INTEREST: String = "VAULT_INTEREST"

## 货币类型标识
const CURRENCY_ACORN: String = "ACORN"
const CURRENCY_GOLD_ACORN: String = "GOLD_ACORN"
const CURRENCY_VAULT: String = "VAULT_SAVINGS"

## 每日发芽复利利率（默认 5%）
@export_range(0.0, 1.0, 0.005) var interest_rate: float = 0.05

## 是否在监听到 EventBus.day_advanced 时自动结算当日金库复利
## （默认关闭，交由金库面板或日程控制器显式调用 apply_daily_interest() 以获取发芽返回值并避免重复计息）
@export var auto_apply_interest_on_new_day: bool = false

## 最大保留流水条数（防止长线存档内存无限增长）
@export_range(50, 5000, 50) var max_transaction_history: int = 500

## 普通橡果（日常流通零钱）
var acorns: int = 0

## 金橡果（高阶资产，用于解锁特殊奇遇或稀有藏品）
var gold_acorns: int = 0

## 老橡树金库存款本息合计
var vault_savings: int = 0

## 交易流水记录数组，每项为结构化 Dictionary
var transactions: Array[Dictionary] = []

## 当前记录的游戏天数（用于流水时间戳标记）
var _current_day: int = 1


func _ready() -> void:
	EventBus.day_advanced.connect(_on_day_advanced)


# ==============================================================================
# 普通橡果（日常零钱）接口
# ==============================================================================

## 增加普通橡果并派发全局信号
func add_acorns(amount: int, reason: String = "获得橡果") -> void:
	if amount <= 0:
		push_warning("[EconomyManager] add_acorns 调用被忽略，金额必须大于 0（传入值: %d）" % amount)
		return

	acorns += amount
	_record_transaction(TX_INCOME, CURRENCY_ACORN, amount, acorns, reason)
	EventBus.acorns_changed.emit(acorns, amount)


## 消费普通橡果；余额充足时扣款并返回 true，余额不足时返回 false
func spend_acorns(amount: int, reason: String = "日常消费") -> bool:
	if amount < 0:
		push_warning("[EconomyManager] spend_acorns 金额不能为负数（传入值: %d）" % amount)
		return false
	if amount == 0:
		return true
	if acorns < amount:
		return false

	acorns -= amount
	_record_transaction(TX_EXPENSE, CURRENCY_ACORN, -amount, acorns, reason)
	EventBus.acorns_changed.emit(acorns, -amount)
	return true


# ==============================================================================
# 金橡果（高阶资产）接口
# ==============================================================================

## 增加金橡果并派发全局信号
func add_gold_acorns(amount: int, reason: String = "获得金橡果") -> void:
	if amount <= 0:
		push_warning("[EconomyManager] add_gold_acorns 调用被忽略，金额必须大于 0（传入值: %d）" % amount)
		return

	gold_acorns += amount
	_record_transaction(TX_INCOME, CURRENCY_GOLD_ACORN, amount, gold_acorns, reason)
	EventBus.gold_acorns_changed.emit(gold_acorns, amount)


## 消耗金橡果；余额充足时扣款并返回 true，否则返回 false
func spend_gold_acorns(amount: int, reason: String = "高阶兑换") -> bool:
	if amount < 0:
		push_warning("[EconomyManager] spend_gold_acorns 金额不能为负数（传入值: %d）" % amount)
		return false
	if amount == 0:
		return true
	if gold_acorns < amount:
		return false

	gold_acorns -= amount
	_record_transaction(TX_EXPENSE, CURRENCY_GOLD_ACORN, -amount, gold_acorns, reason)
	EventBus.gold_acorns_changed.emit(gold_acorns, -amount)
	return true


# ==============================================================================
# 老橡树金库（储蓄与复利系统）接口
# ==============================================================================

## 将手持普通橡果存入老橡树金库；成功返回 true
func deposit_to_vault(amount: int) -> bool:
	if amount <= 0 or acorns < amount:
		return false

	acorns -= amount
	vault_savings += amount

	_record_transaction(TX_DEPOSIT, CURRENCY_VAULT, amount, vault_savings, "存入老橡树金库")
	EventBus.acorns_changed.emit(acorns, -amount)
	EventBus.vault_savings_changed.emit(vault_savings, amount)
	return true


## 从老橡树金库取出普通橡果至随身钱袋；成功返回 true
func withdraw_from_vault(amount: int) -> bool:
	if amount <= 0 or vault_savings < amount:
		return false

	vault_savings -= amount
	acorns += amount

	_record_transaction(TX_WITHDRAW, CURRENCY_VAULT, -amount, vault_savings, "从老橡树金库取出")
	EventBus.vault_savings_changed.emit(vault_savings, -amount)
	EventBus.acorns_changed.emit(acorns, amount)
	return true


## 结算老橡树金库每日发芽复利，返回当日实际产生的利息橡果数
## 采用向下取整（floori），鼓励玩家积累本金体验延迟满足与复利增长效应
func apply_daily_interest() -> int:
	if vault_savings <= 0 or interest_rate <= 0.0:
		return 0

	var earned_interest: int = floori(float(vault_savings) * interest_rate)
	if earned_interest <= 0:
		return 0

	vault_savings += earned_interest
	_record_transaction(
		TX_INTEREST,
		CURRENCY_VAULT,
		earned_interest,
		vault_savings,
		"老橡树金库发芽复利（利率 %.1f%%）" % [interest_rate * 100.0]
	)
	EventBus.vault_savings_changed.emit(vault_savings, earned_interest)
	return earned_interest


## 获取当前游戏内天数
func get_current_day() -> int:
	return _current_day


## 获取玩家当前普通橡果总净值（随身零钱 + 金库存款）
func get_total_acorn_net_worth() -> int:
	return acorns + vault_savings


## 获取交易流水的只读副本
func get_transaction_history() -> Array[Dictionary]:
	return transactions.duplicate(true)


## 重置所有经济与金库状态（用于主菜单开启全新冒险）
func reset_economy() -> void:
	acorns = 0
	gold_acorns = 0
	vault_savings = 0
	_current_day = 1
	transactions.clear()
	EventBus.acorns_changed.emit(acorns, 0)
	EventBus.gold_acorns_changed.emit(gold_acorns, 0)
	EventBus.vault_savings_changed.emit(vault_savings, 0)


## 导出供 SaveManager 序列化的经济系统快照字典
func export_save_data() -> Dictionary:
	return {
		"acorns": acorns,
		"gold_acorns": gold_acorns,
		"vault_savings": vault_savings,
		"transactions": transactions.duplicate(true),
	}


## 从存档字典恢复经济系统状态与历史流水，并广播同步 UI
func restore_save_data(data: Dictionary, restored_day: int = 1) -> void:
	_current_day = maxi(1, restored_day)
	acorns = maxi(0, int(data.get("acorns", 0)))
	gold_acorns = maxi(0, int(data.get("gold_acorns", 0)))
	vault_savings = maxi(0, int(data.get("vault_savings", 0)))

	transactions.clear()
	var raw_tx_list: Variant = data.get("transactions", [])
	if typeof(raw_tx_list) == TYPE_ARRAY:
		var parsed_list: Array = raw_tx_list
		for item: Variant in parsed_list:
			if typeof(item) == TYPE_DICTIONARY:
				var entry_raw: Dictionary = item
				transactions.append({
					"day": int(entry_raw.get("day", _current_day)),
					"timestamp_unix": int(entry_raw.get("timestamp_unix", 0)),
					"type": str(entry_raw.get("type", TX_INCOME)),
					"currency": str(entry_raw.get("currency", CURRENCY_ACORN)),
					"delta": int(entry_raw.get("delta", 0)),
					"balance_after": int(entry_raw.get("balance_after", 0)),
					"note": str(entry_raw.get("note", "")),
				})
		while transactions.size() > max_transaction_history:
			transactions.pop_front()

	EventBus.acorns_changed.emit(acorns, 0)
	EventBus.gold_acorns_changed.emit(gold_acorns, 0)
	EventBus.vault_savings_changed.emit(vault_savings, 0)
	EventBus.day_advanced.emit(_current_day)


# ==============================================================================
# 内部辅助与回调
# ==============================================================================

func _on_day_advanced(new_day: int) -> void:
	_current_day = new_day
	if auto_apply_interest_on_new_day:
		apply_daily_interest()


func _record_transaction(
	tx_type: String,
	currency: String,
	delta: int,
	balance_after: int,
	note: String
) -> void:
	var entry: Dictionary = {
		"day": _current_day,
		"timestamp_unix": int(Time.get_unix_time_from_system()),
		"type": tx_type,
		"currency": currency,
		"delta": delta,
		"balance_after": balance_after,
		"note": note,
	}
	transactions.append(entry)

	if transactions.size() > max_transaction_history:
		transactions.pop_front()
