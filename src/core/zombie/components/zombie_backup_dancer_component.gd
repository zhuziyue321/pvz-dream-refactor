class_name ZombieBackupDancerComponent
extends Node
## 伴舞僵尸：原版 `Zombie::SummonBackupDancer()` / `UpdateZombieBackupDancer()`。
##
##   · 升起复用 `Zombie.rise_from_grave()`（原版 `mAltitude` 从 -200 到 0，1.5 秒），
##     升起时冻在 `anim_armraise` 第 0 帧（原版 `SetAnimRate(0)`），并撒土 + `gravestone_rumble`；
##   · 升出来后始终跟舞王同步：舞王走步段就 `walk` + 前进，舞王举手段 / 指天 / 定格就
##     `armraise` + 站住；舞王死了就自己按同样的 4.6 秒循环跳；
##   · 全组停 / 走由 [ZombieDancerComponent] 统一发 `set_motion_hold()`。

const RISE_SECONDS := 1.5
## 原版 `PARTICLE_DANCER_RISE` 的出生点：`mPosX + 60, mPosY + 110`
const RISE_PARTICLE_OFFSET := Vector2(60.0, 110.0)
## 舞王死了以后自己的循环，与舞王同口径（23 帧 × 0.2 秒）
const DANCE_FRAME_SECONDS := 0.2
const DANCE_FRAMES := 23
const DANCE_CYCLE_SECONDS := DANCE_FRAME_SECONDS * DANCE_FRAMES
const WALK_LAST_FRAME := 11
const RAISE_LAST_FRAME := 21

var _zombie: Zombie = null
var _leader: Zombie = null
var _walking := false
var _dance_time := 0.0


func setup(host: Zombie) -> void:
	_zombie = host


## 舞王在 `SummonBackupDancers()` 里建完立刻调：接老大、从地里升
func attach_leader(leader: Zombie) -> void:
	_leader = leader
	if _zombie == null or not _zombie.is_alive() or _zombie.is_rising():
		return
	_zombie.rise_from_grave(_zombie.position)
	## 原版升起时 `SetAnimRate(0)`：冻在 `anim_armraise` 第 0 帧
	_zombie.state = Zombie.State.RISE
	_zombie.play_state(Zombie.ANIM_ARMRAISE, false, true, 0.0, 0.0)
	var parent := _zombie.get_parent()
	if parent != null:
		ZombieParticles.dancer_rise(parent, _zombie.position + RISE_PARTICLE_OFFSET,
				_zombie.z_index)


func is_rising() -> bool:
	return _zombie != null and _zombie.is_alive() and _zombie.is_rising()


## 伴舞现在是不是在走步段（舞王组判定用）
func get_is_walking() -> bool:
	return not is_rising() and _walking


func _process(delta: float) -> void:
	if _zombie == null or not _zombie.is_alive():
		return
	if _zombie.state == Zombie.State.MOWERED or _zombie.state == Zombie.State.DIE:
		return
	## 还在升：`Zombie._process()` 推高度，这里等
	if _zombie.is_rising():
		return
	## 正在啃植物：动作交给 EAT，吃完再跟舞王
	if _zombie.is_eating():
		return
	if _leader != null and is_instance_valid(_leader) and _leader.is_alive():
		_follow_leader()
	else:
		_advance_own_dance(delta)


## 跟舞王：动作 / 停走都抄老大这一拍
func _follow_leader() -> void:
	var walking := _leader.dancer != null and _leader.dancer.get_is_walking()
	_walking = walking
	_sync_animation(walking)
	_zombie.set_motion_hold(not walking)


func _sync_animation(walking: bool) -> void:
	if _zombie.anim_state == null:
		return
	var wanted := Zombie.ANIM_WALK if walking else Zombie.ANIM_ARMRAISE
	if _zombie.anim_state.get_current_state() == wanted:
		return
	if walking:
		_zombie.play_dance_walk()
	else:
		_zombie.play_dance_raise()


## 老大死了：自己按 4.6 秒一圈跳
func _advance_own_dance(delta: float) -> void:
	_dance_time += delta
	var frame := int(floor(fmod(_dance_time, DANCE_CYCLE_SECONDS) / DANCE_FRAME_SECONDS))
	var walking := frame <= WALK_LAST_FRAME or frame > RAISE_LAST_FRAME
	_walking = walking
	_sync_animation(walking)
	_zombie.set_motion_hold(not walking)
