## 全局音频管理器（Autoload: AudioManager）
## 动态维护循环 BGM 播放器（支持平滑淡入淡出切换）与多声道并发 SFX 音效池，
## 并在音频素材尚未导入时优雅降级（仅打印单次警告，绝不报错中断流程）。
## 注意：作为 Autoload 单例挂载时，不声明同名 class_name，避免 Godot 4 单例命名冲突。
extends Node

## 默认事件总线音效资源路径约定
const SFX_COIN_CLINK: String = "res://assets/audio/sfx/coin_clink.wav"
const SFX_DAY_CHIME: String = "res://assets/audio/sfx/day_chime.wav"
const SFX_INSIGHT_SPARKLE: String = "res://assets/audio/sfx/insight_sparkle.wav"
const SFX_PUZZLE_WIN: String = "res://assets/audio/sfx/puzzle_win.wav"

## 淡入淡出静音阈值（分贝）
const SILENT_VOLUME_DB: float = -60.0

## SFX 并发音效池大小（允许同时播放多个短音效而不互相打断）
@export_range(2, 32, 1) var sfx_pool_size: int = 8

## BGM 正常播放基准音量（分贝）
@export_range(-40.0, 6.0, 0.5) var bgm_target_volume_db: float = -4.0

## SFX 正常播放基准音量（分贝）
@export_range(-40.0, 6.0, 0.5) var sfx_base_volume_db: float = 0.0

## 对同一个缺失音频路径是否只打印一次警告（防止高频触发刷屏）
@export var deduplicate_missing_warnings: bool = true

## 循环背景音乐播放器
var _bgm_player: AudioStreamPlayer = null

## 当前用于控制 BGM 淡入淡出的 Tween 引用
var _bgm_tween: Tween = null

## 当前正在播放（或即将切入）的 BGM 资源路径
var _current_bgm_path: String = ""

## 短音效并发播放器池
var _sfx_pool: Array[AudioStreamPlayer] = []

## 轮询分配游标（当所有音效通道均在播放时复用最早启动的通道）
var _sfx_round_robin_index: int = 0

## 当前全局静音状态
var _is_muted: bool = false

## 已加载的音频流缓存：{ "res://...": AudioStream }
var _stream_cache: Dictionary = {}

## 已提示过缺失警告的路径记录：{ "res://...": true }
var _warned_missing_paths: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_init_audio_players()
	_connect_event_bus_hooks()


func _exit_tree() -> void:
	if _bgm_tween != null and _bgm_tween.is_valid():
		_bgm_tween.kill()
	if is_instance_valid(_bgm_player):
		_bgm_player.stop()
		_bgm_player.stream = null
	for player: AudioStreamPlayer in _sfx_pool:
		if is_instance_valid(player):
			player.stop()
			player.stream = null
	_stream_cache.clear()


# ==============================================================================
# 公开控制接口：BGM / SFX / 全局静音
# ==============================================================================

## 播放或平滑切换循环背景音乐（支持淡出旧曲目并淡入新曲目）
func play_bgm(stream_path: String, fade_time: float = 0.8) -> void:
	var clean_path: String = stream_path.strip_edges()
	if clean_path.is_empty():
		stop_bgm(fade_time)
		return

	# 若目标曲目已在正常播放，避免重头打断
	if clean_path == _current_bgm_path and is_instance_valid(_bgm_player) and _bgm_player.playing:
		return

	var next_stream: AudioStream = _load_audio_stream_safe(clean_path)
	if next_stream == null:
		return

	_enable_stream_loop_if_supported(next_stream)
	_current_bgm_path = clean_path

	if _bgm_tween != null and _bgm_tween.is_valid():
		_bgm_tween.kill()

	var safe_fade: float = maxf(0.0, fade_time)
	if safe_fade <= 0.01 or not _bgm_player.playing:
		_bgm_player.stream = next_stream
		_bgm_player.volume_db = SILENT_VOLUME_DB if safe_fade > 0.01 else bgm_target_volume_db
		_bgm_player.play()
		if safe_fade > 0.01:
			_bgm_tween = create_tween()
			_bgm_tween.tween_property(_bgm_player, "volume_db", bgm_target_volume_db, safe_fade)
		return

	# 当前已有旧 BGM 在播放：前半程淡出旧曲，切换音频流，后半程淡入新曲
	var half_fade: float = safe_fade * 0.5
	_bgm_tween = create_tween()
	_bgm_tween.tween_property(_bgm_player, "volume_db", SILENT_VOLUME_DB, half_fade)
	_bgm_tween.tween_callback(func() -> void:
		_bgm_player.stop()
		_bgm_player.stream = next_stream
		_bgm_player.play()
	)
	_bgm_tween.tween_property(_bgm_player, "volume_db", bgm_target_volume_db, half_fade)


## 平滑淡出并停止当前背景音乐
func stop_bgm(fade_time: float = 0.6) -> void:
	_current_bgm_path = ""
	if not is_instance_valid(_bgm_player) or not _bgm_player.playing:
		return

	if _bgm_tween != null and _bgm_tween.is_valid():
		_bgm_tween.kill()

	var safe_fade: float = maxf(0.0, fade_time)
	if safe_fade <= 0.01:
		_bgm_player.stop()
		return

	_bgm_tween = create_tween()
	_bgm_tween.tween_property(_bgm_player, "volume_db", SILENT_VOLUME_DB, safe_fade)
	_bgm_tween.tween_callback(_bgm_player.stop)


