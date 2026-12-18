## 《集市套利与真假鉴定》视觉皮肤资源
## 将吉卜力水彩风贴图、立绘映射与配色从业务逻辑中抽离。
## 美术替换时只需新建 MarketTradeSkin (.tres) 并拖入贴图，无需改动任何算法或交互代码。
class_name MarketTradeSkin
extends Resource

@export_group("背景与面板贴图（可选，留空时使用水彩羊皮纸默认样式）")
## 小游戏主账本面板九宫格样式（优先使用 StyleBoxTexture 绘本木框）
@export var board_panel_style: StyleBox
## 小游戏主账本底图（例如水彩手绘橡木桌面或羊皮卷贴图）
@export var board_background_texture: Texture2D
## 摊位卡片常态 StyleBox（可替换为带手绘水彩边框的 StyleBoxTexture）
@export var stall_card_normal_style: StyleBox
## 摊位卡片选中态 StyleBox
@export var stall_card_selected_style: StyleBox
## 证词与情报卷轴区域 StyleBox
@export var clue_box_style: StyleBox

@export_group("立绘与商品图标字典（Key 对应引擎产出的语义 ID）")
## 商贩立绘映射，例如 { "merchant_badger": Texture2D, "merchant_fox": Texture2D, "merchant_owl": Texture2D }
@export var merchant_portraits: Dictionary = {}
## 商品图标映射，例如 { "amber_honey": Texture2D, "pine_tea": Texture2D, "truffle_jam": Texture2D }
@export var commodity_icons: Dictionary = {}

@export_group("温暖绘本水彩固定 5 色板（对齐 UIPalette 标准色值）")
## 半透明遮罩底色
@export var backdrop_dim_color: Color = Color(0.18, 0.13, 0.09, 0.58)
## 羊皮纸主面板底色 (#FAF3E0)
@export var parchment_bg_color: Color = UIPalette.PARCHMENT_BG
## 摊位卡片底色 (#FAF3E0 略提亮)
@export var card_bg_color: Color = Color(0.99, 0.97, 0.91, 1.0)
## 森林嫩绿（需要 / 安全 / 储蓄 #6BAE6E）
@export var accent_moss_green: Color = UIPalette.FOREST_SOFT_GREEN
## 珊瑚橘红（想要 / 警告 / 风险 #E87A5D）
@export var accent_berry_red: Color = UIPalette.CORAL_TERRACOTTA
## 金币暖黄（强调 / 收益 #F4C430）
@export var accent_coin_yellow: Color = UIPalette.COIN_WARM_YELLOW
## 深棕描边 / 正文文字 (#4A3728)
@export var ink_primary_color: Color = UIPalette.INK_DARK_BROWN
## 次要说明文字色
@export var ink_muted_color: Color = Color(0.44, 0.34, 0.26, 1.0)
## 圆润深棕勾线边框色 (#4A3728)
@export var border_wood_color: Color = UIPalette.INK_DARK_BROWN


## 根据商贩语义 Key 安全获取立绘贴图
func get_merchant_portrait(portrait_key: String) -> Texture2D:
	var tex: Variant = merchant_portraits.get(portrait_key, null)
	return tex as Texture2D if tex is Texture2D else null


## 根据商品语义 Key 安全获取图标贴图
func get_commodity_icon(icon_key: String) -> Texture2D:
	var tex: Variant = commodity_icons.get(icon_key, null)
	return tex as Texture2D if tex is Texture2D else null
