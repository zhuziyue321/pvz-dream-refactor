class_name ZombiePoolComponent
extends Node
## 僵尸的泳池进出 / 沉浮：照原版 `Zombie::CheckForPool()` / `UpdateZombiePool()` /
## `UpdateZombieSnorkel()` 的完整口径。
##
## 只做「什么时候算在水里、水里多深」，画面挂件与动画切换归宿主：
##   · `Zombie.enter_pool()` / `exit_pool()` 挂鸭子圈 + 水面波纹、藏／放影子、切泳姿；
##   · 水花声在宿主（`Zombie._play_pool_splash()`），水环 / 粒子在 `ZombiePoolSplash`；
##   · 潜水的泳姿 / 跳水 / 上浮动画仍由 `Zombie` 的动画状态机播，这里只报相位。
##
## 判定口径（原版逐字）：
##   · 普通系：`x + 75` 与 `x + 45` 两个采样点都落在水格、且 `x < 680` 才算进水；
##     出水反过来（走出水格）→ 原版 `HEIGHT_OUT_OF_POOL` 每 tick +1 抬回 0。
##   · 潜水僵尸不参与 `CheckForPool()`：从 `x > 700` 走到 `x <= 720` 跳进水里，
##     之后一直在水里；`x <= 25` 从水里爬出来（`mAltitude = -90`、`mPosX -= 15`）。
##
## 沉浮（原版 `mAltitude`，本作 `Zombie.set_visual_offset()` 取反写 `mBodyY`）：
##   普通进水 0 → -40（每 tick 1px）；出水 -40 → 0；潜水泳姿 +10、出水 -90 → 0（每 tick 2px）。
##
## 只有数据表里「能进泳池」的类型（`ZombieWaves.can_enter_pool()`）参与；
## 前院 / 屋顶关整段不做（地图不是泳池场就退场）。

## 原版 `CheckForPool()` 的右边界：`mX < 680`
const POOL_ENTER_X := 680.0
## 原版两个采样点：`mX + 75` / `mX + 45`
const SAMPLE_AHEAD_X := 75.0
const SAMPLE_NEAR_X := 45.0
## 潜水僵尸的入水窗口（原版 `mX > 700 && mX <= 720`）
const SNORKEL_ENTER_MIN_X := 700.0
const SNORKEL_ENTER_X := 720.0
## 潜水僵尸出水（原版 `mX <= 25` 往左；被策反回头是 `mX > 640` 往右）
const SNORKEL_EXIT_X := 25.0
const SNORKEL_BACKWARD_EXIT_X := 640.0
const SNORKEL_OUT_SHIFT := 15.0
## 潜水僵尸进水后固定走速（原版 `mVelX = 0.2`）
const SNORKEL_SWIM_SPEED := 0.2

## 沉浮速度：原版每 tick 1px / 2px（100 tick/s）
const SINK_DEPTH := 40.0
const SINK_SPEED := 100.0
const SNORKEL_JUMP_DEPTH := 10.0
const SNORKEL_OUT_DEPTH := 90.0
const SNORKEL_OUT_SPEED := 200.0
## 跳水动画第 83% 触发水花（原版 `ShouldTriggerTimedEvent(0.83f)`）
const SNORKEL_SPLASH_PROGRESS := 0.83

## 普通僵尸进水 / 出水的水花落点与缩放（原版 `PoolSplash()`：`mX + 23, mY + 78`、`(0.8, 0.8)`）
const SPLASH_OFFSET := Vector2(23.0, 78.0)
const POOL_SPLASH_SCALE := Vector2(0.8, 0.8)
## 潜水僵尸跳水的落点与缩放（原版 `mX - 47, mY + 73`、`OverrideScale(1.2f, 0.8f)`）
const SNORKEL_SPLASH_OFFSET := Vector2(-47.0, 73.0)
const SNORKEL_SPLASH_SCALE := Vector2(1.2, 0.8)

## 普通僵尸的竖直状态（原版 `mZombieHeight` 里与本组件有关的三个）
enum Height {
	NORMAL,
	IN_TO_POOL,
	OUT_OF_POOL,
}
## 潜水僵尸的相位（原版 `ZombiePhase` 的 SNORKEL_*）
enum SnorkelPhase {
	WALKING,
	JUMPING,
	SWIMMING,
	CLIMBING,
}

var _zombie: Zombie = null
## 地图缓存（僵尸挂在 `Lawn` 下，`Lawn` 的父节点就是 `BattleMap`）
var _map: BattleMap = null
## 本只按潜水僵尸口径跑（跳水 / 泳姿 / 出水）
var _snorkel := false
var _height: Height = Height.NORMAL
var _phase: SnorkelPhase = SnorkelPhase.WALKING
## 当前 `mAltitude`：普通 0 / -40；潜水 +10 / -90（负 = 潜在水下）
var _altitude := 0.0
## 跳水动画还剩多少秒（`play_pool_jump()` 返回的总时长）
var _jump_left := 0.0
var _jump_length := 0.0
var _jump_splashed := false
## 出生在水道行的非水生僵尸已经套上鸭子圈（原版 `LoadPlainZombieReanim()`）
var _tube_shown := false


