class_name ZombieImpComponent
extends Node
## 小鬼僵尸（原版 `ZOMBIE_IMP`，`Zombie::UpdateZombieImp()`）。
##
## 被巨人扔出来时走抛物线：
##   · 初始海拔 `mAltitude = 88`，竖直速度 `mVelZ = 0.5 * (投掷距离 / 3) * 0.05`（px/tick）；
##   · 每 tick：`mAltitude += mVelZ + 0.5 * (-0.05)`、`mVelZ -= 0.05`、`mPosX -= mVelX`；
##   · 海拔降到 0 → 播 `anim_land`（24fps、播一次停住），播完转普通走路。
##
## 飞行 / 落地期间不推进行走、不啃；落地后交还普通僵尸的走 / 啃。
## 抛物线用像素秒制积分（重力 `0.05 * 100² = 500 px/s²`），落点与逐 tick 公式一致。

## 原版 `THOWN_ZOMBIE_GRAVITY = 0.05`（px/tick²）
const GRAVITY := 0.05 * 100.0 * 100.0
## 原版 `anim_land` 帧率
const LAND_FPS := 24.0

var _zombie: Zombie = null
var _flying := false
var _landing := false
var _altitude := 0.0
var _vel_z := 0.0
var _vel_x := 0.0
var _land_left := 0.0


func setup(host: Zombie) -> void:
	_zombie = host


## 被巨人扔出：给竖直 / 横向初速与起始海拔（像素秒制）
func start_thrown(vel_x: float, vel_z: float, altitude: float) -> void:
	if _zombie == null:
		return
	_vel_x = vel_x
	_vel_z = vel_z
	_altitude = maxf(altitude, 0.0)
	_flying = true
	_landing = false
	_zombie.set_motion_hold(true)
	_zombie.set_eat_blocked(true)
	if _zombie.shadow != null:
		_zombie.shadow.visible = false
	_zombie.set_visual_offset(-_altitude)
	_zombie.play_imp_thrown()


func _process(delta: float) -> void:
	if _zombie == null or not _zombie.is_alive() or _zombie.is_frozen():
		return
	if _flying:
		_advance_flight(delta)
	elif _landing:
		_land_left -= delta
		if _land_left <= 0.0:
			_finish_landing()


func _advance_flight(delta: float) -> void:
	_vel_z -= GRAVITY * delta
	_altitude += _vel_z * delta
	_zombie.position.x -= _vel_x * delta
	_zombie.set_visual_offset(-maxf(_altitude, 0.0))
	if _altitude <= 0.0:
		_altitude = 0.0
		_flying = false
		_landing = true
		_zombie.set_visual_offset(0.0)
		_land_left = _zombie.play_imp_land()
		if _land_left <= 0.0:
			_land_left = 0.5


func _finish_landing() -> void:
	_landing = false
	_zombie.set_motion_hold(false)
	_zombie.set_eat_blocked(false)
	if _zombie.shadow != null:
		_zombie.shadow.visible = true
	_zombie.play_walk(0.0)


## 正在飞 / 正在落地（其它组件不用再判 `state`）
func is_busy() -> bool:
	return _flying or _landing


## 原版 `PHASE_IMP_GETTING_THROWN`：腾空段只吃 `DAMAGES_OFF_GROUND`
func is_thrown() -> bool:
	return _flying