## 从 SFX 并发池中取出空闲播放器播放短音效（允许多个音效同时叠加）
func play_sfx(
	stream_path: String,
	pitch_variation: float = 0.03,
	volume_offset_db: float = 0.0
) -> void:
	var clean_path: String = stream_path.strip_edges()
	if clean_path.is_empty():
		return

	var sfx_stream: AudioStream = _load_audio_stream_safe(clean_path)
	if sfx_stream == null:
		return

	var player: AudioStreamPlayer = _acquire_sfx_player()
	if player == null:
		return

	player.stream = sfx_stream
	player.volume_db = sfx_base_volume_db + volume_offset_db
	if pitch_variation > 0.0:
		player.pitch_scale = randf_range(1.0 - pitch_variation, 1.0 + pitch_variation)
	else:
		player.pitch_scale = 1.0
	player.play()


## 设置全局静音状态（直接控制 Master 总线，立即静音所有 BGM 与 SFX）
func set_muted(muted: bool) -> void:
	_is_muted = muted
	var master_idx: int = AudioServer.get_bus_index("Master")
	if master_idx >= 0:
		AudioServer.set_bus_mute(master_idx, _is_muted)


## 查询当前是否处于全局静音状态
func is_muted() -> bool:
	return _is_muted


# ==============================================================================
# 内部节点初始化与容错资源加载
# ==============================================================================

func _init_audio_players() -> void:
	# 1. 创建循环 BGM 播放器
	_bgm_player = AudioStreamPlayer.new()
	_bgm_player.name = "BGMPlayer"
	_bgm_player.bus = "Master"
	_bgm_player.volume_db = bgm_target_volume_db
	# 兜底循环：即便外部导入的 wav/ogg 未勾选 loop，播放完毕后也能无缝续播
	_bgm_player.finished.connect(_on_bgm_finished)
	add_child(_bgm_player)

	# 2. 创建多通道并发 SFX 播放器池
	_sfx_pool.clear()
	var count: int = maxi(2, sfx_pool_size)
	for i: int in range(count):
		var sfx_player := AudioStreamPlayer.new()
		sfx_player.name = "SFXPlayer_%d" % i
		sfx_player.bus = "Master"
		sfx_player.volume_db = sfx_base_volume_db
		add_child(sfx_player)
		_sfx_pool.append(sfx_player)


func _acquire_sfx_player() -> AudioStreamPlayer:
	if _sfx_pool.is_empty():
		return null

	for player: AudioStreamPlayer in _sfx_pool:
		if is_instance_valid(player) and not player.playing:
			return player

	# 所有通道均在播放时，按轮询顺序复用最早占用的通道
	var fallback: AudioStreamPlayer = _sfx_pool[_sfx_round_robin_index % _sfx_pool.size()]
	_sfx_round_robin_index = (_sfx_round_robin_index + 1) % _sfx_pool.size()
	return fallback


## 安全加载音频流：文件不存在时仅输出警告并返回 null，绝不触发引擎级报错或崩溃
func _load_audio_stream_safe(stream_path: String) -> AudioStream:
	if _stream_cache.has(stream_path):
		return _stream_cache[stream_path] as AudioStream

	if not ResourceLoader.exists(stream_path):
		_warn_missing_once(stream_path)
		return null

	var loaded_res: Resource = ResourceLoader.load(stream_path)
	var audio_stream: AudioStream = loaded_res as AudioStream
	if audio_stream == null:
		_warn_missing_once(stream_path, "资源存在但不是有效的 AudioStream")
		return null

	_stream_cache[stream_path] = audio_stream
	return audio_stream


func _warn_missing_once(stream_path: String, reason: String = "音频文件暂不存在") -> void:
	if deduplicate_missing_warnings and _warned_missing_paths.has(stream_path):
		return
	_warned_missing_paths[stream_path] = true
	push_warning("[AudioManager] %s，已静默跳过播放: %s" % [reason, stream_path])


func _enable_stream_loop_if_supported(stream: AudioStream) -> void:
	if stream is AudioStreamWAV:
		(stream as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD
	elif stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	elif stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = true


func _on_bgm_finished() -> void:
	# 当外部音频未内置循环标记而自然播完时，若当前仍处于激活曲目则自动续播
	if not _current_bgm_path.is_empty() and is_instance_valid(_bgm_player) and _bgm_player.stream != null:
		_bgm_player.play()


# ==============================================================================
# EventBus 全局基础音效钩子
# ==============================================================================

func _connect_event_bus_hooks() -> void:
	EventBus.acorns_changed.connect(_on_currency_changed)
	EventBus.gold_acorns_changed.connect(_on_currency_changed)
	EventBus.day_advanced.connect(_on_day_advanced)
	EventBus.insight_tag_earned.connect(_on_insight_tag_earned)
	EventBus.minigame_finished.connect(_on_minigame_finished)


func _is_save_restoring() -> bool:
	var save_mgr: Node = get_node_or_null("/root/SaveManager")
	if save_mgr != null and "_is_loading" in save_mgr:
		return bool(save_mgr.get("_is_loading"))
	return false


func _on_currency_changed(_new_amount: int, delta: int) -> void:
	# delta == 0 为开局重置或存档恢复同步，不触发金币音效
	if delta == 0 or _is_save_restoring():
		return
	play_sfx(SFX_COIN_CLINK)


func _on_day_advanced(_new_day: int) -> void:
	if _is_save_restoring():
		return
	play_sfx(SFX_DAY_CHIME, 0.0)


func _on_insight_tag_earned(_tag: String, points: int) -> void:
	if points <= 0 or _is_save_restoring():
		return
	play_sfx(SFX_INSIGHT_SPARKLE)


func _on_minigame_finished(result: Dictionary) -> void:
	if _is_save_restoring():
		return
	var is_win: bool = bool(result.get("is_win", false))
	var game_id: String = str(result.get("game_id", ""))
	if is_win and game_id != "vault" and game_id != "journal" and game_id != "dialogue":
		play_sfx(SFX_PUZZLE_WIN, 0.0)
