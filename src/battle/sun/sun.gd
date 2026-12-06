class_name Sun
extends Node2D
## 一颗阳光：原版 `Coin` 里的 `COIN_SUN` 那一支（`Lawn/Coin.cpp`）。
##
## 只负责这一颗自己的一生：
##   · **下落**：匀速（原版 `mVelY = 0.67` / tick，100 tick 每秒 → 67 px/s），落到 `mGroundY`；
##   · **停留**：落地后 `GetDisappearTime()` = 750 tick = 7.5 秒，超时淡出（`StartFade` 15 tick = 0.15 秒）；
##   · **点击 / 收走**：判定框 = 60x60 外扩 15（原版 `MouseHitTest`，**不随缩放变**），
##     点一下就从当前位置飞向卡槽（`UpdateCollected()`：每 tick 走掉剩余距离的 1/21，
##     到 8 px 内算入账，边飞边缩到 0.5 倍、边飞边淡到 0.35）；到点发 `collected(value)`。
##
## 坐标口径：原版 `Coin` 的 `mPosX/mPosY` 是 **60x60 框的左上角**，reanim 原点在框中心
## （`SetPosition(mPosX + 30, mPosY + 30)`）。本场景的根节点就是 reanim 原点，所以外部摆位、
## 落点、入槽目标点都要加 [constant CENTER_OFFSET]。
##
## 生成走 `SkySunSpawner`（判断白天 / 场景、随机横向与落点、计时都在那边），
## 本类不自己计时生成，也不认识 `BattleManager` 与 HUD：只把「被点走」「飞到」两件事发出去。

## 被点走 / 被自动收走的那一刻发一次（还在飞）：参数是这颗的价值
##
## 入账方要先把这笔记进「在途」（原版 `CountSunBeingCollected()`），
## 这样点下去的那一拍卡面就能解灰、种子包也能拿起来 —— 不必等 0.x 秒飞到位。
signal picking(value: int)
## 飞到卡槽时发一次：参数是这颗的价值
signal collected(value: int)

## 画在所有行实体 / 粒子之上（`Suns` 层，Dream 取 4002；行实体最高 295、粒子 4000）
const Z_INDEX := 4002
## 阳光面值（天降阳光 = 原版 `GetSunValue()` 的 `COIN_SUN` = 25）
const DEFAULT_VALUE := 25
## 默认倍率（原版 `GetSunScale()`：普通阳光 1.0 / 小阳光 0.5 / 大阳光 2.0）
const DEFAULT_SCALE := 1.0
## 原版 60x60 框中心相对左上角的偏移；根节点是 reanim 原点，所以外部摆位要加它
const CENTER_OFFSET := Vector2(30.0, 30.0)
## 点击判定半宽 = 60x60 框各边外扩 15（原版 `aExtraClickSize`，只给 `COIN_SUN`）
##
## 关键：原版判定框跟 `mWidth/mHeight` 走，**不随 `mScale` 变**。这里同样不读节点 `scale`：
## 向日葵刚冒出的阳光（0.4 倍）与将来的大阳光（2 倍）点击范围都是这 90x90。
const HIT_HALF := Vector2(45.0, 45.0)
## 下落速度（原版每 tick 0.67 像素 × 100 tick/s）
const FALL_SPEED := 67.0
## 原版逻辑帧率（100 tick/s）：植物产阳光的初速 / 加速度都是每 tick 口径
const TICKS_PER_SECOND := 100.0
## 棋盘宽（原版 `BOARD_WIDTH`）：植物阳光的横向反弹边界
const BOARD_WIDTH := 800.0
## 植物产阳光（原版 `COIN_MOTION_FROM_PLANT`）：向上初速 `-1.7 - Rand(1.7)` px/tick
const POP_VEL_Y_BASE := -1.7
const POP_VEL_Y_RANDOM := 1.7
## 横向初速 `-0.4 + Rand(0.8)` px/tick
const POP_VEL_X_BASE := -0.4
const POP_VEL_X_RANDOM := 0.8
## 抛物线加速度（每 tick +0.09）
const POP_ACCEL_PER_TICK := 0.09
## 落地 y = 起点 + 15 + Rand(20)（原版 `mGroundY = mPosY + 15 + Rand(20)`）
const POP_GROUND_MIN := 15
const POP_GROUND_MAX := 34
## 起始缩放 0.4，每 tick 长大 0.02（长到 `sun_scale` 为止）
const POP_START_SCALE := 0.4
const POP_GROW_PER_TICK := 0.02
## 落地后停留多久开始淡出（原版 `GetDisappearTime()` = 750 tick）
const LINGER_SECONDS := 7.5
## 淡出时长（原版 `StartFade()` = 15 tick）
const FADE_SECONDS := 0.15
## 飞向卡槽：每 tick 走掉剩余距离的 1/21（原版 `UpdateCollected()`）
const FLY_STEP_PER_TICK := 1.0 / 21.0
## 到这个距离内算入账（原版 `mCollectionDistance < 8.0`）
const FLY_SCORE_DISTANCE := 8.0
## 飞行中的缩放：`Clamp(距离 * 0.05, 0.5, 1.0)`，再乘阳光自己的倍率
const FLY_SCALE_PER_PX := 0.05
const FLY_SCALE_MIN := 0.5
## 飞行中的透明度：`Clamp(距离 * 0.035, 0.35, 1.0)`（原版 `aAlpha`）
const FLY_ALPHA_PER_PX := 0.035
const FLY_ALPHA_MIN := 0.35
## 收走音效（原版 `FOLEY_SUN`；pak 里没有同名 ogg，Dream 同样用 `points.ogg`）
const PICK_SOUND := "res://pak/sounds/points.ogg"

