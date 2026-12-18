## 自定义道具数据资源
## 数据驱动设计：用于在编辑器中创建 .tres 道具资产，支撑背包、体力补给、奇遇任务及跨集市套利交易。
class_name ItemData
extends Resource

## 道具财商与玩法分类枚举
enum Category {
	NEED,   ## 必需品：维持探索体力或基础生存的刚性需求
	WANT,   ## 享受品：外观装饰、收藏或情绪消费（用于引导预算规划与延迟满足）
	TRADE,  ## 贸易商品：专供集市间低买高卖、供需波动与套利策略的核心货物
	QUEST,  ## 奇遇道具：推动主支线叙事或开启秘境逻辑机关的关键物品
}

@export_group("基础信息")
## 全局唯一道具 ID（如 "roasted_chestnut"、"amber_resin"）
@export var id: String = ""

## 面向玩家展示的名称
@export var display_name: String = ""

## 道具风味描述与效果说明（吉卜力童话叙事语调）
@export_multiline var description: String = ""

## 道具在背包与商店中显示的图标贴图
@export var icon: Texture2D

@export_group("经济与属性配置")
## 道具所属分类（必需 / 享受 / 贸易商品 / 奇遇道具）
@export var category: Category = Category.NEED

## 集市基准价格（普通橡果），作为各地集市供需波动系数与套利计算的锚点
@export_range(0, 999999, 1) var base_price: int = 10

## 使用后可恢复的行动体力值（仅大于 0 时视为可消耗补给）
@export_range(0, 999, 1) var energy_restore: int = 0


# ==============================================================================
# 便捷业务查询方法
# ==============================================================================

## 根据集市实时价格倍率计算当前交易单价（至少为 1 橡果，免费剧情道具除外）
func calculate_market_price(price_multiplier: float) -> int:
	if base_price <= 0:
		return 0
	return maxi(1, roundi(float(base_price) * maxf(0.0, price_multiplier)))


## 判断该道具是否可在普通集市中自由买卖
func is_tradable() -> bool:
	return category != Category.QUEST


## 判断该道具是否可被玩家主动食用/使用以恢复体力
func is_consumable_for_energy() -> bool:
	return energy_restore > 0


## 返回分类对应的中文可读标签，方便商店/背包 UI 角标展示
func get_category_display_name() -> String:
	match category:
		Category.NEED:
			return "必需"
		Category.WANT:
			return "享受"
		Category.TRADE:
			return "贸易商品"
		Category.QUEST:
			return "奇遇道具"
		_:
			return "未知"