func setup(host: Zombie) -> void:
	_zombie = host
	_snorkel = host.definition != null and host.definition.is_snorkel()


## 潜水的泳姿（原版 `PHASE_SNORKEL_WALKING_IN_POOL`）：受击框 / 伤害判定都读它
func is_swimming_phase() -> bool:
	return _snorkel and _phase == SnorkelPhase.SWIMMING


## 正在跳水（原版 `PHASE_SNORKEL_INTO_POOL`）：这一段只吃 `DAMAGES_OFF_GROUND`
func is_jump_phase() -> bool:
	return _snorkel and _phase == SnorkelPhase.JUMPING


## 潜在水里（原版 `EffectedByDamage()` 的 `submerged`）：泳姿且没在啃（啃食要上浮）
func is_submerged() -> bool:
	if not is_swimming_phase() or _zombie == null or not is_instance_valid(_zombie):
		return false
	return _zombie.is_alive() and not _zombie.is_eating()


func _process(delta: float) -> void:
	if _zombie == null or not is_instance_valid(_zombie) or not _zombie.is_alive():
		return
	## 出土 / 被碾 / 倒地时位置不受控，别在这几段改水里状态
	if _zombie.state == Zombie.State.RISE or _zombie.state == Zombie.State.MOWERED \
			or _zombie.state == Zombie.State.DIE:
		return
	var map := _resolve_map()
	if map == null or not map.is_pool_stage():
		return
	if not ZombieWaves.can_enter_pool(_zombie.id):
		return
	## 海豚骑士的进出水归 `ZombieDolphinComponent`（700~720 跳水 / 左沿出水），
	## 不能同时走普通系的 680 线，否则两套判定抢同一只
	if _zombie.definition != null and _zombie.definition.is_dolphin_rider():
		return
	## 原版 `CheckForPool()`：气球这类飞行的即便在水道行也不进水
	if _zombie.is_flying():
		return
	if not map.is_pool_row(_zombie.lane):
		## 不在水道行就不可能在水里（换行 / 模组挪行时兜底）
		if _zombie.is_in_pool():
			_zombie.exit_pool()
			_set_altitude(0.0)
		return
	if _snorkel:
		_process_snorkel(delta)
	else:
		## 原版在水道行出生时就套鸭子圈，不等走到入水线
		if not _tube_shown and not _zombie.is_in_pool():
			_tube_shown = true
			_zombie.show_pool_tube()
		_process_generic(delta)


#region 普通系：进水 / 出水
func _process_generic(delta: float) -> void:
	match _height:
		Height.IN_TO_POOL:
			_set_altitude(move_toward(_altitude, -SINK_DEPTH, SINK_SPEED * delta))
			if is_equal_approx(_altitude, -SINK_DEPTH):
				_height = Height.NORMAL
		Height.OUT_OF_POOL:
			_set_altitude(move_toward(_altitude, 0.0, SINK_SPEED * delta))
			if is_zero_approx(_altitude):
				_height = Height.NORMAL
		_:
			var x := _zombie.position.x
			var inside := x < POOL_ENTER_X \
					and _is_pool_square(x + SAMPLE_AHEAD_X) \
					and _is_pool_square(x + SAMPLE_NEAR_X)
			if inside and not _zombie.is_in_pool():
				_enter_pool()
			elif not inside and _zombie.is_in_pool():
				_exit_pool()


## 普通僵尸进水（原版 `CheckForPool()` 的 `mInPool = true` + `HEIGHT_IN_TO_POOL`）
func _enter_pool() -> void:
	_height = Height.IN_TO_POOL
	_zombie.enter_pool()
	ZombiePoolSplash.spawn(_zombie, SPLASH_OFFSET, POOL_SPLASH_SCALE, ZombiePoolSplash.Burst.FULL)


## 普通僵尸出水（原版 `HEIGHT_OUT_OF_POOL`）：先演水花 / 换回走路，再每帧抬回水面
func _exit_pool() -> void:
	_height = Height.OUT_OF_POOL
	_zombie.exit_pool()
	ZombiePoolSplash.spawn(_zombie, SPLASH_OFFSET, POOL_SPLASH_SCALE, ZombiePoolSplash.Burst.FULL)
#endregion


#region 潜水僵尸
func _process_snorkel(delta: float) -> void:
	match _phase:
		SnorkelPhase.WALKING:
			## 原版只在「朝左走、没在啃」时跳（被策反回头不跳，直接走回右沿）
			if _zombie.is_mind_controlled() or _zombie.is_eating():
				return
			var x := _zombie.position.x
			if x > SNORKEL_ENTER_MIN_X and x <= SNORKEL_ENTER_X:
				_start_jump()
		SnorkelPhase.JUMPING:
			_advance_jump(delta)
		SnorkelPhase.SWIMMING:
			_process_swimming()
		SnorkelPhase.CLIMBING:
			_set_altitude(move_toward(_altitude, 0.0, SNORKEL_OUT_SPEED * delta))
			if is_zero_approx(_altitude):
				_phase = SnorkelPhase.WALKING
				## 原版 `PickRandomSpeed()` 在切回陆地相位时重抽 0.66~0.68（水里固定 0.2，上岸要还原）
				if _zombie.walk != null:
					_zombie.walk.roll_default_speed()


