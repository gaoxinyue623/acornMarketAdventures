## 主城《橡果集市》世界场景脚本
## 场景内 UI 渲染与小游戏弹窗调度已解耦移交至 UI/HUDLabel (hud.gd) 与 UI/MinigameLayer (ui_manager.gd)。
extends Node2D

## 新档初次进入橡果集市时发放的初始橡果数
@export var starting_acorns: int = 100


func _ready() -> void:
	var has_any_currency: bool = (
		EconomyManager.acorns > 0
		or EconomyManager.vault_savings > 0
		or EconomyManager.gold_acorns > 0
	)
	if not has_any_currency and EconomyManager.transactions.is_empty() and starting_acorns > 0:
		EconomyManager.add_acorns(starting_acorns, "初入橡果集市启动资金")
