extends Node
## 音效播放 + 音量（autoload: SoundManager）
##
## 精简移植自 Dream 的 `src/core/autoload/sound_manager.gd`：
## 首批只保留标题画面需要的「多路音效池」；音乐 / 音量分类随音频模块移植再补。
##
## 音量：原版选项页（`NewOptionsDialog`）有音乐 / 音效两条滑条，这里先落两条
## **0~1 的线性增益**，音效在播放时折算成 dB。音乐音量目前只存不生效 ——
## `pak/sounds` 里的主菜单曲是 `.mo3`，Godot 播不了（见 `docs/备忘.md`）。
## 两条都写 `user://settings.cfg` 的 `[audio]` 段，与快捷键同一个文件。

const POOL_SIZE := 8
const SAVE_PATH := "user://settings.cfg"
const SECTION := "audio"

## 原版 `TodFoley::PlayFoleyPitch()` 的 `SoundSystemHasFoleyPlayedTooRecently()`：
## 同一个 FoleyType 在 10 cs（0.1 秒）内不重复播放（非循环音效不许叠）。
## 几十只僵尸同时啃植物时，靠它把 chomp 压成「密但不糊」的一层。
const FOLEY_MIN_INTERVAL := 0.1

## 音乐音量（0~1 线性）
var music_volume := 0.65
## 音效音量（0~1 线性；1 = 不衰减）
var sfx_volume := 1.0

var _players: Array[AudioStreamPlayer] = []
var _next := 0
## 限流键 → 上次播放的毫秒时间（`play_foley()` 用；见 `FOLEY_MIN_INTERVAL`）
var _foley_last_played: Dictionary = {}


func _ready() -> void:
	## 战斗暂停（`get_tree().paused`）时按钮音效、音乐照常播 —— 原版暂停菜单的音效不跟着停
	process_mode = Node.PROCESS_MODE_ALWAYS
	for _i in POOL_SIZE:
		var player := AudioStreamPlayer.new()
		player.bus = &"Master"
		add_child(player)
		_players.append(player)
	_read_audio()


## 用轮转的播放器播一段音效（同一帧连播多个时不会互相截断）
func play_sfx_with_pool(stream: AudioStream, volume_db: float = 0.0) -> void:
	if stream == null or _players.is_empty():
		return
	var player := _players[_next]
	_next = (_next + 1) % _players.size()
	player.stream = stream
	player.volume_db = volume_db + _volume_db(sfx_volume)
	player.play()
	_emit_sound_played(player, stream)


## 播一条「同族音效 0.1 秒内不叠加」的音效（原版 `TodFoley::PlayFoleyPitch()`）
##
## [param gate_key] 限流键：一个 FoleyType 的多个样本要传同一个 key
## （`chomp.ogg` / `chomp2.ogg` 都是 `FOLEY_CHOMP`，见 `ZombieChewEffect`）；空 = 按音源路径。
func play_foley(stream: AudioStream, volume_db: float = 0.0,
		gate_key: StringName = &"") -> void:
	if stream == null:
		return
	var key := gate_key if gate_key != &"" else StringName(stream.resource_path)
	var now := Time.get_ticks_msec()
	if now - int(_foley_last_played.get(key, -1000000)) < int(FOLEY_MIN_INTERVAL * 1000.0):
		return
	_foley_last_played[key] = now
	play_sfx_with_pool(stream, volume_db)


## 循环播一段音效（原版 `PlayFoley()` 里带循环标记的那些），返回播放器句柄，
## 调用方用 `stop_sfx_looped()` 停。独立播放器，不占一次性音效的 8 路池。
func play_sfx_looped(stream: AudioStream) -> AudioStreamPlayer:
	if stream == null:
		return null
	var player := AudioStreamPlayer.new()
	player.bus = &"Master"
	player.stream = stream
	player.volume_db = _volume_db(sfx_volume)
	add_child(player)
	player.play()
	_emit_sound_played(player, stream)
	return player


## 停掉 `play_sfx_looped()` 的句柄；重复停 / 已释放的句柄都安全
func stop_sfx_looped(player: AudioStreamPlayer) -> void:
	if player == null or not is_instance_valid(player):
		return
	player.stop()
	player.queue_free()


func _emit_sound_played(player: AudioStreamPlayer, stream: AudioStream) -> void:
	## 模组要换音源 / 做静音策略时才需要这条；没人听就别构造 payload
	if CoreEvents.has_listeners(CoreEvents.SOUND_PLAYED):
		CoreEvents.emit(CoreEvents.SOUND_PLAYED, {
			"path": stream.resource_path,
			"volume_db": player.volume_db,
		})


#region 音量
func get_music_volume() -> float:
	return music_volume


func set_music_volume(value: float) -> void:
	var next := clampf(value, 0.0, 1.0)
	if next == music_volume:
		return
	music_volume = next
	_save_audio()
	CoreEvents.emit(CoreEvents.SETTINGS_VOLUME_CHANGED, {
		"music": music_volume,
		"sfx": sfx_volume,
	})


func get_sfx_volume() -> float:
	return sfx_volume


func set_sfx_volume(value: float) -> void:
	var next := clampf(value, 0.0, 1.0)
	if next == sfx_volume:
		return
	sfx_volume = next
	_save_audio()
	CoreEvents.emit(CoreEvents.SETTINGS_VOLUME_CHANGED, {
		"music": music_volume,
		"sfx": sfx_volume,
	})


## 线性增益 → dB；0 走静音而不是 -inf
func _volume_db(linear: float) -> float:
	if linear <= 0.0001:
		return -80.0
	return linear_to_db(linear)


func _save_audio() -> void:
	var cfg := ConfigFile.new()
	## 先读回原有内容（同文件里还有 KeyBindings 的 [keybindings] 段）
	cfg.load(SAVE_PATH)
	cfg.set_value(SECTION, "music", music_volume)
	cfg.set_value(SECTION, "sfx", sfx_volume)
	var err := cfg.save(SAVE_PATH)
	if err != OK:
		Log.warn("SoundManager：写入 %s 失败(%d)" % [SAVE_PATH, err])


func _read_audio() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK or not cfg.has_section(SECTION):
		return
	music_volume = clampf(float(cfg.get_value(SECTION, "music", music_volume)), 0.0, 1.0)
	sfx_volume = clampf(float(cfg.get_value(SECTION, "sfx", sfx_volume)), 0.0, 1.0)
#endregion
