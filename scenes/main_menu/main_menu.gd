## 《橡果集市奇遇记》主菜单启动界面控制器
## 负责难度模式选择（默认探索模式）、写入全局难度至 EventBus 并跳转至橡果集市主城场景。
class_name MainMenu
extends Control

## 点击“开始冒险”后跳转的目标主城场景路径
const ACORN_MARKET_SCENE_PATH: String = "res://scenes/acorn_market/acorn_market.tscn"

## 杂货铺脚本引用：用 preload 常量调用其静态方法，避免依赖编辑器生成的全局类名缓存
const SHOP_PANEL_SCRIPT: Script = preload("res://ui/shop_panel/shop_panel.gd")

## 各难度模式的风味说明文案
const DIFFICULTY_DESCRIPTIONS: Dictionary = {
	MinigameBase.Difficulty.EXPLORE: "当前已选【探索模式】：轻松漫步集市，体验基础性价比与满减凑整乐趣。",
	MinigameBase.Difficulty.ADVANCED: "当前已选【进阶模式】：跨摊位低买高卖，综合考量本金周转、背篓容量与机会成本。",
	MinigameBase.Difficulty.HARDCORE: "当前已选【挑战模式】：结合 3 条 NPC 证词逻辑推理揪出假货奸商，核算最优真实利润。",
}

## 当前选中的难度（默认 1 = 探索模式）
var selected_difficulty: int = MinigameBase.Difficulty.EXPLORE

@onready var _explore_btn: Button = $CenterContainer/MenuCard/CardVBox/DifficultySection/DifficultyRow/ExploreBtn
@onready var _advanced_btn: Button = $CenterContainer/MenuCard/CardVBox/DifficultySection/DifficultyRow/AdvancedBtn
@onready var _hardcore_btn: Button = $CenterContainer/MenuCard/CardVBox/DifficultySection/DifficultyRow/HardcoreBtn
@onready var _difficulty_desc_label: Label = $CenterContainer/MenuCard/CardVBox/DifficultySection/DifficultyDescLabel
@onready var _action_row: HBoxContainer = $CenterContainer/MenuCard/CardVBox/ActionRow
@onready var _start_btn: Button = $CenterContainer/MenuCard/CardVBox/ActionRow/StartBtn
@onready var _quit_btn: Button = $CenterContainer/MenuCard/CardVBox/ActionRow/QuitBtn

var _continue_btn: Button = null
var _normal_diff_style: StyleBoxFlat
var _selected_diff_style: StyleBoxFlat


func _ready() -> void:
	_init_button_styles()
	_setup_continue_button()

	_explore_btn.pressed.connect(func() -> void: _select_difficulty(MinigameBase.Difficulty.EXPLORE))
	_advanced_btn.pressed.connect(func() -> void: _select_difficulty(MinigameBase.Difficulty.ADVANCED))
	_hardcore_btn.pressed.connect(func() -> void: _select_difficulty(MinigameBase.Difficulty.HARDCORE))

	_start_btn.pressed.connect(_on_start_adventure_pressed)
	_quit_btn.pressed.connect(_on_quit_game_pressed)

	# 默认选中探索模式（若本地存在存档，则自动同步预选上次存档的难度）
	var default_diff: int = MinigameBase.Difficulty.EXPLORE
	var summary: Dictionary = SaveManager.peek_save_summary()
	if not summary.is_empty():
		default_diff = int(summary.get("difficulty", MinigameBase.Difficulty.EXPLORE))
	_select_difficulty(default_diff)

	_refresh_continue_button_state(summary)
	if is_instance_valid(_continue_btn) and not _continue_btn.disabled:
		_continue_btn.grab_focus()
	else:
		_start_btn.grab_focus()


# ==============================================================================
# 难度切换与视觉高亮
# ==============================================================================

func _select_difficulty(difficulty: int) -> void:
	selected_difficulty = clampi(
		difficulty,
		MinigameBase.Difficulty.EXPLORE,
		MinigameBase.Difficulty.HARDCORE
	)

	var button_map: Dictionary = {
		MinigameBase.Difficulty.EXPLORE: _explore_btn,
		MinigameBase.Difficulty.ADVANCED: _advanced_btn,
		MinigameBase.Difficulty.HARDCORE: _hardcore_btn,
	}

	for diff_key: int in button_map.keys():
		var btn: Button = button_map[diff_key]
		var is_active: bool = (diff_key == selected_difficulty)
		btn.button_pressed = is_active
		var active_style: StyleBoxFlat = _selected_diff_style if is_active else _normal_diff_style
		btn.add_theme_stylebox_override("normal", active_style)
		btn.add_theme_stylebox_override("pressed", _selected_diff_style)
		btn.add_theme_stylebox_override("hover", _selected_diff_style if is_active else _normal_diff_style)
		btn.add_theme_color_override(
			"font_color",
			Color(0.99, 0.97, 0.92, 1.0) if is_active else Color(0.28, 0.20, 0.13, 1.0)
		)
		btn.add_theme_color_override(
			"font_pressed_color",
			Color(0.99, 0.97, 0.92, 1.0)
		)
		btn.add_theme_color_override(
			"font_hover_color",
			Color(0.99, 0.97, 0.92, 1.0) if is_active else Color(0.18, 0.12, 0.08, 1.0)
		)

	_difficulty_desc_label.text = str(DIFFICULTY_DESCRIPTIONS.get(selected_difficulty, ""))


