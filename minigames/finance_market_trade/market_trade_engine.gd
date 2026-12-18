## 《集市套利与真假鉴定》纯逻辑与随机题目生成引擎
## 继承自 RefCounted，不依赖任何 Node 或 UI 控件，可独立进行单元测试或挂载任意前端表现层。
class_name MarketTradeEngine
extends RefCounted

## 预设商贩角色库（提供 portrait_key 供 UI 层映射吉卜力水彩立绘）
const MERCHANT_POOL: Array[Dictionary] = [
	{"id": "merchant_badger", "name": "獾大叔·橡木车摊", "speaker": "獾大叔"},
	{"id": "merchant_fox", "name": "红狐掌柜·风铃篷摊", "speaker": "红狐掌柜"},
	{"id": "merchant_owl", "name": "猫头鹰婆婆·苔藓石摊", "speaker": "猫头鹰婆婆"},
	{"id": "merchant_otter", "name": "水獭兄弟·溪流木筏摊", "speaker": "水獭哥哥"},
]

## 预设森林商品库（提供 icon_key 供 UI 层映射水彩道具贴图）
const COMMODITY_POOL: Array[Dictionary] = [
	{"id": "amber_honey", "name": "琥珀松露蜜", "unit": "罐"},
	{"id": "pine_tea", "name": "云雾松针茶", "unit": "盒"},
	{"id": "truffle_jam", "name": "晨露野莓酱", "unit": "瓶"},
	{"id": "acorn_flour", "name": "烘焙甜橡果粉", "unit": "袋"},
	{"id": "glow_resin", "name": "萤火虫琥珀脂", "unit": "块"},
]

## 逻辑证词语句类型枚举（用于难度 3 真值表唯一解校验）
enum StatementKind {
	TARGET_IS_FAKE,   ## 指认某摊主卖假货
	TARGET_IS_REAL,   ## 担保某摊主卖真货
	EITHER_IS_FAKE,   ## 假货在某两个摊位之中
}

var _rng := RandomNumberGenerator.new()


func _init(custom_seed: int = 0) -> void:
	if custom_seed != 0:
		_rng.seed = custom_seed
	else:
		_rng.randomize()


# ==============================================================================
# 对外核心接口：生成挑战与校验提交
# ==============================================================================

## 根据难度等级（1~3）随机生成一道保证唯一最优解的挑战数据字典
func generate_challenge(difficulty: int) -> Dictionary:
	var clamped_diff: int = clampi(difficulty, 1, 3)
	match clamped_diff:
		1:
			return _generate_difficulty_1()
		2:
			return _generate_difficulty_2()
		_:
			return _generate_difficulty_3()


## 校验玩家提交的选择与计算结果
## selected_stall_index: 难度 1/2 为玩家选中的最优交易摊位，难度 3 为玩家揪出的【卖假货奸商】下标
## submitted_value: 难度 1 为最低凑整总花费，难度 2 为最高净利润，难度 3 为真货最优净利润
func evaluate_submission(
	challenge: Dictionary,
	selected_stall_index: int,
	submitted_value: int
) -> Dictionary:
	var expected_index: int = int(challenge.get("expected_stall_index", -1))
	var expected_value: int = int(challenge.get("expected_value", 0))
	var difficulty: int = int(challenge.get("difficulty", 1))

	var index_correct: bool = (selected_stall_index == expected_index)
	var value_correct: bool = (submitted_value == expected_value)
	var is_all_correct: bool = index_correct and value_correct

	var feedback: String = ""
	if is_all_correct:
		feedback = "账本核对无误！%s" % str(challenge.get("solution_explanation", ""))
	elif selected_stall_index < 0:
		feedback = "请先在上方点选目标摊位卡片，再提交账本计算结果。"
	else:
		feedback = _build_diagnostic_hint(difficulty, index_correct, value_correct, challenge)

	return {
		"is_correct": is_all_correct,
		"index_correct": index_correct,
		"value_correct": value_correct,
		"feedback": feedback,
	}


