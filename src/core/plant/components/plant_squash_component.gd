class_name PlantSquashComponent
extends PlantBehaviorComponent
## 窝瓜：照原版 `Plant::UpdateSquash()` + `DoSquashDamage()`。
##
## 节奏（原版 tick，100 tick/s）：
##   · `NOTREADY`：`FindSquashTarget()` 找到身边（攻击框 ±70，啃食中的 ±110）的僵尸 →
##     朝它 `anim_lookleft/right`（24 fps）+ `FOLEY_SQUASH_HMM`，`mStateCountdown = 80`；
##   · `LOOK` 80 tick → `anim_jumpup`（24 fps），`PRE_LAUNCH` 30 tick；
##   · `PRE_LAUNCH` 到点重算目标朝前 30 tick 的落点 → `RISING` 50 tick：
##     x 从原格 ease-in-out 挪到目标、y 抬到落点上方 120；
##   · `FALLING` 10 tick：y 砸到落点，倒计时 5 时 `DoSquashDamage()`（1800，
##     `HITS_SHIELD_AND_BODY`），落水格直接消失（水花）；
##   · 落地：`ShakeBoard(1, 4)` + `FOLEY_THUMP` + `PARTICLE_DUST_SQUASH`，撑 100 tick 再 `Die()`。
##
## 攻击框：原版 `GetPlantAttackRect` 的窝瓜分支 = `Rect(mX + 20, mY, 45, 80)`；
## 找目标时以自身中心重建（`midX ± 22.5`），落点再按 `ZombieTargetLeadX()` 取僵尸原点。

## 原版 `STATE_SQUASH_LOOK` 的 `mStateCountdown`
const LOOK_TICKS := 80
## `STATE_SQUASH_PRE_LAUNCH`
const PRE_LAUNCH_TICKS := 30
## `STATE_SQUASH_RISING`
const RISING_TICKS := 50
## `STATE_SQUASH_FALLING`
const FALLING_TICKS := 10
## `STATE_SQUASH_DONE_FALLING`
const DONE_TICKS := 100
## 起跳高度（原版 `aDestY - 120`）
const JUMP_HEIGHT := 120.0
## 落点相对格子上沿的偏移（原版 `GridToPixelY(...) + 8`）
const LAND_Y_OFFSET := 8.0
## 伤害（原版 `TakeDamage(1800, ...)`）
const DAMAGE := 1800
## 伤害范围位（原版 `GetDamageRangeFlags()` 的窝瓜分支 = GROUND | SUBMERGED | DOG = 13）；
## 数据表 `params.damage_flags` 优先
const DAMAGE_FLAGS := 13
## 攻击框（原版 `Rect(mX + 20, mY, mWidth - 35, mHeight)`）
const ATTACK_LEFT := 20.0
const ATTACK_WIDTH := 45.0
## 找目标时允许的负重叠（原版：啃食中 110，其余 70）
const TARGET_SLACK_EATING := 110.0
const TARGET_SLACK := 70.0
## 原版 `anim_lookleft/right` / `anim_jumpup` 24 fps、`anim_jumpdown` 60 fps
const LOOK_FPS := 24.0
const JUMP_UP_FPS := 24.0
const JUMP_DOWN_FPS := 60.0
const REANIM_FPS := 12.0
const HMM_SOUNDS: Array[String] = [
	"res://pak/sounds/squash_hmm.ogg",
	"res://pak/sounds/squash_hmm2.ogg",
]
## 原版 `FOLEY_THUMP`（pak 里没有 thump.ogg，用巨人的落地声）
const THUMP_SOUND := "res://pak/sounds/gargantuar_thump.ogg"
## 原版 `FOLEY_SPLAT`（落水）
const SPLAT_SOUND := "res://pak/sounds/splat.ogg"
## `Dust_Squash.xml`：一撮横向铺开的土尘
const DUST_SQUASH := {
	"texture": "res://pak/particles/Dust_Squash.png",
	"count_min": 8,
	"count_max": 12,
	"duration": 30.0,
	"system_duration": 35,
	"radius_min": 20.0,
	"radius_max": 45.0,
	"scale_start_min": 0.4,
	"scale_start_max": 0.7,
	"scale_min": 0.9,
	"scale_max": 1.2,
	"speed_min": 60.0,
	"speed_max": 140.0,
	"angle_min": 0.0,
	"angle_max": 360.0,
	"friction_x": 0.08,
	"friction_y": 0.08,
	"alpha_track": [[0.7, 0.0, "linear"], [0.0, 1.0]],
}

