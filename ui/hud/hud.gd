## 顶部状态栏 HUD 脚本
## 可直接挂载在左上角的 Label 或 HBoxContainer 上（两者均继承自 Control）。
## 监听 EventBus 全局状态变动信号，实时刷新天数、双货币与体力文字。
class_name GameHUD
extends Control

@export_group("初始默认显示值")
@export var initial_day: int = 1
@export var initial_energy: int = 100
@export var initial_max_energy: int = 100

@export_group("快捷入口按钮")
## 右上角/状态栏旁的“思维手账”按钮引用（留空时自动查找同级 JournalButton 或自动生成）
@export var journal_button: Button
## 状态栏旁的《每日晨报》回看按钮引用（留空时自动查找同级 NewsButton 或自动生成）
@export var news_button: Button
## 状态栏旁的杂货铺入口按钮引用（留空时自动查找同级 ShopButton 或自动生成）
@export var shop_button: Button

## 晨报脚本引用：用 preload 常量而非全局类名，避免依赖编辑器生成的全局类名缓存
const NEWS_PANEL_SCRIPT: Script = preload("res://ui/news_panel/news_panel.gd")

var _current_day: int = 1
var _acorns: int = 0
var _gold_acorns: int = 0
var _energy: int = 100
var _max_energy: int = 100

## 内部绑定的文本标签（当脚本挂在 Label 上时指向自身；挂在 HBoxContainer 上时指向子 Label）
var _target_label: Label = null


func _ready() -> void:
	_resolve_target_label()
	_setup_journal_button()
	_setup_news_button()
	_setup_shop_button()

	_current_day = maxi(initial_day, EconomyManager.get_current_day())
	_energy = initial_energy
	_max_energy = initial_max_energy
	_acorns = EconomyManager.acorns
	_gold_acorns = EconomyManager.gold_acorns

	EventBus.acorns_changed.connect(_on_acorns_changed)
	EventBus.gold_acorns_changed.connect(_on_gold_acorns_changed)
	EventBus.energy_changed.connect(_on_energy_changed)
	EventBus.day_advanced.connect(_on_day_advanced)
	EventBus.minigame_requested.connect(_on_minigame_requested)
	EventBus.minigame_finished.connect(_on_minigame_finished)

	_update_display()


# ==============================================================================
# EventBus 信号监听回调
# ==============================================================================

func _on_acorns_changed(new_amount: int, _delta: int) -> void:
	_acorns = new_amount
	_update_display()


func _on_gold_acorns_changed(new_amount: int, _delta: int) -> void:
	_gold_acorns = new_amount
	_update_display()


func _on_energy_changed(new_energy: int, max_energy: int) -> void:
	_energy = new_energy
	_max_energy = max_energy
	_update_display()


func _on_day_advanced(new_day: int) -> void:
	_current_day = new_day
	_update_display()


# ==============================================================================
# UI 渲染辅助
# ==============================================================================

func _resolve_target_label() -> void:
	var host_node: Node = self
	if host_node is Label:
		_target_label = host_node as Label
		return

	# 若挂载在 HBoxContainer 等容器节点上，查找已有子 Label 或自动创建一个
	for child: Node in get_children():
		if child is Label:
			_target_label = child as Label
			return

	var auto_label := Label.new()
	auto_label.name = "StatusLabel"
	add_child(auto_label)
	_target_label = auto_label


func _update_display() -> void:
	if not is_instance_valid(_target_label):
		return

	_target_label.text = (
		"第 %d 天 | 橡果: %d | 金橡果: %d | 体力: %d/%d"
		% [_current_day, _acorns, _gold_acorns, _energy, _max_energy]
	)


# ==============================================================================
# “思维手账”入口按钮绑定与事件派发
# ==============================================================================