# ==============================================================================
# 难度 1：基础性价比与凑整（单品多规格 + 满减凑整博弈）
# ==============================================================================

func _generate_difficulty_1() -> Dictionary:
	var commodity: Dictionary = COMMODITY_POOL[_rng.randi_range(0, COMMODITY_POOL.size() - 1)]
	var merchants: Array[Dictionary] = _pick_three_merchants()
	var unit_name: String = str(commodity["unit"])
	var item_name: String = str(commodity["name"])

	var req_qty_choices: Array[int] = [4, 6, 8]
	var threshold_choices: Array[int] = [60, 80, 100]

	for _attempt: int in range(80):
		var required_qty: int = req_qty_choices[_rng.randi_range(0, req_qty_choices.size() - 1)]
		var coupon_threshold: int = threshold_choices[_rng.randi_range(0, threshold_choices.size() - 1)]
		var coupon_discount: int = _rng.randi_range(3, 5) * 4 # 12, 16, 20

		var pack_sizes: Array[int] = [1, 2, 3]
		var base_unit: int = maxi(8, floori(float(coupon_threshold) / float(required_qty)) - _rng.randi_range(0, 2))

		var stalls: Array[Dictionary] = []
		var costs: Array[int] = []
		var has_round_up_trick: bool = false

		for i: int in range(3):
			var p_size: int = pack_sizes[i]
			var p_price: int = maxi(p_size * 5, p_size * base_unit + _rng.randi_range(-3, 5))

			var min_packs: int = ceili(float(required_qty) / float(p_size))
			var best_cost: int = 999999
			var best_packs: int = min_packs

			# 检查刚好买够 vs 多买 1~2 包凑满减哪个总花费更低
			for extra: int in range(0, 3):
				var packs: int = min_packs + extra
				var raw_total: int = packs * p_price
				var actual_total: int = raw_total - coupon_discount if raw_total >= coupon_threshold else raw_total
				if actual_total < best_cost:
					if extra > 0 and best_cost < 999999:
						has_round_up_trick = true
					best_cost = actual_total
					best_packs = packs

			costs.append(best_cost)
			stalls.append({
				"index": i,
				"merchant_id": merchants[i]["id"],
				"stall_title": merchants[i]["name"],
				"speaker_name": merchants[i]["speaker"],
				"commodity_id": commodity["id"],
				"commodity_name": item_name,
				"pack_size": p_size,
				"pack_price": p_price,
				"optimal_packs": best_packs,
				"optimal_cost": best_cost,
				"card_lines": [
					"商品：%s" % item_name,
					"规格：每组 %d %s" % [p_size, unit_name],
					"报价：%d 橡果 / 组" % p_price,
				],
			})

		# 确保三个摊位最终最低花费严格互不相同，且包含凑整思考价值
		if costs[0] != costs[1] and costs[1] != costs[2] and costs[0] != costs[2] and has_round_up_trick:
			var best_idx: int = _argmin(costs)
			var winner: Dictionary = stalls[best_idx]
			var explain: String = (
				"在【%s】购买 %d 组（共 %d %s），凑整折后仅需 %d 橡果，为全场最优方案。"
				% [
					winner["stall_title"],
					int(winner["optimal_packs"]),
					int(winner["optimal_packs"]) * int(winner["pack_size"]),
					unit_name,
					costs[best_idx],
				]
			)

			return {
				"difficulty": 1,
				"title": "集市采买：性价比与满减凑整",
				"subtitle": "采购至少 %d %s【%s】（仅限同一摊位下单）" % [required_qty, unit_name, item_name],
				"rule_banner": "集市通用凑整券：单笔原价满 %d 橡果，立减 %d 橡果！（提示：有时多买 1 组凑够满减门槛反而更省钱）" % [coupon_threshold, coupon_discount],
				"clues": [],
				"selection_action_label": "选为采购摊位",
				"value_input_label": "凑整后最低实付橡果：",
				"stalls": stalls,
				"expected_stall_index": best_idx,
				"expected_value": costs[best_idx],
				"solution_explanation": explain,
			}

	# 极端随机未命中时的确定性兜底题（数学已验证唯一解：摊位 0 买 7 罐 91-20=71 < 74 < 75）
	return _build_fallback_diff_1(merchants, commodity)