enum SquashState { READY, LOOK, PRE_LAUNCH, RISING, FALLING, DONE }

var _state := SquashState.READY
var _countdown := 0.0
var _target: Zombie = null
var _target_x := 0.0
var _start := Vector2.ZERO
var _dest := Vector2.ZERO
var _squashed := false
var _rng := RandomNumberGenerator.new()


func setup(host: Plant, def: PlantDef) -> void:
	super.setup(host, def)
	_rng.randomize()


## 还站在地上等目标（原版 `mState == STATE_NOTREADY`）；起来之后碾压免疫
func is_ready() -> bool:
	return _state == SquashState.READY


func _process(delta: float) -> void:
	if not is_active():
		return
	match _state:
		SquashState.READY:
			_acquire_target()
		SquashState.LOOK:
			_countdown -= delta * TICKS_PER_SECOND
			if _countdown <= 0.0:
				_start_pre_launch()
		SquashState.PRE_LAUNCH:
			_countdown -= delta * TICKS_PER_SECOND
			if _countdown <= 0.0:
				_start_rising()
		SquashState.RISING:
			_countdown -= delta * TICKS_PER_SECOND
			_update_rising()
			if _countdown <= 0.0:
				_start_falling()
		SquashState.FALLING:
			_countdown -= delta * TICKS_PER_SECOND
			_update_falling()
			if _countdown <= float(FALLING_TICKS - 5):
				_squash_damage()
			if _countdown <= 0.0:
				_land()
		SquashState.DONE:
			_countdown -= delta * TICKS_PER_SECOND
			if _countdown <= 0.0:
				plant.die()


#region 内部
## 找身边最近的僵尸（原版 `FindSquashTarget()`）
func _acquire_target() -> void:
	var zombie := _find_target()
	if zombie == null:
		return
	_target = zombie
	## 原版 `mTargetX = aZombie->ZombieTargetLeadX(0.0f) - mWidth / 2`：植物中心对准僵尸
	_target_x = _lead_x(zombie, 0.0) - Plant.COLLISION_SIZE.x * 0.5
	_state = SquashState.LOOK
	_countdown = float(LOOK_TICKS)
	SoundManager.play_foley(AssetRegistry.get_audio(
			HMM_SOUNDS[_rng.randi_range(0, HMM_SOUNDS.size() - 1)]))
	play_action(&"lookleft" if _target_x < plant.position.x else &"lookright",
			false, LOOK_FPS / REANIM_FPS, Plant.SHORT_BLEND_SECONDS)


func _find_target() -> Zombie:
	var mid_x := plant.position.x + Plant.COLLISION_SIZE.x * 0.5
	var rect := Rect2(Vector2(mid_x - ATTACK_WIDTH * 0.5, plant.position.y),
			Vector2(ATTACK_WIDTH, Plant.COLLISION_SIZE.y))
	var best: Zombie = null
	var best_distance := INF
	for zombie in get_zombies():
		if (zombie.lane != plant.lane and not zombie.is_boss()) or not zombie.has_head():
			continue
		if not zombie.effected_by_damage(_damage_flags()):
			continue
		var slack := TARGET_SLACK_EATING if zombie.is_eating() else TARGET_SLACK
		var distance := -rect_overlap(rect, zombie.get_zombie_rect())
		if distance > slack:
			continue
		if distance < best_distance:
			best_distance = distance
			best = zombie
	return best


## 本次伤害的范围位：数据表 `params.damage_flags` 优先，没写用窝瓜原版 13
func _damage_flags() -> int:
	return int(param(&"damage_flags", DAMAGE_FLAGS))


## 抬手：`anim_jumpup`，再等 30 tick 重新算落点
func _start_pre_launch() -> void:
	_state = SquashState.PRE_LAUNCH
	_countdown = float(PRE_LAUNCH_TICKS)
	play_action(&"jumpup", false, JUMP_UP_FPS / REANIM_FPS,
			Plant.TRANSITION_BLEND_SECONDS)


## 起跳：目标朝前 30 tick 的落点（原版在 PRE_LAUNCH 末**重算一次** `ZombieTargetLeadX(30) - mWidth/2`）
func _start_rising() -> void:
	var zombie := _find_target()
	if zombie != null:
		_target = zombie
		_target_x = _lead_x(zombie, 30.0) - Plant.COLLISION_SIZE.x * 0.5
	_state = SquashState.RISING
	_countdown = float(RISING_TICKS)
	_start = plant.position
	_dest = Vector2(_target_x, plant.position.y + LAND_Y_OFFSET)


