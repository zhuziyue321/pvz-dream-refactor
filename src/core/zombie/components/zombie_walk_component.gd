class_name ZombieWalkComponent
extends Node
## 僵尸行走组件：照原版 `Zombie::UpdateZombieWalking()` 推进 x，走到棋盘边缘报「进屋」。
##
## 位移**跟着动画走**，不是另算一个常数速度：
##
##   · 走路动画带 `_ground` 轨道时（普通 / 旗帜 / 撑杆跳…全都有），原版每 tick 推进
##     `GetTrackVelocity("_ground") * mScaleZombie` —— 就是这条地面轨迹的逐帧位移。
##     这里直接读 `_ground` 节点这一帧的 x 变化（R2GA 把轨道转成了同名 `Sprite2D`，
##     位置轨道的位移量 = 僵尸在世界里该走的距离），所以脚步、顿挫、冰冻减速天然与动画一致。
##   · 没有 `_ground` 轨道时，原版走 `aSpeed = mVelX`（含冰冻 ×0.5）那一支，
##     这里按 `mVelX × 100 × 冰冻` 匀速推。
##
## `mVelX` 只决定走路动画播多快（见 `Zombie._walk_anim_speed()`），
## 「一循环走多远」由 reanim 自己定 —— 与原版同一套因果关系。

## 原版逻辑帧率：`mVelX` 与 `BOARD_EDGE` 都是这套口径
const TICKS_PER_SECOND := 100.0
## 原版 `Reanimation` 的 `SECONDS_PER_UPDATE`：一个逻辑 tick 多少秒
const SECONDS_PER_TICK := 0.01
## 原版 `Zombie::UpdateAnimSpeed()` 把 `mVelX` 折成动画帧率的常数（`47.0f`）
const GROUND_RATE_CONSTANT := 47.0
## 原版 `Zombie::UpdateZombie()` 每逻辑帧把 y 往目标靠，最多 ±1px
const MAX_Y_STEP_PER_TICK := 1.0
## 原版 `GameConstants.h` 的 `BOARD_EDGE`：默认进屋线；特殊类型由 `ZombieDef.get_board_edge()` 覆盖
const BOARD_EDGE := -100.0
## 原版 `Zombie::CheckForBoardEdge()`：无头僵尸 `mX <= aEdgeX + 70` 时吃一发 1800
## （flags 9：不经护盾 / 不闪白），不会触发 `ZombiesWon()`
const HEADLESS_EDGE_MARGIN := 70.0
const HEADLESS_EDGE_DAMAGE := 1800

## 本只僵尸的速度（px/tick，出场时抽定；只用来定动画帧率）
var speed := 0.0
## 停止推进（进屋 / 关卡冻住时置 true；吃 / 死由宿主状态自己判）
var passive := false

var _zombie: Zombie = null
## 上一帧 `_ground` 轨道的 x（`NAN` = 还没取基准：刚切动作 / 站住 / 没有这条轨道）
var _last_ground_x := NAN


## 绑定宿主并抽速度；`def` 为空时用原版兜底区间
func setup(host: Zombie, def: ZombieDef) -> void:
	_zombie = host
	if def == null:
		speed = ZombieDef.DEFAULT_WALK_SPEED_MIN
		return
	speed = randf_range(def.walk_speed_min, def.walk_speed_max)


## 按原版 `PickRandomSpeed()` 的**默认分支**重抽速度（0.23~0.37）
##
## 只给「出场之后要换速度段」的类型用：撑杆跳落地时 `StartWalkAnim()` 会再抽一次，
## 那之后它就是普通僵尸的走速，不再是起跳前的 0.66~0.68。
func roll_default_speed() -> void:
	speed = randf_range(ZombieDef.DEFAULT_WALK_SPEED_MIN, ZombieDef.DEFAULT_WALK_SPEED_MAX)


## 直接写速度（原版 `UpdateZombieSnorkel()` 进水后固定 `mVelX = 0.2`）
func set_speed(value: float) -> void:
	speed = maxf(value, 0.01)


## 平均每 tick 位移（px/tick；实际推进逐帧读动画，这里只给量级 / 回归用）
##
## 有 `_ground` 轨道：一个循环走完整段位移的距离除以循环时长（= `0.47 × mVelX × 帧数/(帧数-1)`），
## 再乘 `mScaleZombie`（原版 `aSpeed = GetTrackVelocity("_ground") * mScaleZombie`）；
## 没有：原版就是每 tick 走满 `mVelX`（这一支不乘缩放）。
func get_speed_per_tick() -> float:
	var frames := float(_ground_metrics().get("frames", 0))
	if frames > 1.0:
		return speed * GROUND_RATE_CONSTANT * SECONDS_PER_TICK * frames / (frames - 1.0) \
			* _body_scale()
	return speed