func _build_fallback_diff_1(merchants: Array[Dictionary], commodity: Dictionary) -> Dictionary:
	var item_name: String = str(commodity["name"])
	var unit_name: String = str(commodity["unit"])
	var specs: Array[Vector2i] = [Vector2i(1, 13), Vector2i(2, 25), Vector2i(3, 47)]
	var best_costs: Array[int] = [71, 75, 74]
	var best_packs_arr: Array[int] = [7, 3, 2]
	var stalls: Array[Dictionary] = []

	for i: int in range(3):
		stalls.append({
			"index": i,
			"merchant_id": merchants[i]["id"],
			"stall_title": merchants[i]["name"],
			"speaker_name": merchants[i]["speaker"],
			"commodity_id": commodity["id"],
			"commodity_name": item_name,
			"pack_size": specs[i].x,
			"pack_price": specs[i].y,
			"optimal_packs": best_packs_arr[i],
			"optimal_cost": best_costs[i],
			"card_lines": [
				"商品：%s" % item_name,
				"规格：每组 %d %s" % [specs[i].x, unit_name],
				"报价：%d 橡果 / 组" % specs[i].y,
			],
		})

	return {
		"difficulty": 1,
		"title": "集市采买：性价比与满减凑整",
		"subtitle": "采购至少 6 %s【%s】（仅限同一摊位下单）" % [unit_name, item_name],
		"rule_banner": "集市通用凑整券：单笔原价满 80 橡果，立减 20 橡果！（提示：多买 1 组凑够满减门槛也许更省钱）",
		"clues": [],
		"selection_action_label": "选为采购摊位",
		"value_input_label": "凑整后最低实付橡果：",
		"stalls": stalls,
		"expected_stall_index": 0,
		"expected_value": 71,
		"solution_explanation": "在【%s】买 7 %s原价 91 橡果，触发满 80 减 20 后仅需 71 橡果，比买 6 %s更划算！" % [merchants[0]["name"], unit_name, unit_name],
	}


# ==============================================================================
# 难度 2：跨摊位低买高卖利润计算（本金利用率 + 背篓容量 + 固定运费机会成本）
# ==============================================================================