func _setup_journal_button() -> void:
	if journal_button == null:
		journal_button = get_node_or_null("JournalButton") as Button
	if journal_button == null and get_parent() != null:
		journal_button = get_parent().get_node_or_null("JournalButton") as Button

	# 若外层场景未预置按钮，则在父级 UI 层右上角自动创建一个绘本风“思维手账”按钮
	if journal_button == null and get_parent() != null:
		var auto_btn := Button.new()
		auto_btn.name = "JournalButton"
		auto_btn.text = "思维手账"
		auto_btn.position = Vector2(1130, 12)
		auto_btn.custom_minimum_size = Vector2(132, 38)
		get_parent().add_child.call_deferred(auto_btn)
		journal_button = auto_btn

	if is_instance_valid(journal_button):
		journal_button.pressed.connect(_on_journal_button_pressed)


func _on_journal_button_pressed() -> void:
	EventBus.minigame_requested.emit("journal", 1, {})


# ==============================================================================
# “每日晨报”入口按钮绑定与事件派发
# ==============================================================================

func _setup_news_button() -> void:
	if news_button == null:
		news_button = get_node_or_null("NewsButton") as Button
	if news_button == null and get_parent() != null:
		news_button = get_parent().get_node_or_null("NewsButton") as Button

	# 若外层场景未预置按钮，则在思维手账按钮左侧自动生成一个小小的“晨报”入口
	if news_button == null and get_parent() != null:
		var auto_btn := Button.new()
		auto_btn.name = "NewsButton"
		auto_btn.text = "晨报"
		auto_btn.position = Vector2(1004, 12)
		auto_btn.custom_minimum_size = Vector2(104, 38)
		get_parent().add_child.call_deferred(auto_btn)
		news_button = auto_btn

	if is_instance_valid(news_button):
		news_button.pressed.connect(_on_news_button_pressed)


## 随时回看当天的《每日晨报》（跨日结算时也会由 UIManager 自动弹出）
func _on_news_button_pressed() -> void:
	EventBus.minigame_requested.emit("daily_news", 1, {"source": "hud"})


# ==============================================================================
# “杂货铺”入口按钮绑定与事件派发
# ==============================================================================

func _setup_shop_button() -> void:
	if shop_button == null:
		shop_button = get_node_or_null("ShopButton") as Button
	if shop_button == null and get_parent() != null:
		shop_button = get_parent().get_node_or_null("ShopButton") as Button

	# 若外层场景未预置按钮，则在晨报按钮左侧自动生成“杂货铺”入口
	if shop_button == null and get_parent() != null:
		var auto_btn := Button.new()
		auto_btn.name = "ShopButton"
		auto_btn.text = "杂货铺"
		auto_btn.position = Vector2(878, 12)
		auto_btn.custom_minimum_size = Vector2(116, 38)
		get_parent().add_child.call_deferred(auto_btn)
		shop_button = auto_btn

	if is_instance_valid(shop_button):
		shop_button.pressed.connect(_on_shop_button_pressed)


## 打开动态杂货铺货架，查看今日单价并买入 / 卖出
func _on_shop_button_pressed() -> void:
	EventBus.minigame_requested.emit("shop", 1, {"source": "hud"})


# ==============================================================================
# 弹窗开关时的快捷入口禁用 / 恢复
# ==============================================================================

func _set_shortcut_buttons_disabled(disabled: bool) -> void:
	if is_instance_valid(journal_button):
		journal_button.disabled = disabled
	if is_instance_valid(news_button):
		news_button.disabled = disabled
	if is_instance_valid(shop_button):
		shop_button.disabled = disabled


func _on_minigame_requested(_game_id: String, _difficulty: int, _context: Dictionary) -> void:
	_set_shortcut_buttons_disabled(true)


func _on_minigame_finished(result: Dictionary) -> void:
	_set_shortcut_buttons_disabled(false)

	# 连续读报后完成低买高卖套利，点亮【#机会成本】洞察
	NEWS_PANEL_SCRIPT.notify_arbitrage_settled(
		str(result.get("game_id", "")),
		bool(result.get("is_win", false))
	)
