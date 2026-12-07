class_name ZombieDolphinComponent
extends Node
## 海豚骑士：照原版 `Zombie::UpdateZombieDolphinRider()` 的五段相位。
##
##   · WALKING：带着海豚在草地上走（`walkdolphin`），攻击框 `(30,0,30,115)`；
##     `700 < x <= 720` 且在水道行 → 跳水（`jumpinpool`，16fps），0.56 处撒水花；
##   · ENTERING：跳完 `x -= 70`、进水、骑上海豚（`ride` 循环），攻击框 `(-29,0,70,115)`；
##   · RIDING：一路忽略植物；`x <= 10` 就从左沿出水（回到带海豚走路）；
##     否则碰到第一株植物 → 海豚跃起（`dolphinjump`，10fps）；
##   · JUMPING：腾空 1.2 秒（`DOLPHIN_JUMP_TIME = 120` tick），0.3 处撞高坚果就停下，
##     0.49 处落水撒花、速度归零；播完 `x -= 94` 落回水里（`walk`），攻击框收回草地值；
##   · IN_POOL：在水里走到左沿 → 出水（`walk`，不带海豚）。
##
## 不在这里做：出水时 `mAltitude = -40` 的躯体下沉（本作只切走路，不补这段插值）、
## 被缠绕水草抓住时的 `IsTangleKelpTarget()` 冻结（由水草组件直接拖走），
## 差异见 `docs/模块/关卡3-6~3-9.md` §4。

## 原版 `mX > 700 && mX <= 720` 的入水窗口
const ENTER_MIN_X := 700.0
const ENTER_X := 720.0
## 原版出水线（`mX <= 10`）
const EXIT_X := 10.0
## 入水后整体往前挪 70（原版 `mPosX -= 70`）
const ENTER_SHIFT := 70.0
## 海豚跃完整体往前挪 94（原版 `mPosX -= 94`）
const JUMP_SHIFT := 94.0
## 原版 `DOLPHIN_JUMP_TIME = 120` tick = 1.2 秒
const JUMP_SECONDS := 1.2
## 腾空高度 10px（原版 `TodAnimateCurveFloat(..., 0, 10, LINEAR)`）
const JUMP_ALTITUDE := 10.0
## 撞高坚果后回弹的高度（原版 `mAltitude = 30`）
const BLOCK_ALTITUDE := 30.0
## 跳跃动画里的两个定时点：0.3 判高坚果、0.49 落水
const BLOCK_PROGRESS := 0.3
const SPLASH_PROGRESS := 0.49
## 入水动画的定时点：0.56 撒水花（原版 `ShouldTriggerTimedEvent(0.56f)`）
const ENTER_SPLASH_PROGRESS := 0.56
## 起跳 / 落水时 `mVelX` 归零（原版 `mVelX = 0.0f`）；跃起瞬间是 0.5
const JUMP_SPEED := 0.5
## 原版 `PickRandomSpeed()` 的 `PHASE_DOLPHIN_*_IN_POOL` 分支：水里固定 0.3
const IN_POOL_SPEED := 0.3
## 水花落点与缩放（原版三处 `AddReanimation` 的坐标 / `OverrideScale(1.2f, 0.8f)`）
const ENTER_SPLASH_OFFSET := Vector2(-83.0, 73.0)
const JUMP_SPLASH_OFFSET := Vector2(-63.0, 73.0)
const POOL_SPLASH_SCALE := Vector2(1.2, 0.8)
## 高坚果 / 巨型坚果：海豚跃不过去（原版 `SEED_TALLNUT` / `SEED_CACTUS_HIGH`）
const BLOCKER_IDS: Array[StringName] = [&"pvz:tall_nut", &"pvz:giant_wall_nut"]
## 同行植物判定：与啃食同一个「横向重叠 ≥ 20」口径
const MIN_OVERLAP := 20.0
## 音效
const DOLPHIN_JUMP_FOLEY := "res://pak/sounds/dolphin_before_jumping.ogg"
const BONK_FOLEY := "res://pak/sounds/bonk.ogg"

## 原版 `ZombiePhase` 的海豚段
enum Phase {
	WALKING,
	ENTERING,
	RIDING,
	JUMPING,
	IN_POOL,
	WALKING_WITHOUT_DOLPHIN,
}

## 四个攻击框（原版按相位改 `mZombieAttackRect`）
const ATTACK_WALK := Rect2(30.0, 0.0, 30.0, 115.0)
const ATTACK_RIDE := Rect2(-29.0, 0.0, 70.0, 115.0)
const ATTACK_JUMP := Rect2(50.0, 0.0, 20.0, 115.0)

