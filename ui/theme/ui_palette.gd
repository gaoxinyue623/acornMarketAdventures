## 全局 UI 绘本固定色板与 AI 生图提示词构建工具
## 集中维护《橡果集市奇遇记》5 大标准色值与四大资产标准 Prompt 拼接方法。
class_name UIPalette
extends RefCounted

# ==============================================================================
# 一、 固定 5 色板（与 AGENTS.md 视觉规范严格对齐）
# ==============================================================================

## 深棕描边 / 正文文字：#4A3728（替代纯黑，呈现温暖绘本墨线感）
const INK_DARK_BROWN: Color = Color("#4A3728")

## 羊皮纸 / 面板底色：#FAF3E0（柔和护眼底色）
const PARCHMENT_BG: Color = Color("#FAF3E0")

## 金币暖黄（强调 / 收益）：#F4C430
const COIN_WARM_YELLOW: Color = Color("#F4C430")

## 森林嫩绿（需要 / 安全 / 储蓄）：#6BAE6E
const FOREST_SOFT_GREEN: Color = Color("#6BAE6E")

## 珊瑚橘红（想要 / 警告 / 风险）：#E87A5D
const CORAL_TERRACOTTA: Color = Color("#E87A5D")

# ==============================================================================
# 二、 全局锁死生图锚点与负面词
# ==============================================================================

const STYLE_SUFFIX: String = (
	"whimsical children's storybook illustration style, soft watercolor and gouache texture, "
	+ "warm cozy daylight, clean rounded dark brown ink outlines, pastel forest color palette, "
	+ "charming 2D game art, high clarity, kid-friendly"
)

const NEGATIVE_PROMPT: String = (
	"3D render, realistic photo, dark horror, gritty, sharp scary edges, neon colors, "
	+ "messy sketch, text, watermark, gibberish letters, cluttered background"
)


## 1. 构建 Q 版角色 / NPC 生图提示词（纯白底全身立绘）
static func build_character_prompt(character_desc_en: String) -> String:
	return (
		"Full body 2D game character sprite of %s, friendly smiling expression, "
		+ "dynamic standing pose, isolated on a solid plain white background, %s"
	) % [character_desc_en.strip_edges(), STYLE_SUFFIX]


## 2. 构建道具 / 装备 / 图标生图提示词（左上光源 + 纯白底）
static func build_item_prompt(item_desc_en: String) -> String:
	return (
		"2D game item icon of %s, centered composition, top-left warm lighting, "
		+ "thick clean rounded outlines, chunky cute proportions, "
		+ "isolated on a solid plain white background, %s"
	) % [item_desc_en.strip_edges(), STYLE_SUFFIX]


## 3. 构建俯视角 3/4 冒险地图生图提示词（无角色、无 UI）
static func build_map_prompt(scene_desc_en: String) -> String:
	return (
		"2D top-down 3/4 view game environment map of %s, open walkable paths, "
		+ "bright inviting atmosphere, no characters, no UI, %s"
	) % [scene_desc_en.strip_edges(), STYLE_SUFFIX]


## 4. 构建九宫格 UI 边框与面板生图提示词（正视角、中心留白无字、纯白底）
static func build_ui_frame_prompt(frame_desc_en: String) -> String:
	return (
		"2D game UI panel frame design, %s, flat front-facing view, "
		+ "empty blank center space with no text, isolated on a solid plain white background, %s"
	) % [frame_desc_en.strip_edges(), STYLE_SUFFIX]