## 起跳（原版 `PHASE_SNORKEL_INTO_POOL`）：播 `jumpinpool`，速度当场固定 0.2
func _start_jump() -> void:
	_phase = SnorkelPhase.JUMPING
	_jump_splashed = false
	if _zombie.walk != null:
		_zombie.walk.set_speed(SNORKEL_SWIM_SPEED)
	_jump_length = _zombie.play_pool_jump()
	_jump_left = _jump_length
	if _jump_length <= 0.0:
		_enter_swim()


## 跳水过程：按动画进度线性抬高；83% 那一拍撒水花和音效
func _advance_jump(delta: float) -> void:
	_jump_left = maxf(_jump_left - delta, 0.0)
	var progress := 1.0 - _jump_left / maxf(_jump_length, 0.001)
	_set_altitude(lerpf(0.0, SNORKEL_JUMP_DEPTH, progress))
	if not _jump_splashed and progress >= SNORKEL_SPLASH_PROGRESS:
		_jump_splashed = true
		_play_jump_splash()
	if _jump_left <= 0.0:
		_enter_swim()


## 跳水水花：原版 `mX - 47, mY + 73` + `PARTICLE_PLANTING_POOL` + 入水声（没有水面碎花）
func _play_jump_splash() -> void:
	ZombiePoolSplash.spawn(_zombie, SNORKEL_SPLASH_OFFSET, SNORKEL_SPLASH_SCALE,
			ZombiePoolSplash.Burst.JUMP)
	var stream := AssetRegistry.get_audio(Zombie.WATER_ENTER_SOUND)
	if stream != null:
		SoundManager.play_sfx_with_pool(stream)


## 入水完成（原版 `PHASE_SNORKEL_WALKING_IN_POOL`）：`mInPool = true`、切泳姿、速度固定 0.2
func _enter_swim() -> void:
	_phase = SnorkelPhase.SWIMMING
	_height = Height.NORMAL
	_altitude = SNORKEL_JUMP_DEPTH
	_set_altitude(_altitude)
	_zombie.enter_pool(false)
	_zombie.set_swimming(true)
	if _zombie.walk != null:
		_zombie.walk.set_speed(SNORKEL_SWIM_SPEED)
	_zombie.play_walk(0.0)


## 泳姿：没头立刻淹死（原版 1800）；走到左沿 / 被策反走回右沿就爬上岸
func _process_swimming() -> void:
	if not _zombie.has_head():
		_zombie.take_body_damage(1800)
		return
	var x := _zombie.position.x
	if _zombie.facing < 0 and x <= SNORKEL_EXIT_X:
		_start_climb(-SNORKEL_OUT_SHIFT)
	elif _zombie.facing > 0 and x > SNORKEL_BACKWARD_EXIT_X:
		_start_climb(SNORKEL_OUT_SHIFT)


## 出水（原版 `PHASE_SNORKEL_WALKING` + `HEIGHT_OUT_OF_POOL`）：先沉到 -90、往岸边挪 15px
func _start_climb(shift: float) -> void:
	_phase = SnorkelPhase.CLIMBING
	_zombie.position.x += shift
	_zombie.set_swimming(false)
	_zombie.play_walk(0.0)
	_zombie.exit_pool()
	_altitude = -SNORKEL_OUT_DEPTH
	_set_altitude(_altitude)
	ZombiePoolSplash.spawn(_zombie, SPLASH_OFFSET, POOL_SPLASH_SCALE, ZombiePoolSplash.Burst.FULL)
#endregion


#region 内部
## 写 `mAltitude`（正 = 潜在水下，画面上移；负 = 沉下去），并把画面 / 碰撞框一起挪
func _set_altitude(value: float) -> void:
	_altitude = value
	if _zombie != null and is_instance_valid(_zombie):
		_zombie.set_visual_offset(-value)


## 从僵尸的父层（`Lawn`）往上取地图；取不到就每帧重试（入树顺序不保证）
func _resolve_map() -> BattleMap:
	if _map != null and is_instance_valid(_map):
		return _map
	var lawn := _zombie.get_parent()
	_map = lawn.get_parent() as BattleMap if lawn != null else null
	return _map


## 某个 x 是不是落在本行的水格里（原版 `IsPoolSquare(PixelToGridX(x))`）
##
## 直接按列宽反推列号，不走 `BattleMap.get_cell_at()`：那个要逐格判矩形，
## 每只僵尸每帧两个点会把 54 格全扫一遍。
func _is_pool_square(x: float) -> bool:
	if _map == null or _map.cell_width <= 0.0:
		return false
	var col := int(floor((x - BattleMap.LAWN_XMIN) / _map.cell_width))
	if col < 0 or col >= BattleMap.COLUMNS:
		return false
	return _map.is_pool_cell(col, _zombie.lane)
#endregion
