@tool
## 《橡果集市奇遇记》全局主题一键构建脚本
## 使用方式：在 Godot 脚本编辑器中打开本文件，点击顶部菜单【文件 (File) -> 运行 (Run)】（Cmd+Shift+X），
## 即可按标准 5 色板重新生成并覆盖保存 res://ui/theme/acorn_theme.tres。
extends EditorScript

const OUTPUT_THEME_PATH: String = "res://ui/theme/acorn_theme.tres"
const PARCHMENT_FRAME_TEX_PATH: String = "res://assets/art/ui/ui_parchment_frame.png"


func _run() -> void:
	var theme := Theme.new()
	theme.default_font_size = 16

	# 1. 方式 A：PanelContainer 默认使用九宫格 StyleBoxTexture 羊皮纸边框自适应拉伸
	var flat_panel_sb := StyleBoxFlat.new()
	flat_panel_sb.bg_color = UIPalette.PARCHMENT_BG
	flat_panel_sb.border_color = UIPalette.INK_DARK_BROWN
	flat_panel_sb.set_border_width_all(3)
	flat_panel_sb.set_corner_radius_all(14)
	flat_panel_sb.set_content_margin_all(18)
	theme.set_stylebox("panel", "Panel", flat_panel_sb)

	if ResourceLoader.exists(PARCHMENT_FRAME_TEX_PATH):
		var tex_panel_sb := StyleBoxTexture.new()
		tex_panel_sb.texture = load(PARCHMENT_FRAME_TEX_PATH) as Texture2D
		tex_panel_sb.texture_margin_left = 72.0
		tex_panel_sb.texture_margin_top = 72.0
		tex_panel_sb.texture_margin_right = 72.0
		tex_panel_sb.texture_margin_bottom = 72.0
		tex_panel_sb.content_margin_left = 48.0
		tex_panel_sb.content_margin_right = 48.0
		tex_panel_sb.content_margin_top = 40.0
		tex_panel_sb.content_margin_bottom = 40.0
		theme.set_stylebox("panel", "PanelContainer", tex_panel_sb)
	else:
		theme.set_stylebox("panel", "PanelContainer", flat_panel_sb)

	# 2. 正文标签默认深棕墨水色 (#4A3728)
	theme.set_color("font_color", "Label", UIPalette.INK_DARK_BROWN)
	theme.set_font_size("font_size", "Label", 16)

	# 3. 森林绿主按钮 (#6BAE6E 常态 + #F4C430 暖黄悬停/聚焦强调)
	var btn_normal := StyleBoxFlat.new()
	btn_normal.bg_color = UIPalette.FOREST_SOFT_GREEN
	btn_normal.border_color = UIPalette.INK_DARK_BROWN
	btn_normal.set_border_width_all(2)
	btn_normal.set_corner_radius_all(12)
	btn_normal.content_margin_left = 18
	btn_normal.content_margin_right = 18
	btn_normal.content_margin_top = 9
	btn_normal.content_margin_bottom = 9

	var btn_hover: StyleBoxFlat = btn_normal.duplicate() as StyleBoxFlat
	btn_hover.bg_color = UIPalette.COIN_WARM_YELLOW

	var btn_pressed: StyleBoxFlat = btn_normal.duplicate() as StyleBoxFlat
	btn_pressed.bg_color = UIPalette.FOREST_SOFT_GREEN.darkened(0.16)

	var btn_focus := StyleBoxFlat.new()
	btn_focus.draw_center = false
	btn_focus.border_color = UIPalette.COIN_WARM_YELLOW
	btn_focus.set_border_width_all(3)
	btn_focus.set_corner_radius_all(12)

	theme.set_stylebox("normal", "Button", btn_normal)
	theme.set_stylebox("hover", "Button", btn_hover)
	theme.set_stylebox("pressed", "Button", btn_pressed)
	theme.set_stylebox("focus", "Button", btn_focus)

	theme.set_color("font_color", "Button", UIPalette.PARCHMENT_BG)
	theme.set_color("font_hover_color", "Button", UIPalette.INK_DARK_BROWN)
	theme.set_color("font_pressed_color", "Button", UIPalette.PARCHMENT_BG)
	theme.set_color("font_outline_color", "Button", UIPalette.INK_DARK_BROWN)
	theme.set_constant("outline_size", "Button", 2)

	var err: Error = ResourceSaver.save(theme, OUTPUT_THEME_PATH)
	if err == OK:
		print("[AcornThemeBuilder] 全局主题已生成保存至: ", OUTPUT_THEME_PATH)
	else:
		push_error("[AcornThemeBuilder] 保存主题失败，错误码: %d" % err)