func _generate_difficulty_2() -> Dictionary:
	var merchants: Array[Dictionary] = _pick_three_merchants()
	var items: Array[Dictionary] = _pick_three_commodities()

	for _attempt: int in range(100):
		var capital: int = _rng.randi_range(14, 24) * 5 # 70 ~ 120 橡果
		var bag_capacity: int = _rng.randi_range(5, 8)

		var stalls: Array[Dictionary] = []
		var profits: Array[int] = []
		var unit_margins: Array[int] = []
		var all_valid: bool = true

		for i: int in range(3):
			var buy_price: int = _rng.randi_range(10, 34)
			var margin: int = _rng.randi_range(6, 19)
			var sell_price: int = buy_price + margin
			var handling_fee: int = _rng.randi_range(1, 5) * 2 # 2 ~ 10 橡果

			var max_qty: int = mini(floori(float(capital) / float(buy_price)), bag_capacity)
			if max_qty < 2:
				all_valid = false
				break

			var net_profit: int = max_qty * margin - handling_fee
			if net_profit <= 4:
				all_valid = false
				break

			profits.append(net_profit)
			unit_margins.append(margin)
			stalls.append({
				"index": i,
				"merchant_id": merchants[i]["id"],
				"stall_title": merchants[i]["name"],
				"speaker_name": merchants[i]["speaker"],
				"commodity_id": items[i]["id"],
				"commodity_name": items[i]["name"],
				"buy_price": buy_price,
				"sell_price": sell_price,
				"handling_fee": handling_fee,
				"trade_qty": max_qty,
				"net_profit": net_profit,
				"card_lines": [
					"货物：%s" % str(items[i]["name"]),
					"进货价：%d 橡果/%s" % [buy_price, str(items[i]["unit"])],
					"商会收购价：%d 橡果/%s" % [sell_price, str(items[i]["unit"])],
					"单趟过秤运费：%d 橡果" % handling_fee,
				],
			})

		if not all_valid:
			continue
		if profits[0] == profits[1] or profits[1] == profits[2] or profits[0] == profits[2]:
			continue

		var best_idx: int = _argmax(profits)
		var highest_margin_idx: int = _argmax(unit_margins)
		# 刻意筛选“单件毛利最高 != 总净利最高”的题目，凸显本金周转率与机会成本思维
		if best_idx == highest_margin_idx:
			continue

		var best_stall: Dictionary = stalls[best_idx]
		var explain: String = (
			"选择【%s】倒卖 %d 件%s：毛利 %d × (%d - %d) - 运费 %d = 净赚 %d 橡果（资金与背篓综合利用率最高）。"
			% [
				best_stall["stall_title"],
				int(best_stall["trade_qty"]),
				str(best_stall["commodity_name"]),
				int(best_stall["trade_qty"]),
				int(best_stall["sell_price"]),
				int(best_stall["buy_price"]),
				int(best_stall["handling_fee"]),
				profits[best_idx],
			]
		)

		return {
			"difficulty": 2,
			"title": "跨摊套利：本金效率与机会成本",
			"subtitle": "随身本金：%d 橡果  |  背篓容量上限：%d 件" % [capital, bag_capacity],
			"rule_banner": "套利规则：只能选择一条商路进货（件数受本金与背篓上限共同约束），异地售出后须扣除一次【单趟过秤运费】。",
			"clues": [],
			"selection_action_label": "选为套利商路",
			"value_input_label": "最高净套利利润（橡果）：",
			"stalls": stalls,
			"expected_stall_index": best_idx,
			"expected_value": profits[best_idx],
			"solution_explanation": explain,
		}

	return _build_fallback_diff_2(merchants, items)


func _build_fallback_diff_2(merchants: Array[Dictionary], items: Array[Dictionary]) -> Dictionary:
	# 本金 100，容量 6：摊位0(进36卖53费6 -> 买2件净28)，摊位1(进20卖31费5 -> 买5件净50)，摊位2(进14卖22费6 -> 买6件净42)
	var buy_arr: Array[int] = [36, 20, 14]
	var sell_arr: Array[int] = [53, 31, 22]
	var fee_arr: Array[int] = [6, 5, 6]
	var qty_arr: Array[int] = [2, 5, 6]
	var net_arr: Array[int] = [28, 50, 42]
	var stalls: Array[Dictionary] = []

	for i: int in range(3):
		stalls.append({
			"index": i,
			"merchant_id": merchants[i]["id"],
			"stall_title": merchants[i]["name"],
			"speaker_name": merchants[i]["speaker"],
			"commodity_id": items[i]["id"],
			"commodity_name": items[i]["name"],
			"buy_price": buy_arr[i],
			"sell_price": sell_arr[i],
			"handling_fee": fee_arr[i],
			"trade_qty": qty_arr[i],
			"net_profit": net_arr[i],
			"card_lines": [
				"货物：%s" % str(items[i]["name"]),
				"进货价：%d 橡果/%s" % [buy_arr[i], str(items[i]["unit"])],
				"商会收购价：%d 橡果/%s" % [sell_arr[i], str(items[i]["unit"])],
				"单趟过秤运费：%d 橡果" % fee_arr[i],
			],
		})

	return {
		"difficulty": 2,
		"title": "跨摊套利：本金效率与机会成本",
		"subtitle": "随身本金：100 橡果  |  背篓容量上限：6 件",
		"rule_banner": "套利规则：只能选择一条商路进货（件数受本金与背篓上限共同约束），异地售出后须扣除一次【单趟过秤运费】。",
		"clues": [],
		"selection_action_label": "选为套利商路",
		"value_input_label": "最高净套利利润（橡果）：",
		"stalls": stalls,
		"expected_stall_index": 1,
		"expected_value": 50,
		"solution_explanation": "【%s】可购满 5 件：5 × (31 - 20) - 5 = 净赚 50 橡果，优于高单价低周转商路。" % str(merchants[1]["name"]),
	}


