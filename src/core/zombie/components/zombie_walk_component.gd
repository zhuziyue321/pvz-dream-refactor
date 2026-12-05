class_name ZombieWalkComponent
extends Node
## 僵尸行走组件：照原版 `Zombie::UpdateZombieWalking()` 推进 x，走到棋盘边缘报「进屋」。
##
## 速度单位是原版 `mVelX`（px/tick，逻辑 100 tick/s），每只僵尸出场时在 `ZombieDef` 的
## `walk_speed_min` / `walk_speed_max` 区间里随机抽一个（普通僵尸 0.23~0.37）。
##
## 两个近似（原版口径与这里差在哪，写清楚免得以后当成 bug）：
##   · 原版只在走路动画 12 帧里的 6 帧推进（`mFrame 0~2 / 6~8`），这里按平均折算
##     `WALK_STEP_RATIO = 0.5`，不再读动画帧；
##   · 原版有 `_ground` 轨道时按轨道位移反推速度，这里一律用 `mVelX`。
## 两者合起来的平均速度与原版同量级（普通僵尸约 15 px/s，走一格 80px 约 5 秒）。
##
## 不在这里做的事：啃食（`ZombieEatComponent`）、朝向、动画（宿主 `Zombie`）。

## 原版逻辑帧率：`mVelX` 与 `BOARD_EDGE` 都是这套口径
const TICKS_PER_SECOND := 100.0
## 原版走路动画 12 帧里 6 帧推进（`mFrame 0~2`、`6~8`）→ 平均位移折算比例
const WALK_STEP_RATIO := 0.5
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


## 当前平均速度（px/s，已折算走-停帧；冰冻减半 —— 原版 `mChilledCounter > 0 ? 0.5 : 1.0`）
func get_speed_per_second() -> float:
	return speed * TICKS_PER_SECOND * WALK_STEP_RATIO * get_chill_factor()


## 冰冻倍率（宿主还在才读，避免已释放对象）
func get_chill_factor() -> float:
	return _zombie.get_chill_speed_factor() if _zombie != null else 1.0


func _process(delta: float) -> void:
	if passive or _zombie == null or not _zombie.can_walk():
		return
	_zombie.position.x -= get_speed_per_second() * delta
	if _zombie.position.x <= BOARD_EDGE:
		passive = true
		_zombie.on_reached_house()
