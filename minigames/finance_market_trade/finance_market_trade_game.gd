## 《集市套利与真假鉴定》小游戏主控制器
## 继承自 MinigameBase，采用【纯逻辑引擎 (MarketTradeEngine) + 皮肤资源 (MarketTradeSkin) + 视图适配层】三层解耦架构：
## 1. 替换贴图：只需在检查器拖入配置好立绘/九宫格贴图的 MarketTradeSkin (.tres)。
## 2. 替换整个 UI 场景树：关闭 use_builtin_watercolor_layout，监听本类信号并调用 select_stall / submit_current_answer 即可。
class_name FinanceMarketTradeGame
extends MinigameBase

## 视图层解耦信号：外部自定义 UI 场景可通过监听这些信号渲染画面，无需耦合内部逻辑
signal challenge_loaded(challenge_data: Dictionary)
signal stall_selected(stall_index: int)
signal submission_evaluated(evaluation: Dictionary, current_score: int)

@export_group("视觉皮肤与解耦配置")
## 吉卜力水彩皮肤配置资源（留空时自动启用温暖羊皮纸默认配色皮肤）
@export var skin: MarketTradeSkin
## 是否自动生成内置的轻量可玩账本界面（后续制作专属水彩 .tscn 界面后可设为 false）
@export var use_builtin_watercolor_layout: bool = true
## 答对后是否跳过解析展示、立即关闭结算（默认 false：展示解析并点击“收下账本”完成）
@export var instant_finish_on_solve: bool = false

@export_group("独立运行调试（F6 单场景测试用）")
## 单独运行本场景时是否自动开局
@export var auto_start_when_standalone: bool = true
## 单独运行时的默认测试难度（1=性价比凑整, 2=跨摊套利, 3=证词打假+最优套利）
@export_range(1, 3, 1) var standalone_debug_difficulty: int = Difficulty.EXPLORE

## 满分基准与单次试错扣分
const BASE_MAX_SCORE: int = 100
const WRONG_ATTEMPT_PENALTY: int = 15
const MIN_CLEAR_SCORE: int = 40

## 纯逻辑引擎实例
var _engine: MarketTradeEngine
## 当前局随机生成的题目数据
var _challenge: Dictionary = {}
## 玩家当前选中的摊位下标（-1 表示尚未选择）
var _selected_stall_index: int = -1
## 本局累计答错次数
var _wrong_attempts: int = 0
## 当前计算得分
var _current_score: int = BASE_MAX_SCORE
## 是否已答对等待最终确认领奖
var _is_challenge_solved: bool = false

# 内置轻量视图节点引用（仅在 use_builtin_watercolor_layout 开启时构建）
var _ui_built: bool = false
var _title_label: Label
var _subtitle_label: Label
var _score_badge_label: Label
var _debug_bar: HBoxContainer
var _rule_label: Label
var _clues_panel: PanelContainer
var _clues_vbox: VBoxContainer
var _cards_hbox: HBoxContainer
var _card_panels: Array[PanelContainer] = []
var _card_select_buttons: Array[Button] = []
var _value_prompt_label: Label
var _value_spin_box: SpinBox
var _feedback_label: Label
var _submit_button: Button


func _ready() -> void:
	super._ready()
	if game_id.is_empty():
		game_id = "finance_market_trade"
	if skin == null:
		skin = MarketTradeSkin.new()

	if use_builtin_watercolor_layout:
		_ensure_builtin_layout()

	# 若在编辑器中按 F6 单独运行本场景，自动启动调试对局并显示难度切换栏
	if auto_start_when_standalone and get_parent() == get_tree().root and not is_running:
		start_game(standalone_debug_difficulty, {"standalone_preview": true})


# ==============================================================================
# 重写 MinigameBase 生命周期钩子
# ==============================================================================