func _init_button_styles() -> void:
	_normal_diff_style = StyleBoxFlat.new()
	_normal_diff_style.bg_color = Color(0.95, 0.91, 0.82, 1.0)
	_normal_diff_style.border_color = Color(0.68, 0.56, 0.42, 1.0)
	_normal_diff_style.set_border_width_all(2)
	_normal_diff_style.set_corner_radius_all(8)
	_normal_diff_style.set_content_margin_all(10)

	_selected_diff_style = StyleBoxFlat.new()
	_selected_diff_style.bg_color = Color(0.35, 0.52, 0.33, 1.0)
	_selected_diff_style.border_color = Color(0.23, 0.36, 0.21, 1.0)
	_selected_diff_style.set_border_width_all(2)
	_selected_diff_style.set_corner_radius_all(8)
	_selected_diff_style.set_content_margin_all(10)


# ==============================================================================
# “继续冒险”按钮初始化与状态刷新
# ==============================================================================

func _setup_continue_button() -> void:
	_continue_btn = _action_row.get_node_or_null("ContinueBtn") as Button
	if _continue_btn == null:
		_continue_btn = Button.new()
		_continue_btn.name = "ContinueBtn"
		_continue_btn.text = "继续冒险"
		_continue_btn.custom_minimum_size = Vector2(180, 50)
		_continue_btn.add_theme_font_size_override("font_size", 19)
		_action_row.add_child(_continue_btn)
		_action_row.move_child(_continue_btn, 0)

	if not _continue_btn.pressed.is_connected(_on_continue_adventure_pressed):
		_continue_btn.pressed.connect(_on_continue_adventure_pressed)


func _refresh_continue_button_state(summary: Dictionary = {}) -> void:
	if not is_instance_valid(_continue_btn):
		return

	var save_exists: bool = SaveManager.has_save()
	_continue_btn.disabled = not save_exists

	if save_exists:
		var info: Dictionary = summary if not summary.is_empty() else SaveManager.peek_save_summary()
		if not info.is_empty():
			_continue_btn.tooltip_text = (
				"读取本地存档：第 %d 天 | 随身橡果 %d | 金库存款 %d"
				% [
					int(info.get("current_day", 1)),
					int(info.get("acorns", 0)),
					int(info.get("vault_savings", 0)),
				]
			)
		else:
			_continue_btn.tooltip_text = "读取上次保存的冒险进度"
	else:
		_continue_btn.tooltip_text = "暂无本地存档记录"


# ==============================================================================
# 继续冒险、开始新冒险与退出游戏回调
# ==============================================================================

func _on_continue_adventure_pressed() -> void:
	if not SaveManager.has_save():
		_refresh_continue_button_state()
		return

	if not SaveManager.load_game():
		push_warning("[MainMenu] 读取本地存档失败，无法继续冒险。")
		_refresh_continue_button_state()
		return

	var err: Error = get_tree().change_scene_to_file(ACORN_MARKET_SCENE_PATH)
	if err != OK:
		push_error("[MainMenu] 继续冒险跳转主城场景失败，错误码: %d，路径: %s" % [err, ACORN_MARKET_SCENE_PATH])


func _on_start_adventure_pressed() -> void:
	# 1. 开启全新冒险：重置运行时经济与能力埋点数据，并写入玩家选定的全局难度
	EconomyManager.reset_economy()
	MarketManager.reset_market()
	InventoryManager.reset_inventory()
	AnalyticsManager.reset_analytics()
	# 清空杂货铺“交易日 + 商品”埋点去重缓存，保证新周目第一天能正常获得交易洞察
	SHOP_PANEL_SCRIPT.reset_trade_insight_cache()
	EventBus.set_global_difficulty(selected_difficulty)

	# 2. 跳转进入主城《橡果集市》场景
	var err: Error = get_tree().change_scene_to_file(ACORN_MARKET_SCENE_PATH)
	if err != OK:
		push_error("[MainMenu] 跳转主城场景失败，错误码: %d，路径: %s" % [err, ACORN_MARKET_SCENE_PATH])


func _on_quit_game_pressed() -> void:
	get_tree().quit()
