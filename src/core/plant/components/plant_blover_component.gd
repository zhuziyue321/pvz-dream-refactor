class_name PlantBloverComponent
extends PlantBehaviorComponent
## 三叶草：照原版 `Plant::UpdateBlover()` + `DoSpecial()` 的 `SEED_BLOVER` 分支。
##
## 种下先播 `anim_blow`（一次性、18 fps），0.5 秒后：
##   · `mBoard->mFogBlownCountDown = 4000` —— 雾被推到棋盘右侧，前 20 秒全透、
##     后 20 秒慢慢滑回来（见 `BattleMap.blow_fog()`）；
##   · 全场 `IsFlying()` 的僵尸 `mBlowingAway = true`（气球僵尸往右上飞走）。
## 吹完自己消失（原版这个对象留在场上不再复位，这里按玩家预期收掉）。
##
## 原版还有 `SOUND_BLOVER` 与 `mFogOffset` 的逐帧缓动；音效接、缓动在 `BattleMap` 里。

## R2GA 转出的 `.tres` 是 reanim 的 12 fps；原版三叶草 `anim_blow` 按 18 fps 播
const BLOW_FPS := 18.0
const REANIM_FPS := 12.0
## 原版 `FOLEY_BLOVER`
const BLOVER_SOUND := "res://pak/sounds/blover.ogg"
## 吹完到消失的缓冲（让吹风动画播完）
const DISMISS_DELAY := 0.6

var _fuse := 0.5
var _fog_blow_seconds := 40.0
var _left := 0.0
var _blown := false


func setup(host: Plant, def: PlantDef) -> void:
	super.setup(host, def)
	_fuse = float(param(&"fuse", 0.5))
	_fog_blow_seconds = float(param(&"fog_blow_seconds", 40.0))
	_left = _fuse


func _ready() -> void:
	_play_blow.call_deferred()


func _process(delta: float) -> void:
	if _blown or not is_active():
		return
	_left -= delta
	if _left <= 0.0:
		_blow()


func _play_blow() -> void:
	if not is_active():
		return
	var anim_name := definition.get_animation_name(&"blow") if definition != null else &""
	if anim_name != &"":
		plant.play_animation(anim_name, false, BLOW_FPS / REANIM_FPS)


## 原版 `BlowAwayFliers()`：吹飞全部飞行僵尸 + 把雾推走；吹完**留在场上**换 `anim_loop`
func _blow() -> void:
	_blown = true
	SoundManager.play_foley(AssetRegistry.get_audio(BLOVER_SOUND))
	for zombie in get_zombies():
		if zombie.is_flying():
			zombie.blow_away()
	var map := plant.find_battle_map()
	if map != null:
		map.blow_fog(_fog_blow_seconds)
	## 原版 `UpdateBlover()`：`mLoopCount > 0` 后把当前动作换成 `anim_loop` 循环，植株不移除
	var loop_name := definition.get_animation_name(&"loop") if definition != null else &""
	if loop_name != &"":
		plant.play_animation(loop_name, true, 12.0 / REANIM_FPS, Plant.TRANSITION_BLEND_SECONDS)
	else:
		plant.play_idle(Plant.TRANSITION_BLEND_SECONDS)
