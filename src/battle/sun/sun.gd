class_name Sun
extends Node2D
## 一颗阳光（天降）：原版 `Coin` 里的 `COIN_SUN` 那一支（`Lawn/Coin.cpp`）。
##
## 只负责这一颗自己的一生：
##   · **下落**：匀速（原版 `mVelY = 0.67` / tick，100 tick 每秒 → 67 px/s），落到 `mGroundY`；
##   · **停留**：落地后 `GetDisappearTime()` = 750 tick = 7.5 秒，超时淡出（`StartFade` 15 tick = 0.15 秒）；
##   · **点击**：原版 `MouseHitTest` 的点击框 = 60x60 外扩 15（这里用 90x90 的透明按钮），
##     点一下就从当前位置飞向卡槽（`UpdateCollected` 的 aDestX/aDestY = 15/0，边飞边缩到 0.5 倍），
##     到点后发 `collected(value)` 并把阳光入账交给生成方。
##
## 坐标口径：原版 `Coin` 的 `mPosX/mPosY` 是 **60x60 框的左上角**，reanim 原点在框中心
## （`SetPosition(mPosX + 30, mPosY + 30)`）。本场景的根节点就是 reanim 原点，所以外部摆位、
## 落点、入槽目标点都要加 [constant CENTER_OFFSET]。
##
## 生成走 `SkySunSpawner`（判断白天 / 场景、随机横向与落点、计时都在那边），
## 本类不自己计时生成，也不认识 `BattleManager`。

## 被收走（已飞到卡槽）时发一次：参数是这颗的价值
signal collected(value: int)

## 画在所有行实体 / 粒子之上（`Suns` 层，Dream 取 4002；行实体最高 295、粒子 4000）
const Z_INDEX := 4002
## 阳光面值（天降阳光 = 原版 `GetSunValue()` 的 `COIN_SUN` = 25）
const DEFAULT_VALUE := 25
## 原版 60x60 框中心相对左上角的偏移；根节点是 reanim 原点，所以外部摆位要加它
const CENTER_OFFSET := Vector2(30.0, 30.0)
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
## 起始缩放 0.4，每 tick 长大 0.02，长到 1.0 为止
const POP_START_SCALE := 0.4
const POP_GROW_PER_TICK := 0.02
## 落地后停留多久开始淡出（原版 `GetDisappearTime()` = 750 tick）
const LINGER_SECONDS := 7.5
## 淡出时长（原版 `StartFade()` = 15 tick）
const FADE_SECONDS := 0.15
## 被收走后飞向卡槽的时长（原版每 tick 走剩余距离的 1/21，约 0.6 秒落到判定圈）
const FLY_SECONDS := 0.6
## 飞行途中缩到多小（原版 `UpdateCollected()`：`Clamp(distance * 0.05, 0.5, 1.0)`）
const FLY_END_SCALE := 0.5
## 收走音效（原版 `FOLEY_SUN`；pak 里没有同名 ogg，Dream 同样用 `points.ogg`）
const PICK_SOUND := "res://pak/sounds/points.ogg"

## 这一颗的状态
enum State { FALLING, LANDED, COLLECTED, FADING, POPPING }

@onready var _pick_button: Button = $Button

## 面值（目前天降固定 25；小的 / 大的阳光以后由生成方传值）
var value: int = DEFAULT_VALUE
## 落地的 y（reanim 原点坐标；生成方写进 `begin_fall()`）
var _ground_y := 0.0
## 飞到哪儿（卡槽附近的 reanim 原点坐标）
var _collect_target := Vector2.ZERO
## 当前状态
var _state: State = State.FALLING
## 落地后还剩多久开始淡出
var _linger_left := LINGER_SECONDS
## 是否已经在本帧被点过（防连点 / 防重复入账）
var _picked := false
## 植物产阳光的当前速度（px/s）与竖向加速度（px/s²）
var _vel := Vector2.ZERO
var _accel_y := 0.0


func _ready() -> void:
	z_index = Z_INDEX
	_pick_button.pressed.connect(_on_pick_button_pressed)
	set_process(true)


#region 装配
## 生成方在 `add_child()` 之前调用：面值 + 卡槽目标点
func setup(sun_value: int, collect_target: Vector2) -> void:
	value = maxi(sun_value, 1)
	_collect_target = collect_target


## 开始下落：从当前 y 匀速落到 [param ground_y]（reanim 原点坐标）
func begin_fall(ground_y: float) -> void:
	_ground_y = ground_y
	_state = State.FALLING
	_linger_left = LINGER_SECONDS


## 植物产阳光：从当前位置向上冒一下再落回（原版 `COIN_MOTION_FROM_PLANT`）
##
## 位置由调用方写成「阳光根节点」坐标（植物组件按 `(30, 30)` 偏移算好）。
func begin_pop() -> void:
	_ground_y = position.y + float(randi_range(POP_GROUND_MIN, POP_GROUND_MAX))
	_vel = Vector2(
		(POP_VEL_X_BASE + randf() * POP_VEL_X_RANDOM) * TICKS_PER_SECOND,
		(POP_VEL_Y_BASE - randf() * POP_VEL_Y_RANDOM) * TICKS_PER_SECOND)
	_accel_y = POP_ACCEL_PER_TICK * TICKS_PER_SECOND * TICKS_PER_SECOND
	scale = Vector2.ONE * POP_START_SCALE
	_state = State.POPPING
	_linger_left = LINGER_SECONDS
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
				_linger_left = LINGER_SECONDS
		State.POPPING:
			_drive_pop(delta)
		State.LANDED:
			_linger_left -= delta
			if _linger_left <= 0.0:
				_fade_out()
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
	var grew := minf(scale.x + POP_GROW_PER_TICK * TICKS_PER_SECOND * delta, 1.0)
	scale = Vector2.ONE * grew
	if position.y < _ground_y:
		return
	position.y = _ground_y
	_vel = Vector2.ZERO
	_state = State.LANDED
	_linger_left = LINGER_SECONDS


## 被点：停下一切，飞向卡槽，到点入账
##
## 飞行期间不再响应点击（按钮禁用），也不再走 `_process`（状态是 COLLECTED）。
func _on_pick_button_pressed() -> void:
	if _picked or _state == State.FADING:
		return
	_picked = true
	_state = State.COLLECTED
	_pick_button.disabled = true
	_play_pick_sound()
	var fly := create_tween()
	fly.set_parallel()
	fly.tween_property(self, "position", _collect_target, FLY_SECONDS)
	fly.tween_property(self, "scale", scale * FLY_END_SCALE, FLY_SECONDS)
	fly.finished.connect(_on_fly_finished)


## 飞到卡槽：入账（交给生成方）后立刻消失（原版 `ScoreCoin()` → `Die()`，没有淡出）
func _on_fly_finished() -> void:
	collected.emit(value)
	queue_free()


## 超时：原版先淡 15 tick 再 `Die()`；这里用 tween 改 alpha，播完释放
func _fade_out() -> void:
	if _state == State.FADING:
		return
	_state = State.FADING
	_pick_button.disabled = true
	var fade := create_tween()
	fade.tween_property(self, "modulate:a", 0.0, FADE_SECONDS)
	fade.finished.connect(queue_free)


## 原版 `PlayCollectSound()`：阳光走 `FOLEY_SUN`
static func _play_pick_sound() -> void:
	SoundManager.play_sfx_with_pool(AssetRegistry.get_audio(PICK_SOUND))