# ==============================================================================
# 难度 3：3 条 NPC 证词逻辑排除法揪出假货奸商 + 真货最优套利计算
# ==============================================================================

func _generate_difficulty_3() -> Dictionary:
	var merchants: Array[Dictionary] = _pick_three_merchants()
	var items: Array[Dictionary] = _pick_three_commodities()

	var fake_idx: int = _rng.randi_range(0, 2)
	var capital: int = _rng.randi_range(16, 24) * 5 # 80 ~ 120 橡果
	var bag_capacity: int = _rng.randi_range(5, 7)

	# 1. 先为两位诚实摊主生成互不相同的正收益，并为假货奸商生成更具诱惑力的“暴利假报价”
	var genuine_indices: Array[int] = []
	for idx: int in range(3):
		if idx != fake_idx:
			genuine_indices.append(idx)

	var stall_quotes: Array[Dictionary] = [{}, {}, {}]
	var g1_quote: Dictionary = _roll_quote_for_target_range(capital, bag_capacity, 24, 38)
	var g2_quote: Dictionary = _roll_quote_for_target_range(capital, bag_capacity, 42, 58)
	# 奸商假货账面利润故意高于所有真货，引诱不做风险鉴定的玩家踩坑
	var bait_min: int = int(g2_quote["net_profit"]) + 8
	var fake_quote: Dictionary = _roll_quote_for_target_range(capital, bag_capacity, bait_min, bait_min + 22)

	if _rng.randi_range(0, 1) == 0:
		stall_quotes[genuine_indices[0]] = g1_quote
		stall_quotes[genuine_indices[1]] = g2_quote
	else:
		stall_quotes[genuine_indices[0]] = g2_quote
		stall_quotes[genuine_indices[1]] = g1_quote
	stall_quotes[fake_idx] = fake_quote

	var stalls: Array[Dictionary] = []
	var best_genuine_profit: int = -1
	var best_genuine_stall_name: String = ""

	for i: int in range(3):
		var q: Dictionary = stall_quotes[i]
		var net_p: int = int(q["net_profit"])
		if i != fake_idx and net_p > best_genuine_profit:
			best_genuine_profit = net_p
			best_genuine_stall_name = str(merchants[i]["name"])

		stalls.append({
			"index": i,
			"merchant_id": merchants[i]["id"],
			"stall_title": merchants[i]["name"],
			"speaker_name": merchants[i]["speaker"],
			"commodity_id": items[i]["id"],
			"commodity_name": items[i]["name"],
			"buy_price": int(q["buy_price"]),
			"sell_price": int(q["sell_price"]),
			"handling_fee": int(q["handling_fee"]),
			"trade_qty": int(q["trade_qty"]),
			"apparent_net_profit": net_p,
			"is_counterfeit": (i == fake_idx),
			"card_lines": [
				"货物：%s" % str(items[i]["name"]),
				"进货价：%d 橡果/%s" % [int(q["buy_price"]), str(items[i]["unit"])],
				"商会收购价：%d 橡果/%s" % [int(q["sell_price"]), str(items[i]["unit"])],
				"单趟过秤运费：%d 橡果" % int(q["handling_fee"]),
			],
		})

	# 2. 通过真值表约束求解器生成保证唯一指向 fake_idx 的 3 条 NPC 证词
	var logic_bundle: Dictionary = _generate_unique_logic_clues(fake_idx, merchants)
	var explain: String = (
		"%s 排除假货陷阱后，在真货摊位【%s】可获最高真实净利 %d 橡果。"
		% [
			str(logic_bundle["deduction_summary"]),
			best_genuine_stall_name,
			best_genuine_profit,
		]
	)

	return {
		"difficulty": 3,
		"title": "真假鉴定：证词推理与反欺诈套利",
		"subtitle": "随身本金：%d 橡果  |  背篓容量上限：%d 件  |  警惕暴利假货陷阱！" % [capital, bag_capacity],
		"rule_banner": str(logic_bundle["rule_text"]),
		"clues": logic_bundle["clue_lines"],
		"selection_action_label": "指认为假货奸商",
		"value_input_label": "排除假货后的真货最优净利：",
		"stalls": stalls,
		"expected_stall_index": fake_idx,
		"expected_value": best_genuine_profit,
		"solution_explanation": explain,
	}