## 僵尸原点 + 行走速度 × 提前秒数（原版 `Zombie::ZombieTargetLeadX()`）
func _lead_x(zombie: Zombie, seconds: float) -> float:
	var rect := zombie.get_zombie_rect()
	return rect.position.x + rect.size.x * 0.5 - zombie.get_walk_speed_per_second() * seconds


## 原版 `TodAnimateCurve(50, 20, ...)`：前 30 tick 走完，后 20 tick 悬停
func _rising_t() -> float:
	var elapsed := float(RISING_TICKS) - _countdown
	return clampf(elapsed / float(RISING_TICKS - 20), 0.0, 1.0)


func _update_rising() -> void:
	var t := _rising_t()
	var eased := t * t * (3.0 - 2.0 * t)
	plant.position.x = lerpf(_start.x, _dest.x, eased)
	plant.position.y = lerpf(_start.y, _dest.y - JUMP_HEIGHT, eased)


func _start_falling() -> void:
	_state = SquashState.FALLING
	_countdown = float(FALLING_TICKS)
	play_action(&"jumpdown", false, JUMP_DOWN_FPS / REANIM_FPS)


func _update_falling() -> void:
	var t := 1.0 - clampf(_countdown / float(FALLING_TICKS), 0.0, 1.0)
	var eased := t * t * (3.0 - 2.0 * t)
	plant.position.y = lerpf(_dest.y - JUMP_HEIGHT, _dest.y, eased)


## 压：攻击框里的僵尸各吃 1800（原版 `DoSquashDamage()`）
func _squash_damage() -> void:
	if _squashed:
		return
	_squashed = true
	var rect := Rect2(plant.position + Vector2(ATTACK_LEFT, 0.0),
			Vector2(ATTACK_WIDTH, Plant.COLLISION_SIZE.y))
	for zombie in get_zombies():
		if zombie.lane != plant.lane:
			continue
		if not zombie.effected_by_damage(_damage_flags()):
			continue
		## 原版 `DoSquashDamage()`：橄榄球僵尸允许 -20 的负重叠（擦边也算砸中）
		var min_overlap := -20.0 if zombie.definition != null and zombie.definition.is_football() else 0.0
		if rect_overlap(rect, zombie.get_zombie_rect()) <= min_overlap:
			continue
		zombie.take_damage(DamageKeys.create(DAMAGE, plant,
				Entity.DamageFlag.HITS_SHIELD_AND_BODY, DamageKeys.TYPE_NORMAL))


## 落地：水格直接消失，陆地扬尘 + 震屏 + 撑 1 秒
func _land() -> void:
	_countdown = 0.0
	if _in_pool():
		SoundManager.play_foley(AssetRegistry.get_audio(SPLAT_SOUND))
		plant.die()
		return
	_state = SquashState.DONE
	_countdown = float(DONE_TICKS)
	_shake_board()
	SoundManager.play_foley(AssetRegistry.get_audio(THUMP_SOUND))
	var parent := plant.get_parent()
	if parent != null:
		## 原版 `aOffsetY = mBoard->StageHasRoof() ? 69 : 80`
		var map := _battle_map()
		var dust_y := 69.0 if map != null and map.roof_slope else 80.0
		TodParticle.spawn(parent, plant.position + Vector2(40.0, dust_y), DUST_SQUASH)


func _battle_map() -> BattleMap:
	var map := plant.find_battle_map()
	return map


func _in_pool() -> bool:
	var map := _battle_map()
	if map == null or not map.is_pool_stage():
		return false
	return map.is_pool_row(plant.lane)


## 原版 `mBoard->ShakeBoard(1, 4)`
func _shake_board() -> void:
	var camera := plant.get_viewport().get_camera_2d() as BattleCamera
	if camera != null:
		camera.shake(Vector2(1.0, 4.0))


## [param blend_seconds] 换动作的姿势混合（原版 `PlayBodyReanim()` 的 `theBlendTime`）
func play_action(role: StringName, loop: bool, speed: float = 1.0,
		blend_seconds: float = 0.0) -> bool:
	if definition == null or plant == null:
		return false
	var anim_name := definition.get_animation_name(role)
	if anim_name == &"":
		return false
	return plant.play_animation(anim_name, loop, speed, blend_seconds)
#endregion
