class_name ZombieYetiComponent
extends Node
## 雪人僵尸：4-10 的稀有客串。先在草坪上正常走 15~20 秒，然后掉头就往屏幕右边跑，
## 跑出右沿直接消失（原版 `CheckForBoardEdge()` 的 `IsWalkingBackwards() && mPosX > 850`）。
##
## 照原版 `Zombie::UpdateYeti()` / 构造函数：
##   · `mPhaseCounter = RandRangeInt(1500, 2000)`（tick），走着走着到 0 就 `mHasObject = false`；
##   · 掉头后 `PickRandomSpeed()` 走进 `PHASE_YETI_RUNNING` 分支，`mVelX = 0.8`（走路时 0.4）；
##   · 掉头期间不再啃植物。
##
## 被打死掉 4 颗钻石不在这里：走 `BattleScreen._drop_zombie_coin()` 的雪人分支。

## 原版逻辑帧率
const TICKS_PER_SECOND := 100.0
## 原版 `mPhaseCounter = RandRangeInt(1500, 2000)`
const WALK_TICKS_MIN := 1500
const WALK_TICKS_MAX := 2000
## 原版 `PHASE_YETI_RUNNING` 的 `mVelX = 0.8`
const RUN_SPEED := 0.8
## 原版 `CheckForBoardEdge()`：倒着走（朝右）到 850 就消失
const ESCAPE_X := 850.0

var _zombie: Zombie = null
var _walk_left := 0.0
var _running := false


func setup(host: Zombie) -> void:
	_zombie = host
	_walk_left = float(randi_range(WALK_TICKS_MIN, WALK_TICKS_MAX))


func is_running() -> bool:
	return _running


func _process(delta: float) -> void:
	if _zombie == null or not _zombie.is_alive() or _zombie.is_frozen():
		return
	if not _running:
		_walk_left -= delta * TICKS_PER_SECOND
		if _walk_left <= 0.0 and _zombie.has_head():
			_begin_run()
		return
	if _zombie.position.x >= ESCAPE_X:
		_zombie.disappear(&"yeti_escape")


## 掉头逃跑：镜像身体、提速、不再啃植物
func _begin_run() -> void:
	_running = true
	_zombie.set_eat_blocked(true)
	_zombie.set_walking_backwards(true)
	if _zombie.walk != null:
		_zombie.walk.set_speed(RUN_SPEED)
		_zombie.walk.passive = false
	_zombie.play_walk(0.0)