## 根据目标净利润区间逆向构造合法的进货价、收购价与运费组合
func _roll_quote_for_target_range(
	capital: int,
	bag_capacity: int,
	min_net: int,
	max_net: int
) -> Dictionary:
	for _i: int in range(80):
		var buy_price: int = _rng.randi_range(12, 28)
		var qty: int = mini(floori(float(capital) / float(buy_price)), bag_capacity)
		if qty < 2:
			continue
		var margin: int = _rng.randi_range(7, 20)
		var fee: int = _rng.randi_range(2, 8)
		var net_p: int = qty * margin - fee
		if net_p >= min_net and net_p <= max_net:
			return {
				"buy_price": buy_price,
				"sell_price": buy_price + margin,
				"handling_fee": fee,
				"trade_qty": qty,
				"net_profit": net_p,
			}

	# 确定性兜底公式：固定买 4 件达成区间目标
	var safe_buy: int = maxi(10, floori(float(capital) / 4.0))
	var safe_qty: int = mini(floori(float(capital) / float(safe_buy)), bag_capacity)
	var safe_fee: int = 4
	var safe_margin: int = maxi(5, ceili(float(min_net + safe_fee) / float(maxi(1, safe_qty))))
	return {
		"buy_price": safe_buy,
		"sell_price": safe_buy + safe_margin,
		"handling_fee": safe_fee,
		"trade_qty": safe_qty,
		"net_profit": safe_qty * safe_margin - safe_fee,
	}