func _on_game_started(difficulty: int, context: Dictionary) -> void:
	var custom_seed: int = int(context.get("seed", 0))
	_engine = MarketTradeEngine.new(custom_seed)

	_selected_stall_index = -1
	_wrong_attempts = 0
	_current_score = BASE_MAX_SCORE
	_is_challenge_solved = false
	_challenge = _engine.generate_challenge(difficulty)

	if use_builtin_watercolor_layout:
		_ensure_builtin_layout()
		_render_challenge_to_builtin_ui()

	challenge_loaded.emit(_challenge.duplicate(true))


# ==============================================================================
# 供内置按钮或外部自定义吉卜力 UI 调用的业务交互 API
# ==============================================================================

## 选择目标摊位（难度 1/2 为交易摊位，难度 3 为指认卖假货的奸商摊位）
func select_stall(stall_index: int) -> void:
	if not is_running or _is_challenge_solved:
		return
	var stalls: Array = _challenge.get("stalls", [])
	if stall_index < 0 or stall_index >= stalls.size():
		return

	_selected_stall_index = stall_index
	if use_builtin_watercolor_layout:
		_refresh_card_selection_styles()
	stall_selected.emit(_selected_stall_index)


## 提交当前选择的摊位与计算数值进行核验
func submit_answer(submitted_value: int) -> Dictionary:
	if not is_running:
		return {}

	if _is_challenge_solved:
		_complete_with_rewards()
		return {"is_correct": true}

	var eval_result: Dictionary = _engine.evaluate_submission(
		_challenge,
		_selected_stall_index,
		submitted_value
	)

	if bool(eval_result.get("is_correct", false)):
		_is_challenge_solved = true
		submission_evaluated.emit(eval_result, _current_score)

		if instant_finish_on_solve:
			_complete_with_rewards()
		elif use_builtin_watercolor_layout:
			_show_solved_state_on_ui(str(eval_result.get("feedback", "")))
	else:
		if _selected_stall_index >= 0:
			_wrong_attempts += 1
			_current_score = maxi(MIN_CLEAR_SCORE, BASE_MAX_SCORE - _wrong_attempts * WRONG_ATTEMPT_PENALTY)

		submission_evaluated.emit(eval_result, _current_score)
		if use_builtin_watercolor_layout:
			_update_feedback_and_score_ui(str(eval_result.get("feedback", "")), false)

	return eval_result


## 通关结算出口：严格派发多维财商与逻辑洞察积分
func _complete_with_rewards() -> void:
	var score: int = _current_score
	finish_game(true, score, {"#机会成本": 10, "#逻辑推理": 10, "#风险识别": 5})


# ==============================================================================
# 可插拔轻量内置视图层（纯代码生成，零外部贴图依赖，支持 MarketTradeSkin 一键换肤）
# ==============================================================================