var _zombie: Zombie = null
var _map: BattleMap = null
var _phase: Phase = Phase.WALKING
## 跳水 / 跃起动画剩余秒数与总时长
var _anim_left := 0.0
var _anim_length := 0.0
## 这一段的定时点是否已经播过
var _splashed := false
var _block_checked := false


func setup(host: Zombie) -> void:
	_zombie = host
	if host.definition == null or not host.definition.is_dolphin_rider():
		set_process(false)


## 当前该播哪支走路动画（草地带海豚 / 骑海豚 / 落水后普通走）
func get_walk_role() -> StringName:
	match _phase:
		Phase.WALKING:
			return ZombieDef.ROLE_WALK_DOLPHIN
		Phase.RIDING:
			return ZombieDef.ROLE_RIDE
		Phase.IN_POOL:
			return ZombieDef.ROLE_WALK
		Phase.WALKING_WITHOUT_DOLPHIN:
			return ZombieDef.ROLE_WALK
		_:
			return &""


## 当前攻击框（相对僵尸原点，宿主 `get_attack_rect()` 来取）
##
## 跃起段宿主统一给 `(-40,0,100,115)`（原版 `GetZombieAttackRect()` 的腾空口径），
## 这里的 `ATTACK_JUMP` 只作为组件内部备用值。
func get_attack_rect() -> Rect2:
	match _phase:
		Phase.RIDING:
			return ATTACK_RIDE
		Phase.JUMPING:
			return ATTACK_JUMP
		_:
			return ATTACK_WALK


## 是否正在跃起（原版 `PHASE_DOLPHIN_JUMPING`）：宿主的攻击框在这一段换成腾空宽框
func is_jumping() -> bool:
	return _phase == Phase.JUMPING


func _process(delta: float) -> void:
	if _zombie == null or not is_instance_valid(_zombie) or not _zombie.is_alive():
		return
	if _zombie.state == Zombie.State.DIE or _zombie.state == Zombie.State.MOWERED:
		return
	var map := _resolve_map()
	if map == null or not map.is_pool_stage() or not map.is_pool_row(_zombie.lane):
		return
	match _phase:
		Phase.WALKING:
			_process_walking()
		Phase.ENTERING:
			_advance_anim(delta, true)
		Phase.RIDING:
			_process_riding()
		Phase.JUMPING:
			_advance_anim(delta, false)
		Phase.IN_POOL:
			_process_in_pool()
		Phase.WALKING_WITHOUT_DOLPHIN:
			pass


## 草地：走到入水窗口就跳（被策反 / 正在啃时不跳，原版 `!aBackwards` 的朝左口径）
func _process_walking() -> void:
	if _zombie.is_mind_controlled() or _zombie.is_eating():
		return
	var x := _zombie.position.x
	if x <= ENTER_MIN_X or x > ENTER_X:
		return
	_phase = Phase.ENTERING
	_splashed = false
	_anim_length = _zombie.play_pool_jump()
	_anim_left = _anim_length
	## 原版入水这一段不改 `mVelX`（跳完在水里用 AnimSpeed 自己的值）
	if _anim_length <= 0.0:
		_finish_enter()


## 骑海豚：左沿出水，或者撞上第一株植物就跃过去
func _process_riding() -> void:
	if _zombie.position.x <= EXIT_X:
		_exit_pool()
		return
	if not _zombie.has_head():
		return
	var plant := _find_target()
	if plant == null:
		return
	_play_foley(DOLPHIN_JUMP_FOLEY)
	_play_foley(Zombie.WATER_EXIT_SOUND)
	if _zombie.walk != null:
		_zombie.walk.set_speed(JUMP_SPEED)
	_phase = Phase.JUMPING
	_block_checked = false
	_splashed = false
	_anim_length = _zombie.play_dolphin_jump()
	_anim_left = JUMP_SECONDS
	if _anim_length <= 0.0:
		_finish_jump()


## 水里走到左沿 → 出水：摘波纹、换 `walk`、重抽走速（原版 `PHASE_DOLPHIN_WALKING_WITHOUT_DOLPHIN`）
func _process_in_pool() -> void:
	if _zombie.facing < 0 and _zombie.position.x <= EXIT_X:
		_exit_pool()


## 出水：原版 `mAltitude = -40` 的躯体下沉本作不补，直接换回草地姿态
func _exit_pool() -> void:
	_phase = Phase.WALKING_WITHOUT_DOLPHIN
	_zombie.set_eat_blocked(false)
	_zombie.set_visual_offset(0.0)
	_zombie.exit_pool(false)
	_zombie.play_walk(0.0)
	if _zombie.walk != null:
		_zombie.walk.roll_default_speed()