## 使用完备真值表搜索：确保 3 条证词在逻辑规则下【有且仅有】fake_idx 一个合法解
func _generate_unique_logic_clues(fake_idx: int, merchants: Array[Dictionary]) -> Dictionary:
	# 随机切换两种经典逻辑法则：
	# mode 0 = 摊主自证法则（2 真货摊主必说真话，1 假货奸商必说假话）
	# mode 1 = 巡夜线人法则（3 条证词中，恰好只有 1 条是真话，其余 2 条为假话）
	var logic_mode: int = _rng.randi_range(0, 1)

	var candidate_pool: Array[Dictionary] = []
	for t: int in range(3):
		candidate_pool.append({"kind": StatementKind.TARGET_IS_FAKE, "t1": t, "t2": -1})
		candidate_pool.append({"kind": StatementKind.TARGET_IS_REAL, "t1": t, "t2": -1})
	candidate_pool.append({"kind": StatementKind.EITHER_IS_FAKE, "t1": 0, "t2": 1})
	candidate_pool.append({"kind": StatementKind.EITHER_IS_FAKE, "t1": 1, "t2": 2})
	candidate_pool.append({"kind": StatementKind.EITHER_IS_FAKE, "t1": 0, "t2": 2})

	for _attempt: int in range(200):
		var chosen: Array[Dictionary] = []
		var valid_pick: bool = true

		for speaker_idx: int in range(3):
			var stmt: Dictionary = candidate_pool[_rng.randi_range(0, candidate_pool.size() - 1)]
			# 摊主自证模式下，没有人会直白自爆“我卖假货”（会导致悖论）
			if logic_mode == 0 and int(stmt["kind"]) == StatementKind.TARGET_IS_FAKE and int(stmt["t1"]) == speaker_idx:
				valid_pick = false
				break
			chosen.append(stmt)

		if not valid_pick:
			continue
		# 避免两条证词完全雷同
		if chosen[0] == chosen[1] or chosen[1] == chosen[2] or chosen[0] == chosen[2]:
			continue

		var matching_culprits: Array[int] = []
		for candidate_fake: int in range(3):
			if _check_culprit_satisfies_rule(candidate_fake, chosen, logic_mode):
				matching_culprits.append(candidate_fake)

		if matching_culprits.size() == 1 and matching_culprits[0] == fake_idx:
			return _format_logic_clues(fake_idx, chosen, logic_mode, merchants)

	# 100% 唯一解确定性兜底（巡夜线人法则：3 条证词仅 1 真）
	var other_a: int = (fake_idx + 1) % 3
	var fallback_stmts: Array[Dictionary] = [
		{"kind": StatementKind.TARGET_IS_FAKE, "t1": other_a, "t2": -1},  # 假
		{"kind": StatementKind.TARGET_IS_REAL, "t1": fake_idx, "t2": -1}, # 假
		{"kind": StatementKind.TARGET_IS_REAL, "t1": other_a, "t2": -1},  # 真（唯一真话）
	]
	return _format_logic_clues(fake_idx, fallback_stmts, 1, merchants)


func _check_culprit_satisfies_rule(
	candidate_fake: int,
	stmts: Array[Dictionary],
	logic_mode: int
) -> bool:
	if logic_mode == 0:
		# 摊主自证法则：诚实摊主(i != candidate_fake)为真，奸商(i == candidate_fake)为假
		for i: int in range(3):
			var truth_val: bool = _eval_statement(stmts[i], candidate_fake)
			var expected_honest: bool = (i != candidate_fake)
			if truth_val != expected_honest:
				return false
		return true
	else:
		# 巡夜线人法则：3 条证词中恰好只有 1 条为真
		var true_count: int = 0
		for i: int in range(3):
			if _eval_statement(stmts[i], candidate_fake):
				true_count += 1
		return true_count == 1


func _eval_statement(stmt: Dictionary, actual_fake: int) -> bool:
	var kind: int = int(stmt["kind"])
	var t1: int = int(stmt["t1"])
	var t2: int = int(stmt["t2"])
	match kind:
		StatementKind.TARGET_IS_FAKE:
			return actual_fake == t1
		StatementKind.TARGET_IS_REAL:
			return actual_fake != t1
		StatementKind.EITHER_IS_FAKE:
			return actual_fake == t1 or actual_fake == t2
		_:
			return false


func _format_logic_clues(
	fake_idx: int,
	stmts: Array[Dictionary],
	logic_mode: int,
	merchants: Array[Dictionary]
) -> Dictionary:
	var clue_lines: Array[String] = []
	var witness_titles: Array[String] = ["巡夜风铃鸟", "老橡树守卫", "集市过秤员"]

	for i: int in range(3):
		var prefix: String = (
			"%s证词：" % str(merchants[i]["speaker"])
			if logic_mode == 0
			else "证词 %d（%s）：" % [i + 1, witness_titles[i]]
		)
		clue_lines.append(prefix + _render_statement_text(stmts[i], merchants))

	var rule_text: String = (
		"【鉴定铁律】3 家摊位中混入了 1 家卖假货的奸商！已知：卖真货的 2 位摊主都说真话，卖假货的奸商一定在说谎。"
		if logic_mode == 0
		else "【鉴定铁律】3 家摊位中混入了 1 家卖假货的奸商！猫头鹰巡夜官核实：以下 3 条证词中，恰好只有 1 条是真话！"
	)

	var deduction: String = "运用逻辑假设排除法检验三家摊位，唯有【%s】卖假货时所有证词真假关系无矛盾。" % str(merchants[fake_idx]["name"])
	return {
		"rule_text": rule_text,
		"clue_lines": clue_lines,
		"deduction_summary": deduction,
	}