func _ensure_builtin_layout() -> void:
	if _ui_built:
		return
	_ui_built = true

	# 1. 半透明暖棕暗角遮罩
	var dimmer := ColorRect.new()
	dimmer.name = "BackdropDimmer"
	dimmer.color = skin.backdrop_dim_color
	dimmer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dimmer)

	# 2. 居中主账本容器
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var board_panel := PanelContainer.new()
	board_panel.custom_minimum_size = Vector2(920, 560)
	board_panel.add_theme_stylebox_override("panel", _make_board_stylebox())
	center.add_child(board_panel)

	# 可选水彩底图贴图挂载层
	if skin.board_background_texture != null:
		var bg_tex := TextureRect.new()
		bg_tex.texture = skin.board_background_texture
		bg_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		bg_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		bg_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
		board_panel.add_child(bg_tex)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 28)
	margin.add_theme_constant_override("margin_right", 28)
	margin.add_theme_constant_override("margin_top", 22)
	margin.add_theme_constant_override("margin_bottom", 22)
	board_panel.add_child(margin)

	var root_vbox := VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", 14)
	margin.add_child(root_vbox)

	# 3. 顶部标题栏 + 评分徽章 + 调试切题栏
	var header_hbox := HBoxContainer.new()
	header_hbox.add_theme_constant_override("separation", 12)
	root_vbox.add_child(header_hbox)

	var title_vbox := VBoxContainer.new()
	title_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_vbox.add_theme_constant_override("separation", 4)
	header_hbox.add_child(title_vbox)

	_title_label = Label.new()
	_title_label.add_theme_font_size_override("font_size", 22)
	_title_label.add_theme_color_override("font_color", skin.ink_primary_color)
	title_vbox.add_child(_title_label)

	_subtitle_label = Label.new()
	_subtitle_label.add_theme_font_size_override("font_size", 15)
	_subtitle_label.add_theme_color_override("font_color", skin.ink_muted_color)
	title_vbox.add_child(_subtitle_label)

	_score_badge_label = Label.new()
	_score_badge_label.add_theme_font_size_override("font_size", 15)
	_score_badge_label.add_theme_color_override("font_color", skin.accent_moss_green)
	header_hbox.add_child(_score_badge_label)

	# 仅在 F6 单场景独立预览模式下显示的快速切题栏（正式世界触发时自动隐藏）
	_debug_bar = HBoxContainer.new()
	_debug_bar.visible = false
	_debug_bar.add_theme_constant_override("separation", 4)
	header_hbox.add_child(_debug_bar)
	for diff_lv: int in [1, 2, 3]:
		var dbg_btn := Button.new()
		dbg_btn.text = "测D%d" % diff_lv
		var target_lv: int = diff_lv
		dbg_btn.pressed.connect(func() -> void:
			start_game(target_lv, {"standalone_preview": true})
		)
		_debug_bar.add_child(dbg_btn)

	# 4. 集市规则条与 NPC 证词卷轴区
	_clues_panel = PanelContainer.new()
	_clues_panel.add_theme_stylebox_override("panel", _make_clue_stylebox())
	root_vbox.add_child(_clues_panel)

	var clue_inner := VBoxContainer.new()
	clue_inner.add_theme_constant_override("separation", 6)
	_clues_panel.add_child(clue_inner)

	_rule_label = Label.new()
	_rule_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rule_label.add_theme_font_size_override("font_size", 14)
	_rule_label.add_theme_color_override("font_color", skin.ink_primary_color)
	clue_inner.add_child(_rule_label)

	_clues_vbox = VBoxContainer.new()
	_clues_vbox.add_theme_constant_override("separation", 4)
	clue_inner.add_child(_clues_vbox)

	# 5. 三家摊位卡片横向容器
	_cards_hbox = HBoxContainer.new()
	_cards_hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_cards_hbox.add_theme_constant_override("separation", 16)
	root_vbox.add_child(_cards_hbox)

	# 6. 底部账本核算输入栏
	var action_hbox := HBoxContainer.new()
	action_hbox.alignment = BoxContainer.ALIGNMENT_END
	action_hbox.add_theme_constant_override("separation", 12)
	root_vbox.add_child(action_hbox)

	_value_prompt_label = Label.new()
	_value_prompt_label.add_theme_font_size_override("font_size", 16)
	_value_prompt_label.add_theme_color_override("font_color", skin.ink_primary_color)
	action_hbox.add_child(_value_prompt_label)

	_value_spin_box = SpinBox.new()
	_value_spin_box.min_value = 0
	_value_spin_box.max_value = 99999
	_value_spin_box.step = 1
	_value_spin_box.rounded = true
	_value_spin_box.custom_minimum_size = Vector2(130, 38)
	action_hbox.add_child(_value_spin_box)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	action_hbox.add_child(spacer)

	var cancel_btn := Button.new()
	cancel_btn.text = "合上账本（离开）"
	cancel_btn.custom_minimum_size = Vector2(140, 40)
	cancel_btn.pressed.connect(abort_game)
	action_hbox.add_child(cancel_btn)

	_submit_button = Button.new()
	_submit_button.text = "核对并提交账本"
	_submit_button.custom_minimum_size = Vector2(180, 40)
	_submit_button.pressed.connect(_on_submit_button_pressed)
	action_hbox.add_child(_submit_button)

	# 7. 反馈与推理复盘提示区
	_feedback_label = Label.new()
	_feedback_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_feedback_label.custom_minimum_size = Vector2(0, 42)
	_feedback_label.add_theme_font_size_override("font_size", 14)
	_feedback_label.add_theme_color_override("font_color", skin.ink_muted_color)
	root_vbox.add_child(_feedback_label)