## 这一颗的状态
enum State { FALLING, LANDED, COLLECTED, FADING, POPPING, DONE }

@onready var _pick_button: Button = $Button

## 面值（天降 25；小 / 大阳光以后由生成方传值）
var value: int = DEFAULT_VALUE
## 这一颗的倍率（原版 `GetSunScale()`：视觉缩放与飞行缩放的基准，判定框不受它影响）
var sun_scale: float = DEFAULT_SCALE
## 落地的 y（reanim 原点坐标；生成方写进 `begin_fall()`）
var _ground_y := 0.0
## 落地后停留多久开始淡出；<= 0 = 不淡出、一直留着等玩家点（教程那颗，见 `begin_fall()`）
var _linger := LINGER_SECONDS
## 飞到哪儿（卡槽附近的 reanim 原点坐标）
var _collect_target := Vector2.ZERO
## 当前状态
var _state: State = State.FALLING
## 落地后还剩多久开始淡出
var _linger_left := LINGER_SECONDS
## 是否已经被点走（防连点 / 防重复入账）
var _picked := false
## 植物产阳光的当前速度（px/s）与竖向加速度（px/s²）
var _vel := Vector2.ZERO
var _accel_y := 0.0
## 宿主注入的「这一下点击归不归阳光」（手持物 / 卡槽条 / 结算期都不归它）
var _pick_gate: Callable = Callable()
## 淡出动画（原版淡出期间还能被点走，那时要把这条 tween 掐掉）
var _fade_tween: Tween = null


func _ready() -> void:
	z_index = Z_INDEX
	_pick_button.pressed.connect(_on_pick_button_pressed)
	set_process(true)


#region 装配
## 生成方在 `add_child()` 之前调用：面值 + 卡槽目标点 + 倍率
func setup(sun_value: int, collect_target: Vector2,
		spawn_scale: float = DEFAULT_SCALE) -> void:
	value = maxi(sun_value, 1)
	_collect_target = collect_target
	sun_scale = maxf(spawn_scale, 0.01)
	scale = Vector2.ONE * sun_scale


## 开始下落：从当前 y 匀速落到 [param ground_y]（reanim 原点坐标）
##
## [param linger_seconds] = 落地后停留多久开始淡出；传 `<= 0` 就**不淡出**，一直留着等玩家点。
## 只有教程那颗这么用（`SkySunSpawner.spawn_tutorial()`）：教程流程是「等玩家收走这颗」的线性 await，
## 阳光自己淡出就等于把进度卡死 —— 原版那颗也是 750 tick 后消失，但原版进程不等它，这里必须留住。
func begin_fall(ground_y: float, linger_seconds: float = LINGER_SECONDS) -> void:
	_ground_y = ground_y
	_linger = linger_seconds
	_linger_left = _linger
	_state = State.FALLING


## 植物产阳光：从当前位置向上冒一下再落回（原版 `COIN_MOTION_FROM_PLANT`）
##
## 位置由调用方写成「阳光根节点」坐标（植物组件按 `(30, 30)` 偏移算好）。
func begin_pop() -> void:
	_ground_y = position.y + float(randi_range(POP_GROUND_MIN, POP_GROUND_MAX))
	_vel = Vector2(
		(POP_VEL_X_BASE + randf() * POP_VEL_X_RANDOM) * TICKS_PER_SECOND,
		(POP_VEL_Y_BASE - randf() * POP_VEL_Y_RANDOM) * TICKS_PER_SECOND)
	_accel_y = POP_ACCEL_PER_TICK * TICKS_PER_SECOND * TICKS_PER_SECOND
	scale = Vector2.ONE * (POP_START_SCALE * sun_scale)
	_state = State.POPPING
	_linger_left = LINGER_SECONDS
#endregion


#region 拾取判定（原版 `Coin::MouseHitTest()`）
## 这一下点击在不在阳光的判定框里（只看位置 / 状态，不看缩放）
func hit_test(at_global: Vector2) -> bool:
	## 原版只排除 `mDead || mIsBeingCollected`：淡出的那 0.15 秒仍可点（`MouseHitTest`）
	if _picked or _state in [State.COLLECTED, State.DONE]:
		return false
	var offset := at_global - global_position
	return absf(offset.x) <= HIT_HALF.x and absf(offset.y) <= HIT_HALF.y