## 当前平均速度（px/s；冰冻减半 —— 原版 `mChilledCounter > 0 ? 0.5 : 1.0`）
func get_speed_per_second() -> float:
	return get_speed_per_tick() * TICKS_PER_SECOND * get_chill_factor()


## 原版 `Zombie::UpdateAnimSpeed()` 给这只僵尸算出的动画帧率（fps，12 = reanim 原帧率）
##
## `rate = mVelX * 帧数 / 整段位移 * 47 / mScaleZombie`，正常走路时约等于 `mVelX * 0.94 * 47`。
## 缩到 0.5 的僵尸帧率翻倍（小腿倒得快），位移那一端再乘回 0.5，世界速度不变。
## 返回 0 = 走路动画里没有 `_ground` 轨道，调用方按 `mAnimTicksPerFrame` 自行折算。
func get_anim_rate() -> float:
	var metrics := _ground_metrics()
	var frames := float(metrics.get("frames", 0))
	var distance := absf(float(metrics.get("distance", 0.0)))
	if frames <= 0.0 or distance < 0.001:
		return 0.0
	return speed * frames / distance * GROUND_RATE_CONSTANT / _body_scale()


## 冰冻倍率（宿主还在才读，避免已释放对象）
func get_chill_factor() -> float:
	return _zombie.get_chill_speed_factor() if _zombie != null else 1.0


func _process(delta: float) -> void:
	if passive or _zombie == null or not _zombie.can_walk():
		## 站住 / 换动作：丢基准，下次起步不把这一段的位移算进来
		_last_ground_x = NAN
		return
	_zombie.position.x += _take_step(delta) * _forward_sign()
	_follow_row_y(delta)
	## 倒着走（矿工出土 / 雪人逃跑）：朝右走出棋盘就消失（原版 `CheckForBoardEdge()`
	## 的 `if (IsWalkingBackwards() && mPosX > 850) DieNoLoot()`）
	if _zombie.is_walking_backwards():
		if _zombie.position.x >= Zombie.MIND_CONTROL_EXIT_X:
			passive = true
			_zombie.disappear(&"walk_backwards_exit")
		return
	## 被迷糊菇策反：朝右走出棋盘就消失（原版 `mMindControlled` 的右沿处理）
	if _zombie.is_mind_controlled():
		if _zombie.position.x >= Zombie.MIND_CONTROL_EXIT_X:
			passive = true
			_zombie.leave_field()
		return
	## 原版 `CheckForBoardEdge()` 的 `aEdgeX` 按类型取（普通 -100 / 撑杆 -150 / 冰车 -175 …）
	var edge := BOARD_EDGE
	if _zombie.definition != null:
		edge = _zombie.definition.get_board_edge()
	## 无头僵尸不吃「进屋判负」，到 edge+70 直接吃 1800
	if _zombie.position.x <= edge + HEADLESS_EDGE_MARGIN and not _zombie.has_head():
		_zombie.take_body_damage(HEADLESS_EDGE_DAMAGE)
		if not _zombie.is_alive():
			passive = true
			return
	if _zombie.position.x <= edge:
		## 无头僵尸继续往左（上面每帧补 1800，正常一发就死），不会触发 `ZombiesWon()`
		if not _zombie.has_head():
			return
		passive = true
		_zombie.on_reached_house()


## 本帧位移（px，正数 = 朝僵尸正前方）
##
## 有 `_ground` 轨道：直接取这条轨迹这一帧的 x 变化（动画倍率、冰冻、起步顿挫都已经在里面）；
## 没有：退回原版 `aSpeed = mVelX`（冰冻 ×0.5）的匀速口径。
func _take_step(delta: float) -> float:
	if _ground_metrics().is_empty():
		_last_ground_x = NAN
		return speed * get_chill_factor() * TICKS_PER_SECOND * delta
	var current := _zombie.animator.get_ground_offset_x()
	var previous := _last_ground_x
	_last_ground_x = current
	if is_nan(current) or is_nan(previous):
		return 0.0
	var step := current - previous
	## 太空步的 `_ground` 是往负方向走的（角色相对地面向后），循环回卷那一下是正跳；
	## 普通走路反过来：正走、回卷是负跳。两种都取「真正迈出去的那一段」。
	if _zombie.get_walk_role() == ZombieDef.ROLE_MOONWALK:
		return -step * _body_scale() if step < 0.0 else 0.0
	return step * _body_scale() if step > 0.0 else 0.0


## 宿主当前缩放倍率（没有宿主按 1.0）
func _body_scale() -> float:
	return _zombie.get_body_scale() if _zombie != null else 1.0


## 正前方在世界上是 +x 还是 -x：僵尸原画朝左（不镜像时前进方向是 -x），掉头后 Body 翻过来变 +x
func _forward_sign() -> float:
	return -1.0 if _zombie.facing < 0 else 1.0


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
