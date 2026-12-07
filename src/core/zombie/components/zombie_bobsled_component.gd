class_name ZombieBobsledComponent
extends Node
## 雪橇车：照原版 `Zombie::UpdateZombieBobsled()` 的「滑 → 起跳下车 → 变普通僵尸」，
## 外加冰道约束。
##
##   · 出场先滑 `mPhaseCounter = 500` tick（5 秒），期间车速固定 `mVelX = 0.6`、播 `push`；
##     这一段不啃植物（原版 `CheckIfPreyCaught()` 只认 `PHASE_ZOMBIE_NORMAL`）；
##   · 500 tick 到点 → `PHASE_BOBSLED_BOARDING`，播一次 `jump`（20fps），播完变成正常僵尸：
##     重抽走速、换 `walk`、恢复啃食；
##   · **冰道**：`mPosX + 10 < mIceMinX` 时每 tick 吃 6 点（600/秒），离冰一秒就散架；
##     没冰时 `mIceMinX` 是 800，所以刚出场那 80px 不算脱轨。
##
## 本作只做「一辆车 = 一只僵尸」的近似：原版 4 名队员是 4 只独立僵尸（`mFollowerZombieID`），
## 下车后按站位各走各的；本作没有拆队 / 合队系统，下车后仍是一只（啃食按 1 张嘴算）。
## 差异见 `docs/模块/关卡3-6~3-9.md` §4。

## 原版 `mPhaseCounter = 500`（100 tick/s）
const SLIDE_SECONDS := 5.0
## 原版 `mVelX = 0.6`
const SLIDE_SPEED := 0.6
## 下车跳跃的播放倍率（原版 `PlayZombieReanim("anim_jump", ..., 20, 20.0f)`）
const BOARDING_ANIM_SPEED := 20.0 / 12.0
## 原版每 tick 的脱轨伤害（`TakeDamage(6, 8U)`）与逻辑帧率
const OFF_ICE_DAMAGE_PER_TICK := 6
const TICKS_PER_SECOND := 100.0
## 动画拿不到时长时的兜底（秒）
const BOARDING_FALLBACK := 0.6

var _zombie: Zombie = null
var _map: BattleMap = null
## 滑行剩余秒数
var _slide_left := SLIDE_SECONDS
## 下车跳跃剩余秒数（<= 0 且 `_dismounting` 才是没开始）
var _dismount_left := 0.0
var _dismounting := false
## 还没结算的脱轨伤害（原版每 tick 6 点，这里按秒攒够 1 点再扣）
var _off_ice_accum := 0.0
## 滑行段要等到 `_ready()` 播完默认 `walk` 之后再换 `push`，否则会被盖回去
var _push_started := false
## 滑行已经结束（下车只做一次；`_slide_left` 归零后会一直 <= 0）
var _slide_done := false


func setup(host: Zombie) -> void:
	_zombie = host
	if host.definition == null or not host.definition.is_bobsled():
		set_process(false)
		return
	## 滑行段不许啃（原版 `PHASE_ZOMBIE_NORMAL` 之外的相位不找猎物）
	host.set_eat_blocked(true)
	if host.walk != null:
		host.walk.set_speed(SLIDE_SPEED)


## 还坐在雪橇上（原版 `IsBobsledTeamWithSled()`：这种被小推车碾不能翻滚，雪橇一起炸飞）
func has_sled() -> bool:
	return not _slide_done and not _dismounting


func _process(delta: float) -> void:
	if _zombie == null or not is_instance_valid(_zombie) or not _zombie.is_alive():
		return
	if _zombie.state == Zombie.State.DIE or _zombie.state == Zombie.State.MOWERED:
		return
	if not _push_started:
		_push_started = true
		_zombie.play_walk_as(ZombieDef.ROLE_PUSH, 0.0)
	_apply_off_ice_damage(delta)
	if _zombie.state == Zombie.State.DIE:
		return
	if _dismounting:
		_advance_dismount(delta)
		return
	if _slide_done:
		return
	_slide_left = maxf(_slide_left - delta, 0.0)
	if _slide_left <= 0.0:
		_start_dismount()


## 下车跳：播一次 `jump`，播完接走路（原版 `PHASE_BOBSLED_BOARDING`）
func _start_dismount() -> void:
	_slide_done = true
	_dismounting = true
	_zombie.set_eat_blocked(true)
	if not _zombie.play_state(Zombie.ANIM_VAULT, false, false, BOARDING_ANIM_SPEED, 0.0):
		Log.warn("Bobsled：没有 jump 动画，直接下车")
		_finish_dismount()
		return
	_dismount_left = _boarding_seconds()


func _advance_dismount(delta: float) -> void:
	_dismount_left = maxf(_dismount_left - delta, 0.0)
	if _dismount_left <= 0.0:
		_finish_dismount()


## 下车完成：摘掉 `push`、重抽走速、恢复啃食（原版 `PickRandomSpeed()` + 普通僵尸相位）
func _finish_dismount() -> void:
	if not _dismounting:
		return
	_dismounting = false
	if _zombie == null or not is_instance_valid(_zombie) or not _zombie.is_alive():
		return
	if _zombie.walk != null:
		_zombie.walk.roll_default_speed()
	_zombie.set_eat_blocked(false)
	_zombie.play_walk(0.0)


## 跳跃动画的真实秒数（按播放倍率折算）
func _boarding_seconds() -> float:
	var animator := _zombie.animator as ZombieAnimator
	if animator == null:
		return BOARDING_FALLBACK
	var length := animator.get_current_animation_length()
	if length <= 0.0:
		return BOARDING_FALLBACK
	return maxf(length / BOARDING_ANIM_SPEED, 0.1)


## 原版 `UpdateZombieBobsled()`：`mPosX + 10 < mIceMinX` 就按 tick 扣血
func _apply_off_ice_damage(delta: float) -> void:
	var map := _resolve_map()
	if map == null:
		return
	if map.has_ice_at(_zombie.lane, _zombie.position.x):
		_off_ice_accum = 0.0
		return
	_off_ice_accum += float(OFF_ICE_DAMAGE_PER_TICK) * TICKS_PER_SECOND * delta
	var whole := int(_off_ice_accum)
	if whole <= 0:
		return
	_off_ice_accum -= float(whole)
	_zombie.take_body_damage(whole)


func _resolve_map() -> BattleMap:
	if _map != null and is_instance_valid(_map):
		return _map
	var lawn := _zombie.get_parent()
	_map = lawn.get_parent() as BattleMap if lawn != null else null
	return _map