func _render_challenge_to_builtin_ui() -> void:
	var diff_names: Dictionary = {1: "难度Ⅰ·轻松探索", 2: "难度Ⅱ·进阶套利", 3: "难度Ⅲ·硬核鉴伪"}
	var badge_prefix: String = str(diff_names.get(current_difficulty, "集市挑战"))
	_title_label.text = "【%s】%s" % [badge_prefix, str(_challenge.get("title", ""))]
	_subtitle_label.text = str(_challenge.get("subtitle", ""))
	_rule_label.text = str(_challenge.get("rule_banner", ""))
	_value_prompt_label.text = str(_challenge.get("value_input_label", "计算结果："))
	_value_spin_box.value = 0
	_value_spin_box.editable = true
	_submit_button.text = "核对并提交账本"
	_feedback_label.text = "请点选上方目标摊位卡片，并填写你核算出的橡果数额。"
	_feedback_label.add_theme_color_override("font_color", skin.ink_muted_color)
	_score_badge_label.text = "当前评级分：%d" % _current_score
	_debug_bar.visible = bool(current_context.get("standalone_preview", false))

	# 渲染 NPC 证词列表（难度 3 专属）
	for child: Node in _clues_vbox.get_children():
		child.queue_free()

	var clues: Array = _challenge.get("clues", [])
	_clues_vbox.visible = not clues.is_empty()
	for raw_clue: Variant in clues:
		var clue_lbl := Label.new()
		clue_lbl.text = "• " + str(raw_clue)
		clue_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		clue_lbl.add_theme_font_size_override("font_size", 14)
		clue_lbl.add_theme_color_override("font_color", skin.accent_berry_red)
		_clues_vbox.add_child(clue_lbl)

	# 渲染三家摊位卡片
	for child: Node in _cards_hbox.get_children():
		child.queue_free()
	_card_panels.clear()
	_card_select_buttons.clear()

	var stalls: Array = _challenge.get("stalls", [])
	var action_text: String = str(_challenge.get("selection_action_label", "选择此摊位"))

	for i: int in range(stalls.size()):
		var stall_data: Dictionary = stalls[i]
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.add_theme_stylebox_override("panel", _get_card_stylebox(false))
		_cards_hbox.add_child(card)
		_card_panels.append(card)

		var card_vbox := VBoxContainer.new()
		card_vbox.add_theme_constant_override("separation", 8)
		card.add_child(card_vbox)

		# 预留吉卜力水彩商贩立绘与货物图标插槽（若皮肤已配置 Texture2D 则自动展示）
		var portrait_tex: Texture2D = skin.get_merchant_portrait(str(stall_data.get("merchant_id", "")))
		var item_tex: Texture2D = skin.get_commodity_icon(str(stall_data.get("commodity_id", "")))
		if portrait_tex != null or item_tex != null:
			var art_row := HBoxContainer.new()
			art_row.alignment = BoxContainer.ALIGNMENT_CENTER
			art_row.add_theme_constant_override("separation", 10)
			card_vbox.add_child(art_row)
			if portrait_tex != null:
				var p_rect := TextureRect.new()
				p_rect.texture = portrait_tex
				p_rect.custom_minimum_size = Vector2(76, 76)
				p_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				p_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				art_row.add_child(p_rect)
			if item_tex != null:
				var i_rect := TextureRect.new()
				i_rect.texture = item_tex
				i_rect.custom_minimum_size = Vector2(54, 54)
				i_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				i_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				art_row.add_child(i_rect)

		var stall_header := Label.new()
		stall_header.text = str(stall_data.get("stall_title", "集市摊位"))
		stall_header.add_theme_font_size_override("font_size", 17)
		stall_header.add_theme_color_override("font_color", skin.ink_primary_color)
		card_vbox.add_child(stall_header)

		var sep := HSeparator.new()
		card_vbox.add_child(sep)

		var lines: Array = stall_data.get("card_lines", [])
		for raw_line: Variant in lines:
			var line_lbl := Label.new()
			line_lbl.text = str(raw_line)
			line_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			line_lbl.add_theme_font_size_override("font_size", 14)
			line_lbl.add_theme_color_override("font_color", skin.ink_primary_color)
			card_vbox.add_child(line_lbl)

		var fill_spacer := Control.new()
		fill_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
		card_vbox.add_child(fill_spacer)

		var select_btn := Button.new()
		select_btn.text = action_text
		select_btn.custom_minimum_size = Vector2(0, 36)
		var bound_idx: int = i
		select_btn.pressed.connect(func() -> void: select_stall(bound_idx))
		card_vbox.add_child(select_btn)
		_card_select_buttons.append(select_btn)


