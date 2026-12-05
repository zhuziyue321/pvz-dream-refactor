class_name LawnMower
extends Node2D
## 一行的小推车（原版 `Lawn/LawnMower.cpp`）。
##
## 三条状态：从屏幕外滚进来 → 待命 → 被僵尸触发后向右冲，碾掉这一行碰到的僵尸。
## 每一行有一辆，用掉之后这一行再进僵尸就判负（原版 `ZombiesWon()` 口径），
## 判负仍由 `BattleManager` 统一做，本类只在被触发时把「这行已经用掉了」告诉它。
##
## 触发口径照原版 `LawnMower::Update()`：待命时也每帧扫 `GetLawnMowerAttackRect()`
## （`Rect(mPosX, mPosY, 50, 80)`）与僵尸框重叠；僵尸走到 `BOARD_EDGE` 的进屋回调
## 只作为兜底（车已冲出去 / 判定慢了一帧时仍要把那只碾掉）。
## 被碾的僵尸走 `Zombie.mow_down()`（本体 transform 近似原版 `LawnMoweredZombie`），
## 不再是瞬间 `die()`；差异记在 `docs/模块/关卡1-1.md`。

## 触发（传入行号；宿主据此标记该行推车已用）
signal triggered(lane: int)
## 冲出棋盘（这一行彻底没有推车了）
signal finished(lane: int)

enum State { ROLLING_IN, READY, TRIGGERED, DONE }

## 待命 x（原版滚进来到 `mPosX = -21`，reanim 原点再按贴图偏移画）
const STAND_X := -21.0
## 出场起点（原版 `mPosX = -160`）
const OFFSCREEN_X := -160.0
## 出场时长（原版 `mRollingInCounter` 0→100 tick = 1 秒）
const ROLL_IN_SECONDS := 1.0
## 冲刺速度（原版 `aSpeed = 3.33` / tick = 333 px/s）
const MOW_SPEED := 333.0
## 碾到僵尸后的减速下限（原版 chomp 曲线末端 `1.0` / tick = 100 px/s）
const CHOPPED_SPEED := 100.0
## 碾到僵尸后的减速帧数（原版 `mChompCounter = 50`）
const CHOMP_COUNTER := 50
## 车头攻击框（原版 `GetLawnMowerAttackRect()`）
const ATTACK_SIZE := Vector2(50.0, 80.0)
## 冲出棋盘的 x：原版 `WIDE_BOARD_WIDTH - WIDESCREEN_OFFSETX = 1040`，
## 本作棋盘层只有 800 宽、16:9 视口右沿在板坐标 ≈933，取 940 免得早退场
const EXIT_X := 940.0

## 本车负责的行
var lane: int = 0
## 当前状态
var state: State = State.ROLLING_IN
## 本场管理器（碾僵尸 / 通知用）
var manager: BattleManager = null

var _wheel_angle := 0.0
var _mowed: Dictionary = {}
var _chomp_counter := 0

@onready var _body: Sprite2D = $Body
@onready var _engine: Sprite2D = $Engine
@onready var _back_wheel: Sprite2D = $BackWheel
@onready var _front_wheel: Sprite2D = $FrontWheel


func _ready() -> void:
	## 压在同一行的僵尸(30)之上、子弹(45)之下（Dream：`lane * 50 + 40`）
	z_index = lane * Entity.Z_INDEX_STEP + 40
	_body.texture = AssetRegistry.get_texture("res://pak/reanim/LawnMower_body.png")
	_body.scale = Vector2(0.85, 0.85)
	_engine.texture = AssetRegistry.get_texture("res://pak/reanim/LawnMower_engine.png")
	_engine.position = Vector2(-26.0, -18.0)
	_back_wheel.texture = AssetRegistry.get_texture("res://pak/reanim/LawnMower_wheel1.png")
	_back_wheel.scale = Vector2(0.8, 0.8)
	_back_wheel.position = Vector2(-18.0, 18.0)
	_front_wheel.texture = AssetRegistry.get_texture("res://pak/reanim/LawnMower_wheel2.png")
	_front_wheel.scale = Vector2(0.8, 0.8)
	_front_wheel.position = Vector2(28.0, 18.0)
	position.x = OFFSCREEN_X