func _render_statement_text(stmt: Dictionary, merchants: Array[Dictionary]) -> String:
	var kind: int = int(stmt["kind"])
	var t1: int = int(stmt["t1"])
	var t2: int = int(stmt["t2"])
	match kind:
		StatementKind.TARGET_IS_FAKE:
			return "“【%s】兜售的是掺假伪劣货！”" % str(merchants[t1]["speaker"])
		StatementKind.TARGET_IS_REAL:
			return "“【%s】家的货品绝对是真货。”" % str(merchants[t1]["speaker"])
		StatementKind.EITHER_IS_FAKE:
			return "“卖假货的奸商就在【%s】和【%s】两人之中。”" % [
				str(merchants[t1]["speaker"]),
				str(merchants[t2]["speaker"]),
			]
		_:
			return ""


# ==============================================================================
# 内部诊断提示与工具函数
# ==============================================================================

func _build_diagnostic_hint(
	difficulty: int,
	index_correct: bool,
	value_correct: bool,
	_challenge: Dictionary
) -> String:
	match difficulty:
		1:
			if not index_correct and not value_correct:
				return "选中的摊位与实付金额均非最优。试试看：某家摊位多买 1 组是否刚好跨过满减门槛？"
			elif not index_correct:
				return "实付最低金额算对啦！但你点选的并非能达成该最低价的摊位。"
			else:
				return "最优摊位选对了！请重新核算触发满减凑整后的最终实付橡果数。"
		2:
			if not index_correct and not value_correct:
				return "该商路并非最高净利。请综合【本金可买件数（向下取整且不超过背篓上限）× 单件差价 - 单趟运费】重新比较！"
			elif not index_correct:
				return "最高净利润算对了，但点选的摊位卡片与该利润不匹配。"
			else:
				return "最优套利商路选对了！别忘了用【可买件数 × (收购价 - 进货价)】再减去一次【单趟过秤运费】。"
		_:
			if not index_correct and not value_correct:
				return "指认的摊主并非真凶，且真货最优净利有误。建议逐一代入“假设某人是奸商”，检验 3 条证词是否与鉴定铁律矛盾！"
			elif not index_correct:
				return "真货最优净利润算对了！但你指认错了假货奸商，请再核对一次 3 条证词的真假矛盾点。"
			else:
				return "慧眼识珠，成功揪出卖假货的奸商！接下来请在其余【2 家真货摊位】中算出最高的一笔净套利利润（切勿把奸商的虚假暴利算进去）。"


func _pick_three_merchants() -> Array[Dictionary]:
	var copy: Array[Dictionary] = MERCHANT_POOL.duplicate(true)
	_shuffle_dict_array(copy)
	var picked: Array[Dictionary] = [copy[0], copy[1], copy[2]]
	return picked


func _pick_three_commodities() -> Array[Dictionary]:
	var copy: Array[Dictionary] = COMMODITY_POOL.duplicate(true)
	_shuffle_dict_array(copy)
	var picked: Array[Dictionary] = [copy[0], copy[1], copy[2]]
	return picked


func _shuffle_dict_array(arr: Array[Dictionary]) -> void:
	for i: int in range(arr.size() - 1, 0, -1):
		var j: int = _rng.randi_range(0, i)
		var tmp: Dictionary = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


func _argmin(values: Array[int]) -> int:
	var best_i: int = 0
	for i: int in range(1, values.size()):
		if values[i] < values[best_i]:
			best_i = i
	return best_i


func _argmax(values: Array[int]) -> int:
	var best_i: int = 0
	for i: int in range(1, values.size()):
		if values[i] > values[best_i]:
			best_i = i
	return best_i
