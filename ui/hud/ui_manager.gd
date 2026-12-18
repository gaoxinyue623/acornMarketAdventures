## 全局小游戏与功能弹窗调度器
## 挂载于 CanvasLayer("UI") 下的全屏 Control("MinigameLayer") 节点上。
## 负责按 game_id 动态加载并实例化对应场景，防止重复弹窗，并在结算后发放橡果奖励。
class_name UIManager
extends Control

## game_id 到对应 .tscn 场景路径的映射字典（可在检查器中直接增删扩展）
@export var minigame_scene_paths: Dictionary = {
	"market_trade": "res://minigames/finance_market_trade/finance_market_trade_game.tscn",
	"finance_market_trade": "res://minigames/finance_market_trade/finance_market_trade_game.tscn",
	"pipe_connect": "res://minigames/logic_pipe_connect/pipe_connect.tscn",
	"logic_pipe_connect": "res://minigames/logic_pipe_connect/pipe_connect.tscn",
	"vault": "res://ui/vault_panel/vault_panel.tscn",
	"journal": "res://ui/journal_panel/journal_panel.tscn",
	"dialogue": "res://ui/dialogue_panel/dialogue_panel.tscn",
	"daily_news": "res://ui/news_panel/news_panel.tscn",
	"shop": "res://ui/shop_panel/shop_panel.tscn",
}

## 通关基础奖励折算比例（最终奖励 = score * reward_ratio * difficulty）
@export_range(0.0, 2.0, 0.05) var score_to_acorn_ratio: float = 0.25

## 当前正在运行的弹窗实例引用（用于防重入拦截）
var _active_minigame: Node = null

## 等待播报的《每日晨报》天数（0 表示无待播报内容）
## 跨日结算发生时若仍有弹窗开启（例如金库面板），先记下来，等弹窗关闭后再补弹
var _pending_daily_news_day: int = 0


func _ready() -> void:
	# 确保铺满全屏，且空闲时不拦截鼠标点击事件
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	EventBus.minigame_requested.connect(_on_minigame_requested)
	EventBus.minigame_finished.connect(_on_minigame_finished)
	EventBus.day_advanced.connect(_on_day_advanced)


# ==============================================================================
# 小游戏动态加载与防重复挂载
# ==============================================================================

func _on_minigame_requested(game_id: String, difficulty: int, context: Dictionary) -> void:
	# 1. 防止重复弹窗
	if _active_minigame != null and is_instance_valid(_active_minigame):
		push_warning("[UIManager] 当前已有运行中的弹窗 (%s)，忽略重复请求: %s" % [_active_minigame.name, game_id])
		return

	# 2. 查找映射的场景路径
	var clean_id: String = game_id.strip_edges()
	var scene_path: String = str(minigame_scene_paths.get(clean_id, ""))
	if scene_path.is_empty() or not ResourceLoader.exists(scene_path):
		push_warning("[UIManager] 未找到 game_id '%s' 对应的有效场景路径: '%s'" % [clean_id, scene_path])
		_abort_failed_request(clean_id, difficulty, context)
		return

	# 3. 动态 load() 并 instantiate()
	var loaded_res: Resource = load(scene_path)
	var packed_scene: PackedScene = loaded_res as PackedScene
	if packed_scene == null:
		push_warning("[UIManager] 资源 '%s' 不是合法的 PackedScene。" % scene_path)
		_abort_failed_request(clean_id, difficulty, context)
		return

	var instance: Node = packed_scene.instantiate()
	_active_minigame = instance
	instance.tree_exited.connect(_on_active_instance_exited.bind(instance), CONNECT_ONE_SHOT)
	add_child(instance)

	# 4. 同步 game_id 并调用标准接口 start_game(difficulty, context)
	if instance is MinigameBase:
		(instance as MinigameBase).game_id = clean_id
		(instance as MinigameBase).start_game(difficulty, context)
	elif instance.has_method("start_game"):
		instance.call("start_game", difficulty, context)
	else:
		push_warning("[UIManager] 场景 '%s' 未实现 start_game(difficulty, context) 接口！" % scene_path)

	print("[UIManager] 已唤起模块 -> game_id: %s | difficulty: %d | path: %s" % [clean_id, difficulty, scene_path])


# ==============================================================================
# 小游戏结算回调与奖励发放
# ==============================================================================

func _on_minigame_finished(result: Dictionary) -> void:
	_active_minigame = null

	var game_id: String = str(result.get("game_id", "unknown"))
	var is_win: bool = bool(result.get("is_win", false))
	var score: int = int(result.get("score", 0))
	var difficulty: int = maxi(1, int(result.get("difficulty", 1)))
	var tags_earned: Dictionary = result.get("tags_earned", {})
	var reward_acorns: int = 0

	# 通关且非纯功能面板（金库/手账/对话/晨报）时，根据表现得分与难度发放橡果奖励
	var is_functional_panel: bool = game_id in ["vault", "journal", "dialogue", "daily_news", "shop"]
	if is_win and score > 0 and not is_functional_panel:
		reward_acorns = maxi(10, roundi(float(score) * score_to_acorn_ratio * float(difficulty)))
		EconomyManager.add_acorns(reward_acorns, "完成挑战 [%s] 奖励" % game_id)

	print(
		"[UIManager] 模块结算完毕 -> game_id: %s | 通关: %s | 得分: %d | 奖励橡果: +%d | 获得标签: %s"
		% [game_id, str(is_win), score, reward_acorns, JSON.stringify(tags_earned)]
	)

	# 若有跨日晨报等待播报，等当前弹窗彻底结算完再补弹，避免与金库发芽弹窗抢焦点
	_try_pop_pending_daily_news.call_deferred()


func _on_active_instance_exited(exited_node: Node) -> void:
	if _active_minigame == exited_node:
		_active_minigame = null
		_try_pop_pending_daily_news.call_deferred()


# ==============================================================================
# 《每日晨报》跨日自动播报
# ==============================================================================

## 新的一天开始（老橡树金库已完成利息结算）后，排队播报当天晨报。
## 若此时金库/对话等弹窗仍打开着，则记录待播天数，等其关闭后再补弹。
func _on_day_advanced(new_day: int) -> void:
	if _is_save_restoring():
		return

	_pending_daily_news_day = maxi(1, new_day)
	_try_pop_pending_daily_news.call_deferred()


## 在没有其他弹窗占用 MinigameLayer 时，弹出待播报的《每日晨报》
func _try_pop_pending_daily_news() -> void:
	if _pending_daily_news_day <= 0:
		return
	if _active_minigame != null and is_instance_valid(_active_minigame):
		return

	var news_day: int = _pending_daily_news_day
	_pending_daily_news_day = 0
	_on_minigame_requested("daily_news", MinigameBase.Difficulty.EXPLORE, {
		"day": news_day,
		"auto_popup": true,
		"source": "day_advanced",
	})


## 读档恢复期间会重放 day_advanced 信号，此时不应打断玩家弹晨报
func _is_save_restoring() -> bool:
	var save_mgr: Node = get_node_or_null("/root/SaveManager")
	if save_mgr != null and "_is_loading" in save_mgr:
		return bool(save_mgr.get("_is_loading"))
	return false


## 加载异常时兜底发射结束信号，避免玩家角色因等待结束信号而一直锁定移动
func _abort_failed_request(game_id: String, difficulty: int, context: Dictionary) -> void:
	EventBus.minigame_finished.emit({
		"game_id": game_id,
		"difficulty": difficulty,
		"is_win": false,
		"score": 0,
		"tags_earned": {},
		"context": context,
	})