## 宿主给的优先级策略：这一下点击该不该归阳光（空 Callable = 不设限）
##
## 原版 `Board::MouseHitTest()` 里 Coin 排在「手持物 / 铲子 / 卡槽条」之后：
## 拿着卡或铲子时 Coin 根本不进命中列表，点下去是种 / 铲；点在卡槽条上是选卡。
func set_pick_gate(gate: Callable) -> void:
	_pick_gate = gate


## 完整判定：框内 + 宿主放行（[SunPickButton] 调这个）
func accepts_click(at_global: Vector2) -> bool:
	if not hit_test(at_global):
		return false
	if _pick_gate.is_valid() and not bool(_pick_gate.call(at_global)):
		return false
	return true
#endregion


#region 取用（探针 / 调试用）
func get_value() -> int:
	return value


func get_state() -> State:
	return _state
#endregion


func _process(delta: float) -> void:
	match _state:
		State.FALLING:
			position.y = minf(position.y + FALL_SPEED * delta, _ground_y)
			if position.y >= _ground_y:
				_state = State.LANDED
				_linger_left = _linger
		State.POPPING:
			_drive_pop(delta)
		State.LANDED:
			## `_linger <= 0`（教程阳光）= 不淡出，等玩家自己点
			if _linger > 0.0:
				_linger_left -= delta
				if _linger_left <= 0.0:
					_fade_out()
		State.COLLECTED:
			_drive_collected(delta)
		_:
			pass


## 植物阳光的抛物线：竖直加速、横向撞边反弹、边长边长大
func _drive_pop(delta: float) -> void:
	_vel.y += _accel_y * delta
	position += _vel * delta
	if position.x < CENTER_OFFSET.x:
		position.x = CENTER_OFFSET.x
		_vel.x = absf(_vel.x)
	elif position.x > BOARD_WIDTH - CENTER_OFFSET.x:
		position.x = BOARD_WIDTH - CENTER_OFFSET.x
		_vel.x = -absf(_vel.x)
	var grew := minf(scale.x + POP_GROW_PER_TICK * TICKS_PER_SECOND * delta, sun_scale)
	scale = Vector2.ONE * grew
	if position.y < _ground_y:
		return
	position.y = _ground_y
	_vel = Vector2.ZERO
	_state = State.LANDED
	_linger_left = LINGER_SECONDS


## 飞向卡槽：每 tick 走掉剩余距离的 1/21（指数逼近），同时按距离缩 / 淡
##
## 原版没有固定时长：远的飞得久一点（300 px 约 0.74 秒，100 px 约 0.52 秒）。
func _drive_collected(delta: float) -> void:
	var remaining := pow(1.0 - FLY_STEP_PER_TICK, delta * TICKS_PER_SECOND)
	position = _collect_target + (position - _collect_target) * remaining
	var distance := position.distance_to(_collect_target)
	if distance < FLY_SCORE_DISTANCE:
		_finish_collect()
		return
	scale = Vector2.ONE * (clampf(distance * FLY_SCALE_PER_PX, FLY_SCALE_MIN, 1.0) * sun_scale)
	modulate.a = clampf(distance * FLY_ALPHA_PER_PX, FLY_ALPHA_MIN, 1.0)


## 被点：停下一切，飞向卡槽，到点入账
func _on_pick_button_pressed() -> void:
	_start_collect()


## 过关时自动收走（原版 `Coin::TryAutoCollectAfterLevelAward()`：一样出收集音、一样飞）
func auto_collect() -> void:
	_start_collect()


func _start_collect() -> void:
	if _picked or _state in [State.COLLECTED, State.DONE]:
		return
	## 淡出中也能被点走（原版 `Collect()` 只挡 `mDead`）：掐掉淡出、恢复不透明再飞
	if _fade_tween != null and _fade_tween.is_valid():
		_fade_tween.kill()
	_fade_tween = null
	modulate.a = 1.0
	_picked = true
	_state = State.COLLECTED
	_pick_button.disabled = true
	_play_pick_sound()
	picking.emit(value)


## 飞到卡槽：入账（交给生成方）后立刻消失（原版 `ScoreCoin()` → `Die()`，没有淡出）
func _finish_collect() -> void:
	if _state != State.COLLECTED:
		return
	_state = State.DONE
	collected.emit(value)
	queue_free()


## 超时：原版先淡 15 tick 再 `Die()`；淡化只是视觉，判定框这期间仍然有效
func _fade_out() -> void:
	if _state == State.FADING:
		return
	_state = State.FADING
	_fade_tween = create_tween()
	_fade_tween.tween_property(self, "modulate:a", 0.0, FADE_SECONDS)
	_fade_tween.finished.connect(queue_free)


## 原版 `PlayCollectSound()`：阳光走 `FOLEY_SUN`
static func _play_pick_sound() -> void:
	SoundManager.play_sfx_with_pool(AssetRegistry.get_audio(PICK_SOUND))