func _process(delta: float) -> void:
	if manager == null:
		return
	match state:
		State.READY:
			## 原版 READY 时也扫攻击框；埋在房子边上的僵尸还没走到 BOARD_EDGE 就会被碾
			_mow_in_lane()
		State.TRIGGERED:
			var speed := MOW_SPEED
			if _chomp_counter > 0:
				## 原版走 `TodAnimateCurve(... CURVE_BOUNCE_SLOW_MIDDLE)`，这里线性近似
				speed = lerpf(CHOPPED_SPEED, MOW_SPEED,
					float(_chomp_counter) / float(CHOMP_COUNTER))
				_chomp_counter -= 1
			position.x += speed * delta
			_wheel_angle += speed * delta * 0.08
			_back_wheel.rotation = _wheel_angle
			_front_wheel.rotation = _wheel_angle
			_mow_in_lane()
			var map := manager.get_map()
			var in_pool := map != null and map.is_pool_row(lane)
			## 原版 LAWNMOWER_LAWN 冲上水道会在 x>50 时溅水自毁（没买泳池清洁车）
			if position.x >= EXIT_X or (in_pool and position.x > 50.0):
				_finish()


func _finish() -> void:
	state = State.DONE
	visible = false
	finished.emit(lane)
	set_process(false)


#region 装配 / 入场
## 交给本场管理器，按行的 y 摆好；车先在屏幕外等 `play_intro()`
func setup(battle_manager: BattleManager, row: int, y: float) -> void:
	manager = battle_manager
	lane = row
	position = Vector2(OFFSCREEN_X, y)
	state = State.ROLLING_IN
	set_process(true)


## 从屏幕外滚到待命位（原版 `MOWER_ROLLING_IN` 的 100 tick 缓动）
func play_intro(delay: float = 0.0) -> void:
	if state != State.ROLLING_IN:
		return
	var tween := create_tween()
	tween.tween_interval(delay)
	tween.tween_property(self, "position:x", STAND_X, ROLL_IN_SECONDS) \
		.set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_QUAD)
	tween.tween_callback(_on_rolled_in)


## 续玩快照直接落位：车已经在这一局里待命过，不再重播 1 秒入场
func snap_to_ready() -> void:
	position.x = STAND_X
	state = State.READY
	set_process(true)


func _on_rolled_in() -> void:
	if state == State.ROLLING_IN:
		state = State.READY
#endregion


#region 触发 / 碾僵尸
## 这一行还能不能救（进屋判定用它）
func can_save() -> bool:
	return state == State.READY or state == State.ROLLING_IN


## 被触发：开始向右冲，并立刻碾掉撞上来的那只
func trigger() -> bool:
	if not can_save():
		return false
	_begin_trigger()
	_mow_in_lane()
	return true


func _begin_trigger() -> void:
	state = State.TRIGGERED
	triggered.emit(lane)
	## 原版 `StartMower()` 同时播 FOLEY_LAWNMOWER；pak 里是 lawnmower.ogg
	var stream := AssetRegistry.get_audio("res://pak/sounds/lawnmower.ogg")
	if stream != null:
		SoundManager.play_sfx_with_pool(stream)
	set_process(true)


## 扫这一行、车头攻击框碰到的僵尸（原版 `Update()` 里逐帧扫 `GetLawnMowerAttackRect()`）
func _mow_in_lane() -> void:
	if manager == null:
		return
	var attack := Rect2(position.x, position.y, ATTACK_SIZE.x, ATTACK_SIZE.y)
	for zombie: Zombie in manager.get_zombies():
		if not is_instance_valid(zombie) or not zombie.is_alive() or zombie.is_boss():
			continue
		if zombie.lane != lane or _mowed.has(zombie.get_instance_id()):
			continue
		if not _hits(zombie, attack):
			continue
		## 原版 `MowZombie()` 在 READY 状态会先 `StartMower()` 再碾
		if state == State.READY:
			_begin_trigger()
		mow_zombie(zombie)


## 攻击框与僵尸框相交（原版 `GetRectOverlap(...) > 0`）
func _hits(zombie: Zombie, attack: Rect2) -> bool:
	var rect := zombie.get_zombie_rect()
	var overlap_x := mini(attack.position.x + attack.size.x, rect.position.x + rect.size.x) \
			- maxf(attack.position.x, rect.position.x)
	var overlap_y := mini(attack.position.y + attack.size.y, rect.position.y + rect.size.y) \
			- maxf(attack.position.y, rect.position.y)
	return overlap_x > 0.0 and overlap_y > 0.0


## 碾掉一只僵尸（进屋兜底也走这里，绕过攻击框直接结算）
func mow_zombie(zombie: Zombie) -> void:
	if zombie == null or not is_instance_valid(zombie) or not zombie.is_alive():
		return
	if zombie.is_boss():
		return
	var key := zombie.get_instance_id()
	if _mowed.has(key):
		return
	_mowed[key] = true
	zombie.mow_down()
	_chomp_counter = CHOMP_COUNTER
#endregion
