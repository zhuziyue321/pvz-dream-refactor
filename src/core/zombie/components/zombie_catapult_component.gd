class_name ZombieCatapultComponent
extends Node
## 投石车僵尸（原版 `ZOMBIE_CATAPULT`，`Zombie::UpdateZombieCatapult()`）。
##
## 车停在 `x <= 650` 后不再前进，往**最靠左的目标植物**扔篮球：
##   `anim_shoot`（24fps、播一次停住）→ 0.545 相位出手 → 播完扣 1 发、切 `anim_idle`（12fps）；
##   每 300 tick（3 秒）一轮，20 发打完 / 没有目标就切回 `anim_walk` 继续走。
##
## 出手点 / 弹道 / 命中都交出去：本组件只把「哪只僵尸、哪株植物」交给
## `Zombie.catapult_fire_service`（`BattleManager.catapult_fire()`），篮球实体归子弹层。
##
## 车上的 5 颗可见篮球：原版在剩余 4/3/2/1 发时依次藏 `Zombie_catapult_basketball`
## 到 `basketball4`；这里同样按剩余发数藏。

## 原版 `mPosX <= 650` 才停
const SHOOT_RANGE_X := 650.0
## 原版 `mSummonCounter = 20`：一共 20 发
const AMMO := 20
## 原版 `mPhaseCounter = 300`（tick）：出手到下一轮的总间隔
const SHOT_CYCLE_TICKS := 300.0
## 原版 `ShouldTriggerTimedEvent(0.545f)`：出手落在 shoot 动画 54.5% 处
const FIRE_PHASE := 0.545
## 原版 `anim_shoot` 的帧率
const SHOOT_FPS := 24.0
## 车上的可见篮球（从第 5 颗往前藏）
const RACK_TRACKS: Array[StringName] = [
	&"Zombie_catapult_basketball",
	&"Zombie_catapult_basketball2",
	&"Zombie_catapult_basketball3",
	&"Zombie_catapult_basketball4",
]
const SOUND_FIRE := "res://pak/sounds/basketball.ogg"

enum Phase { NORMAL, LAUNCHING, RELOADING }

var _zombie: Zombie = null
var _phase: Phase = Phase.NORMAL
var _ammo := AMMO
## 这一轮 shoot 已经播了多久 / 动画总长
var _shot_elapsed := 0.0
var _shot_length := 0.0
var _fired := false
## 装填剩余（从 mPhaseCounter 300 tick 折成秒，扣掉 shoot 动画占的时间）
var _reload_left := 0.0


func setup(host: Zombie) -> void:
	_zombie = host


func _process(delta: float) -> void:
	if _zombie == null or not _zombie.is_alive() or _zombie.is_frozen():
		return
	match _phase:
		Phase.LAUNCHING:
			_advance_launching(delta)
		Phase.RELOADING:
			_advance_reloading(delta)
		Phase.NORMAL:
			_check_start()


## 走路中：到 650 之前、有目标、还有弹 → 停下开火
func _check_start() -> void:
	if _ammo <= 0 or _zombie.position.x > SHOOT_RANGE_X:
		return
	if not _zombie.can_walk():
		return
	var target := _find_target()
	if target == null:
		return
	_begin_shot()


func _begin_shot() -> void:
	_phase = Phase.LAUNCHING
	_fired = false
	_shot_elapsed = 0.0
	_shot_length = _zombie.play_catapult_shoot()
	if _shot_length <= 0.0:
		_shot_length = 1.0
	_zombie.set_motion_hold(true)


func _advance_launching(delta: float) -> void:
	_shot_elapsed += delta
	if not _fired and _shot_elapsed >= _shot_length * FIRE_PHASE:
		_fired = true
		_fire()
	if _shot_elapsed < _shot_length:
		return
	## 动画播完：扣一发，决定继续装填还是走路（原版 `mLoopCount > 0` 分支）
	_ammo -= 1
	_hide_rack()
	if _ammo <= 0:
		_finish_to_walk()
		return
	_zombie.play_catapult_idle()
	_reload_left = maxf(SHOT_CYCLE_TICKS / 100.0 - _shot_length, 0.5)
	_phase = Phase.RELOADING


func _advance_reloading(delta: float) -> void:
	_reload_left -= delta
	if _reload_left > 0.0:
		return
	if _ammo > 0 and _find_target() != null:
		_begin_shot()
	else:
		_finish_to_walk()


func _finish_to_walk() -> void:
	_phase = Phase.NORMAL
	_zombie.set_motion_hold(false)
	_zombie.play_walk(0.2)


func _fire() -> void:
	var target := _find_target()
	if target == null:
		return
	if not _zombie.catapult_fire_service.is_valid():
		return
	_zombie.catapult_fire_service.call(_zombie, target)
	_play_fire_sound()


func _find_target() -> Plant:
	if not _zombie.catapult_target_service.is_valid():
		return null
	return _zombie.catapult_target_service.call(_zombie.lane, _zombie.position.x) as Plant


## 剩余 4 / 3 / 2 / 1 发时依次藏第 1~4 颗可见篮球（原版 `ReanimShowTrack(..., HIDDEN)`）
func _hide_rack() -> void:
	if _ammo < 1 or _ammo >= AMMO - RACK_TRACKS.size():
		return
	var zombie_animator := _zombie.animator as ZombieAnimator
	if zombie_animator == null:
		return
	zombie_animator.add_hidden_prefixes([RACK_TRACKS[RACK_TRACKS.size() - _ammo]])


func _play_fire_sound() -> void:
	if not _zombie.is_inside_tree():
		return
	var stream := AssetRegistry.get_audio(SOUND_FIRE)
	if stream == null:
		Log.warn("投石车：缺少音效 %s" % SOUND_FIRE)
		return
	SoundManager.play_foley(stream)