func _refresh_card_selection_styles() -> void:
	var action_text: String = str(_challenge.get("selection_action_label", "选择此摊位"))
	var selected_prefix: String = "✓ 已指认奸商" if current_difficulty == 3 else "✓ 已选定摊位"

	for i: int in range(_card_panels.size()):
		var is_sel: bool = (i == _selected_stall_index)
		_card_panels[i].add_theme_stylebox_override("panel", _get_card_stylebox(is_sel))
		_card_select_buttons[i].text = selected_prefix if is_sel else action_text


func _update_feedback_and_score_ui(message: String, is_success: bool) -> void:
	_score_badge_label.text = "当前评级分：%d" % _current_score
	_feedback_label.text = message
	_feedback_label.add_theme_color_override(
		"font_color",
		skin.accent_moss_green if is_success else skin.accent_berry_red
	)


func _show_solved_state_on_ui(message: String) -> void:
	_update_feedback_and_score_ui("★ " + message, true)
	_value_spin_box.editable = false
	for btn: Button in _card_select_buttons:
		btn.disabled = true
	_submit_button.text = "收下橡果账本（完成结算）"
	_submit_button.grab_focus()


func _on_submit_button_pressed() -> void:
	# 确保用户在 SpinBox 输入框尚未敲回车失焦时，最新键入的数字也能立即同步生效
	var line_edit: LineEdit = _value_spin_box.get_line_edit()
	if is_instance_valid(line_edit) and line_edit.text.strip_edges().is_valid_int():
		_value_spin_box.value = float(line_edit.text.strip_edges().to_int())

	submit_answer(roundi(_value_spin_box.value))


# ==============================================================================
# 默认水彩羊皮纸 StyleBox 生成器（当 MarketTradeSkin 未提供贴图样式时兜底）
# ==============================================================================

func _make_board_stylebox() -> StyleBox:
	if skin.board_panel_style != null:
		return skin.board_panel_style
	var sb := StyleBoxFlat.new()
	sb.bg_color = skin.parchment_bg_color
	sb.border_color = skin.border_wood_color
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(14)
	sb.shadow_color = Color(0.10, 0.07, 0.04, 0.28)
	sb.shadow_size = 16
	return sb


func _make_clue_stylebox() -> StyleBox:
	if skin.clue_box_style != null:
		return skin.clue_box_style
	var sb := StyleBoxFlat.new()
	sb.bg_color = skin.card_bg_color.darkened(0.03)
	sb.border_color = skin.border_wood_color.lightened(0.12)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(12)
	return sb


func _get_card_stylebox(is_selected: bool) -> StyleBox:
	if is_selected and skin.stall_card_selected_style != null:
		return skin.stall_card_selected_style
	if not is_selected and skin.stall_card_normal_style != null:
		return skin.stall_card_normal_style

	var sb := StyleBoxFlat.new()
	var highlight_color: Color = skin.accent_berry_red if current_difficulty == 3 else skin.accent_moss_green
	sb.bg_color = skin.card_bg_color.lightened(0.02) if is_selected else skin.card_bg_color
	sb.border_color = highlight_color if is_selected else skin.border_wood_color
	sb.set_border_width_all(3 if is_selected else 1)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(14)
	return sb