## 跳水 / 跃起的推进：按动画进度抬降画面，并在定时点撒水花 / 判高坚果
func _advance_anim(delta: float, entering: bool) -> void:
	_anim_left = maxf(_anim_left - delta, 0.0)
	var progress := 1.0 - _anim_left / maxf(_anim_length, 0.001)
	if entering:
		_zombie.set_visual_offset(lerpf(0.0, JUMP_ALTITUDE, clampf(progress, 0.0, 1.0)))
		if not _splashed and progress >= ENTER_SPLASH_PROGRESS:
			_splashed = true
			_play_splash(ENTER_SPLASH_OFFSET)
			_play_foley(Zombie.WATER_ENTER_SOUND)
		if _anim_left <= 0.0:
			_finish_enter()
		return
	_zombie.set_visual_offset(-JUMP_ALTITUDE * clampf(progress, 0.0, 1.0))
	if not _block_checked and progress >= BLOCK_PROGRESS:
		_block_checked = true
		var blocker := _find_target()
		if blocker != null and BLOCKER_IDS.has(blocker.id):
			_land_on_blocker(blocker)
			return
	if not _splashed and progress >= SPLASH_PROGRESS:
		_splashed = true
		_play_splash(JUMP_SPLASH_OFFSET)
		_play_foley(Zombie.WATER_ENTER_SOUND)
		if _zombie.walk != null:
			_zombie.walk.set_speed(0.01)
	if _anim_left <= 0.0:
		_finish_jump()


## 跳水完成：前挪 70、进水、骑上海豚（原版 `mPosX -= 70` + `PHASE_DOLPHIN_RIDING`）
func _finish_enter() -> void:
	_phase = Phase.RIDING
	_zombie.position.x -= ENTER_SHIFT
	_zombie.set_visual_offset(0.0)
	_zombie.enter_pool(false)
	## 原版水里这一段 `mVelX = 0.3`（`PickRandomSpeed()` 的 `..._IN_POOL` 分支）
	if _zombie.walk != null:
		_zombie.walk.set_speed(IN_POOL_SPEED)
	## 骑海豚这一段不吃植物：撞到第一株就跃过去（原版这一相位不跑 `CheckIfPreyCaught()`）
	_zombie.set_eat_blocked(true)
	_zombie.play_walk(0.0)


## 跃起完成：前挪 94、落水、换回水里走（原版 `mPosX -= 94` + `PHASE_DOLPHIN_WALKING_IN_POOL`）
func _finish_jump() -> void:
	_phase = Phase.IN_POOL
	_zombie.position.x -= JUMP_SHIFT
	_zombie.set_visual_offset(0.0)
	_zombie.set_eat_blocked(false)
	if _zombie.walk != null:
		_zombie.walk.set_speed(IN_POOL_SPEED)
	_zombie.play_walk(0.0)


## 撞高坚果：原地落到坚果前，不再往前跃（原版 `mPosX = aPlant->mX + 25`、`mAltitude = 30`）
func _land_on_blocker(plant: Plant) -> void:
	_phase = Phase.IN_POOL
	_zombie.position.x = plant.position.x + 25.0
	_play_foley(BONK_FOLEY)
	ZombieParticles.tall_nut_block(_zombie,
			plant.position + Vector2(60.0, -20.0))
	_zombie.set_visual_offset(-BLOCK_ALTITUDE)
	_zombie.set_eat_blocked(false)
	_zombie.play_walk(0.0)


func _play_splash(offset: Vector2) -> void:
	ZombiePoolSplash.spawn(_zombie, offset, POOL_SPLASH_SCALE, ZombiePoolSplash.Burst.FULL)


func _play_foley(path: String) -> void:
	var stream := AssetRegistry.get_audio(path)
	if stream != null:
		SoundManager.play_sfx_with_pool(stream)


## 找同行、与当前攻击框横向重叠 ≥ 20 的植物（与啃食 / 撑杆跳同一口径）
func _find_target() -> Plant:
	var parent := _zombie.get_parent()
	if parent == null:
		return null
	var rect := Rect2(_zombie.position + get_attack_rect().position, get_attack_rect().size)
	for child: Node in parent.get_children():
		var plant := child as Plant
		if plant == null or not plant.is_alive() or plant.lane != _zombie.lane:
			continue
		if not plant.can_be_eaten():
			continue
		if _rect_overlap(rect, plant.get_collision_rect()) >= MIN_OVERLAP:
			return plant
	return null


func _rect_overlap(a: Rect2, b: Rect2) -> float:
	return minf(a.position.x + a.size.x, b.position.x + b.size.x) \
			- maxf(a.position.x, b.position.x)


func _resolve_map() -> BattleMap:
	if _map != null and is_instance_valid(_map):
		return _map
	var lawn := _zombie.get_parent()
	_map = lawn.get_parent() as BattleMap if lawn != null else null
	return _map
