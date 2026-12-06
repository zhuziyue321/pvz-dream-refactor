class_name ZombieClimbComponent
extends Node
## 爬梯：任何地面僵尸走到「已架梯子」的格子前，不再啃植物，改从梯子上翻过去。
##
## 原版 `Zombie::CanTargetPlant()`：该格 `GridItemHasLadder()` 时返回空，
## `CanTargetPlant()` 的 `HEIGHT_ZOMBIE_NORMAL && mUseLadderCol != col` 分支把
## `mZombieHeight` 改成 `HEIGHT_UP_LADDER`，走 `UpdateClimbingLadder()`：
## `mAltitude += 0.8/tick` 到 90，同时 `mPosX -= 0.5/tick`；到顶后转 `HEIGHT_FALLING` 落地。
##
## 本组件用一条正弦高度曲线（0 → 90 → 0）+ 匀速横移复现这一段，**不改行为状态**：
## 只把宿主 `set_motion_hold(true)` 钉住行走组件，直接写 `position.x` 与视觉高度，
## 结束后放开，僵尸继续往前走。
##
## 触发口：`ZombieEatComponent` 每次找到植物时先问 `Zombie.try_climb_ladder()`；
## 梯子僵尸自己架完梯也会直接调它先翻过去。

## 原版 `HEIGHT_UP_LADDER` 的高度
const CLIMB_ALTITUDE := 90.0
## 横移速度（px/s）：原版 0.5 px/tick × 100 tick/s
const CLIMB_SPEED := 50.0
## 最短 / 最长一次翻越时长（离得远也不至于爬太久）
const MIN_SECONDS := 0.7
const MAX_SECONDS := 2.4
## 落地后停在植物左侧多少像素（攻击框前缘再往前，保证不再判定到同一株）
const LAND_MARGIN := 80.0

var _zombie: Zombie = null
var _active := false
var _elapsed := 0.0
var _duration := 1.0
var _start_x := 0.0
var _end_x := 0.0


func setup(host: Zombie) -> void:
	_zombie = host


## 这一格有梯子就开始翻（成功返回 true，调用方别再咬这株）
func try_start(plant: Plant) -> bool:
	if _active or _zombie == null or plant == null:
		return false
	if not _zombie.is_alive() or _zombie.state == Zombie.State.DIE:
		return false
	if not _zombie.has_ladder_at(plant):
		return false
	var plant_rect := plant.get_collision_rect()
	_start_x = _zombie.position.x
	_end_x = plant_rect.position.x - LAND_MARGIN
	## 已经翻过去了 / 站得太靠左：不再倒着爬回来
	if _end_x >= _start_x - 10.0:
		return false
	_duration = clampf((_start_x - _end_x) / CLIMB_SPEED, MIN_SECONDS, MAX_SECONDS)
	_elapsed = 0.0
	_active = true
	_zombie.stop_eating()
	_zombie.set_eat_blocked(true)
	_zombie.set_motion_hold(true)
	_zombie.play_walk(0.0)
	return true


## 正在翻越（`ZombieEatComponent` 同帧连咬时用它提前收手）
func is_active() -> bool:
	return _active


func _process(delta: float) -> void:
	if not _active:
		return
	if _zombie == null or not _zombie.is_alive():
		_abort()
		return
	if _zombie.is_frozen():
		return
	_elapsed += delta
	var t := clampf(_elapsed / _duration, 0.0, 1.0)
	_zombie.position.x = lerpf(_start_x, _end_x, t)
	## 0 → 90 → 0：上梯、翻顶、落地
	_zombie.set_visual_offset(-CLIMB_ALTITUDE * sin(PI * t))
	if t >= 1.0:
		_finish()


func _finish() -> void:
	_zombie.position.x = _end_x
	_zombie.set_visual_offset(0.0)
	_zombie.set_motion_hold(false)
	_zombie.set_eat_blocked(false)
	_zombie.play_walk(0.0)
	_active = false


## 翻越途中死了 / 被推车收走：把视觉高度和行走锁还原，别留个悬空的尸体
func _abort() -> void:
	if _zombie != null:
		_zombie.set_visual_offset(0.0)
		_zombie.set_motion_hold(false)
		_zombie.set_eat_blocked(false)
	_active = false
