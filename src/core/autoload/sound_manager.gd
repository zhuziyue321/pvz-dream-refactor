extends Node
## 音效播放（autoload: SoundManager）
##
## 精简移植自 Dream 的 `src/core/autoload/sound_manager.gd`：
## 首批只保留标题画面需要的「多路音效池」；音乐 / 音量分类随音频模块移植再补。

const POOL_SIZE := 8

var _players: Array[AudioStreamPlayer] = []
var _next := 0


func _ready() -> void:
	for _i in POOL_SIZE:
		var player := AudioStreamPlayer.new()
		player.bus = &"Master"
		add_child(player)
		_players.append(player)


## 用轮转的播放器播一段音效（同一帧连播多个时不会互相截断）
func play_sfx_with_pool(stream: AudioStream, volume_db: float = 0.0) -> void:
	if stream == null or _players.is_empty():
		return
	var player := _players[_next]
	_next = (_next + 1) % _players.size()
	player.stream = stream
	player.volume_db = volume_db
	player.play()
