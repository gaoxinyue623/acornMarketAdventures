## 背包与持仓成本管理器（Autoload: InventoryManager）
## 维护玩家随身背包中每种商品的数量与【加权平均买入成本 avg_cost】，
## 供商店、低买高卖套利、思维手账（#机会成本 / #逻辑推理）等模块统一查询。
## 注意：作为 Autoload 单例挂载时，不声明同名 class_name，避免 Godot 4 单例命名冲突。
extends Node

## 背包内容变化时发出（便于 HUD / 商店界面刷新）
## item_id 为发生变动的商品；清空背包或整体读档恢复时传入空字符串表示“全量刷新”
signal inventory_changed(item_id: String)

## 背包数据：{ item_id: { "count": int, "avg_cost": float } }
## count 为持有件数；avg_cost 为当前这批存货的加权平均买入单价（单位：普通橡果）
var items: Dictionary = {}


## 增加商品并按加权平均重新计算平均买入成本
## 例：原有 10 件均价 12，再以 18 买入 10 件 -> 均价 (10*12 + 10*18) / 20 = 15
func add_item(item_id: String, count: int, unit_price: int) -> void:
	var clean_id: String = item_id.strip_edges()
	if clean_id.is_empty():
		push_warning("[InventoryManager] add_item 收到空的 item_id，已忽略")
		return
	if count <= 0:
		push_warning("[InventoryManager] add_item 的 count 必须为正整数（收到 %d），已忽略" % count)
		return

	var old_count: int = get_count(clean_id)
	var old_avg_cost: float = get_avg_cost(clean_id)
	var new_count: int = old_count + count

	# 加权平均：总成本 / 总件数（均价统一保留两位小数，避免浮点误差累积）
	var total_cost: float = float(old_count) * old_avg_cost + float(count) * float(maxi(0, unit_price))
	var new_avg_cost: float = snappedf(total_cost / float(new_count), 0.01)

	items[clean_id] = {
		"count": new_count,
		"avg_cost": new_avg_cost,
	}

	inventory_changed.emit(clean_id)


## 扣减商品数量；库存不足时不做任何修改并返回 false
## 数量归零时移除该条目（均价随之重置，避免残留旧成本影响下次买入）
func remove_item(item_id: String, count: int) -> bool:
	var clean_id: String = item_id.strip_edges()
	if clean_id.is_empty():
		push_warning("[InventoryManager] remove_item 收到空的 item_id")
		return false
	if count <= 0:
		push_warning("[InventoryManager] remove_item 的 count 必须为正整数（收到 %d）" % count)
		return false

	var current: int = get_count(clean_id)
	if current < count:
		push_warning(
			"[InventoryManager] 库存不足，无法移除 %d 件 %s（当前仅 %d 件）" % [count, clean_id, current]
		)
		return false

	var remaining: int = current - count
	if remaining <= 0:
		items.erase(clean_id)
	else:
		# 卖出不改变剩余存货的加权平均买入成本，仅同步持有件数
		items[clean_id] = {
			"count": remaining,
			"avg_cost": get_avg_cost(clean_id),
		}

	inventory_changed.emit(clean_id)
	return true


## 查询某商品的持有件数（不存在返回 0）
func get_count(item_id: String) -> int:
	var entry: Variant = items.get(item_id.strip_edges(), null)
	if typeof(entry) != TYPE_DICTIONARY:
		return 0
	return maxi(0, int((entry as Dictionary).get("count", 0)))


## 查询某商品的加权平均买入成本（不存在返回 0.0）
func get_avg_cost(item_id: String) -> float:
	var entry: Variant = items.get(item_id.strip_edges(), null)
	if typeof(entry) != TYPE_DICTIONARY:
		return 0.0
	return maxf(0.0, float((entry as Dictionary).get("avg_cost", 0.0)))


## 是否持有该商品
func has_item(item_id: String) -> bool:
	return get_count(item_id) > 0


## 查询某商品当前持仓成本总额（件数 × 平均买入成本）
func get_position_value(item_id: String) -> float:
	return snappedf(float(get_count(item_id)) * get_avg_cost(item_id), 0.01)


## 查询整个背包的持仓总成本（用于思维手账展示“沉没成本”）
func get_total_cost_basis() -> float:
	var total: float = 0.0
	for item_id: String in items.keys():
		total += get_position_value(item_id)
	return snappedf(total, 0.01)


## 若以 unit_price 卖出 count 件，可实现的毛利（负数表示亏损）
func get_expected_profit(item_id: String, count: int, unit_price: int) -> float:
	var sell_count: int = mini(maxi(0, count), get_count(item_id))
	return snappedf(float(sell_count) * (float(unit_price) - get_avg_cost(item_id)), 0.01)


## 背包内所有持有中的商品 ID 列表（按 ID 字母序，便于 UI 稳定排列）
func get_item_ids() -> Array[String]:
	var ids: Array[String] = []
	for item_id: Variant in items.keys():
		if get_count(str(item_id)) > 0:
			ids.append(str(item_id))
	ids.sort()
	return ids


## 获取背包的只读副本（供 UI 遍历展示，避免外部误改内部字典）
func get_snapshot() -> Dictionary:
	return items.duplicate(true)


## 清空背包（用于主菜单开启全新冒险，与其他 *Manager 的 reset_* 约定保持一致）
func reset_inventory() -> void:
	items.clear()
	inventory_changed.emit("")


# ==============================================================================
# 存档接口（由 SaveManager 调用）
# ==============================================================================

## 导出背包快照供 SaveManager 序列化
func export_save_data() -> Dictionary:
	return items.duplicate(true)


## 从存档字典恢复背包
## 向后兼容：字段缺失 / 类型错误时按空背包处理，不报错；
## 同时兼容早期可能出现的 { item_id: count } 扁平写法（均价按 0 处理）
func restore_save_data(data: Dictionary) -> void:
	items.clear()
	if data.is_empty():
		return

	for raw_id: Variant in data.keys():
		var item_id: String = str(raw_id).strip_edges()
		if item_id.is_empty():
			continue

		var raw_entry: Variant = data[raw_id]
		var count: int = 0
		var avg_cost: float = 0.0

		if typeof(raw_entry) == TYPE_DICTIONARY:
			var entry: Dictionary = raw_entry
			count = int(entry.get("count", 0))
			avg_cost = float(entry.get("avg_cost", 0.0))
		elif typeof(raw_entry) == TYPE_INT or typeof(raw_entry) == TYPE_FLOAT:
			count = int(raw_entry)

		if count <= 0:
			continue

		items[item_id] = {
			"count": count,
			"avg_cost": maxf(0.0, snappedf(avg_cost, 0.01)),
		}

	inventory_changed.emit("")
