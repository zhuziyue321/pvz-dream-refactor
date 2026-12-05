class_name ZombieWalkComponent
extends Node
## 僵尸行走组件：照原版 `Zombie::UpdateZombieWalking()` 推进 x，走到棋盘边缘报「进屋」。
##
## 速度口径（原版 `mVelX` 是 px/tick，逻辑 100 tick/s；每只僵尸出场时在 `ZombieDef` 的
## `walk_speed_min` / `walk_speed_max` 区间里随机抽一个）：
##
##   · **有 `_ground` 轨道**（普通 / 旗帜 / 撑杆跳…走路动作全都有）：原版不看动画帧，
##     每 tick 推进 `GetTrackVelocity("_ground") * mScaleZombie`；而 `UpdateAnimSpeed()`
##     又用同一个 `mVelX` 反推动画帧率 `rate = mVelX * 帧数 / 整段位移 * 47`。
##     两式一约，每 tick 位移 = `0.47 * mVelX * 帧数 / (帧数 - 1)`
##     （47 是原版那颗常数，0.47 = 47 × `SECONDS_PER_UPDATE`）。
##     普通僵尸（47 帧）因此是 `48.04 * mVelX` px/s，脚与草地同步、不打滑。
##   · **没有 `_ground` 轨道**：原版走 `else` 分支（只有没有 body reanim 才进得去），
##     读 `mFrame 0~2 / 6~8` 六帧推进，平均下来就是 `mVelX * 0.5` —— 这里按
##     `WALK_STEP_RATIO` 折算，不再读动画帧。
##
## 不在这里做的事：啃食（`ZombieEatComponent`）、朝向、动画（宿主 `Zombie`）。

## 原版逻辑帧率：`mVelX` 与 `BOARD_EDGE` 都是这套口径
const TICKS_PER_SECOND := 100.0
## 原版 `Reanimation` 的 `SECONDS_PER_UPDATE`：一个逻辑 tick 多少秒
const SECONDS_PER_TICK := 0.01
## 原版 `Zombie::UpdateAnimSpeed()` 把 `mVelX` 折成动画帧率的常数（`47.0f`）
const GROUND_RATE_CONSTANT := 47.0
## 没有 `_ground` 轨道时的平均位移折算（12 帧里 6 帧推进 → 0.5）
const WALK_STEP_RATIO := 0.5
## 原版 `Zombie::UpdateZombie()` 每逻辑帧把 y 往目标靠，最多 ±1px
const MAX_Y_STEP_PER_TICK := 1.0
## 原版 `GameConstants.h` 的 `BOARD_EDGE`：普通僵尸 `mX <= -100` 且有头 → 进屋
const BOARD_EDGE := -100.0

## 本只僵尸的速度（px/tick，出场时抽定）
var speed := 0.0
## 停止推进（进屋 / 关卡冻住时置 true；吃 / 死由宿主状态自己判）
var passive := false

var _zombie: Zombie = null


## 绑定宿主并抽速度；`def` 为空时用原版兜底区间
func setup(host: Zombie, def: ZombieDef) -> void:
	_zombie = host
	if def == null:
		speed = ZombieDef.DEFAULT_WALK_SPEED_MIN
		return
	speed = randf_range(def.walk_speed_min, def.walk_speed_max)


## 每 tick 位移（px/tick，未折算冰冻）
##
## 有 `_ground` 轨道时按轨道速度走（见文件头）；没有时退回「12 帧里 6 帧推进」的平均值。
func get_speed_per_tick() -> float:
	var metrics := _ground_metrics()
	var frames := float(metrics.get("frames", 0))
	if frames > 1.0:
		return speed * GROUND_RATE_CONSTANT * SECONDS_PER_TICK * frames / (frames - 1.0)
	return speed * WALK_STEP_RATIO


## 当前平均速度（px/s，已折算走-停帧；冰冻减半 —— 原版 `mChilledCounter > 0 ? 0.5 : 1.0`）
func get_speed_per_second() -> float:
	return get_speed_per_tick() * TICKS_PER_SECOND * get_chill_factor()


## 原版 `Zombie::UpdateAnimSpeed()` 给这只僵尸算出的动画帧率（fps，12 = reanim 原帧率）
##
## `rate = mVelX * 帧数 / 整段位移 * 47`，正常走路时约等于 `mVelX * 0.94 * 47`。
## 返回 0 = 走路动画里没有 `_ground` 轨道，调用方按 `mAnimTicksPerFrame` 自行折算。
func get_anim_rate() -> float:
	var metrics := _ground_metrics()
	var frames := float(metrics.get("frames", 0))
	var distance := absf(float(metrics.get("distance", 0.0)))
	if frames <= 0.0 or distance < 0.001:
		return 0.0
	return speed * frames / distance * GROUND_RATE_CONSTANT


## 冰冻倍率（宿主还在才读，避免已释放对象）
func get_chill_factor() -> float:
	return _zombie.get_chill_speed_factor() if _zombie != null else 1.0


func _process(delta: float) -> void:
	if passive or _zombie == null or not _zombie.can_walk():
		return
	_zombie.position.x -= get_speed_per_second() * delta
	_follow_row_y(delta)
	if _zombie.position.x <= BOARD_EDGE:
		passive = true
		_zombie.on_reached_house()


## 当前走路动作的 `_ground` 数据（宿主按角色缓存，角色切换 —— 撑杆跳落地 —— 自动换一份）
func _ground_metrics() -> Dictionary:
	if _zombie == null:
		return {}
	return _zombie.get_ground_metrics(_zombie.get_walk_role())


## 屋顶斜坡上 y 要随 x 变（原版 `mPosY = GetPosYBasedOnRow(mRow)` 每帧追随）。
## 地图从僵尸的父层（Lawn）往上取，没有地图时保持出生点的 y。
func _follow_row_y(delta: float) -> void:
	var map: BattleMap = null
	var lawn := _zombie.get_parent()
	if lawn != null:
		map = lawn.get_parent() as BattleMap
	if map == null:
		return
	var desired := map.get_zombie_y(_zombie.position.x, _zombie.lane)
	var step := MAX_Y_STEP_PER_TICK * TICKS_PER_SECOND * delta
	_zombie.position.y = move_toward(_zombie.position.y, desired, step)
