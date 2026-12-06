class_name PlantTangleKelpComponent
extends PlantBehaviorComponent
## 缠绕水草：照原版 `Plant::UpdateTanglekelp()`。
##
## 待机时找**同一格**（`Rect(mX, mY, 80, 100)`）里泡在水中的僵尸：
##   · 抓到 → `FOLEY_FLOOP` + `anim_grab`（24 fps，一次性停住）+ 僵尸脚下溅水，
##     僵尸当场被钉住（原版到第 50 tick 才 `DragUnder()`，见 `Zombie.begin_pool_grab()` 的注释）；
##   · 第 50 tick → 僵尸 `DragUnder()`：往下沉一截、影子收掉、再溅一次水；
##   · 第 20 tick → 植物脚下炸开一朵 1.3 倍的水花（原版 `aBodyReanim` 的 splash 位置 `(mX - 23, mY + 7)`）；
##   · 第 0 tick → 僵尸 `DieWithLoot()`（这里走 `DeathMethods.DEVOUR` 整只消失）、植物 `Die()`。
## 目标口径：原版 `GetDamageRangeFlags()` 的 `GROUND | SUBMERGED`（5）——站在水里 / 潜水的都能抓，
## 气球不抓；刚被抓过的（`Zombie.is_being_dragged()`）不重复抓。

## 原版 `mStateCountdown = 100`（从抓到算 1 秒）
const GRAB_TICKS := 100
## 原版在第 50 tick `DragUnder()`、第 20 tick 溅水花
const DRAG_TICKS := 50
const SPLASH_TICKS := 20
## 原版 `anim_grab` 是 24 fps
const GRAB_ANIM_FPS := 24.0
## R2GA 转出的 `.tres` 是 reanim 的 12 fps
const REANIM_FPS := 12.0
## 原版水花落点 `(mX - 23, mY + 7)`、缩放 1.3（植物原点 = 格子左上，所以相对 +17 / +7）
const SPLASH_OFFSET := Vector2(17.0, 7.0)
const SPLASH_SCALE := 1.3
## 原版 `FoleyType::FOLEY_FLOOP`
const FLOOP_SOUND := "res://pak/sounds/floop.ogg"

var _damage_flags := DamageRangeFlags.GROUND | DamageRangeFlags.SUBMERGED
var _foley := FLOOP_SOUND
var _grab_seconds := GRAB_TICKS / TICKS_PER_SECOND
var _drag_after := (GRAB_TICKS - DRAG_TICKS) / TICKS_PER_SECOND
var _splash_after := (GRAB_TICKS - SPLASH_TICKS) / TICKS_PER_SECOND
## 抓着的僵尸
var _target: Zombie = null
## 已经在抓（`mState == STATE_TANGLEKELP_GRABBING`）
var _grabbing := false
var _elapsed := 0.0
var _dragged := false
var _splashed := false


func setup(host: Plant, def: PlantDef) -> void:
	super.setup(host, def)
	_damage_flags = int(param(&"damage_flags",
			DamageRangeFlags.GROUND | DamageRangeFlags.SUBMERGED))
	_foley = String(param(&"foley", FLOOP_SOUND))
	_grab_seconds = float(int(param(&"grab_ticks", GRAB_TICKS))) / TICKS_PER_SECOND
	_drag_after = float(int(param(&"grab_ticks", GRAB_TICKS))
			- int(param(&"drag_ticks", DRAG_TICKS))) / TICKS_PER_SECOND
	_splash_after = float(int(param(&"grab_ticks", GRAB_TICKS))
			- int(param(&"splash_ticks", SPLASH_TICKS))) / TICKS_PER_SECOND


func _process(delta: float) -> void:
	if _grabbing:
		_advance_grab(delta)
		return
	if not is_active():
		return
	var zombie := _find_target()
	if zombie != null:
		_grab(zombie)


#region 抓 / 拖
## 抓到：钉子僵尸 + 播藤蔓 + 溅水
func _grab(zombie: Zombie) -> void:
	_grabbing = true
	_elapsed = 0.0
	_dragged = false
	_splashed = false
	_target = zombie
	if not _foley.is_empty():
		SoundManager.play_foley(AssetRegistry.get_audio(_foley))
	zombie.begin_pool_grab()
	zombie.pool_splash()
	play_action(&"grab", false, GRAB_ANIM_FPS / REANIM_FPS)


## 抓着的 1 秒：拖下水 → 溅水 → 一起消失
func _advance_grab(delta: float) -> void:
	_elapsed += delta
	if _target != null and (not is_instance_valid(_target) or not _target.is_alive()):
		_target = null
	if not _dragged and _elapsed >= _drag_after:
		_dragged = true
		if _target != null:
			_target.drag_under()
	if not _splashed and _elapsed >= _splash_after:
		_splashed = true
		_spawn_body_splash()
	if _elapsed < _grab_seconds:
		return
	_grabbing = false
	if _target != null:
		_target.die(DeathMethods.DEVOUR)
		_target = null
	if plant != null and is_instance_valid(plant) and plant.is_alive():
		plant.die()


## 植物脚下那朵 1.3 倍水花（原版 `AddReanimation(mX - 23, mY + 7, ..., REANIM_SPLASH)`）
func _spawn_body_splash() -> void:
	var parent := plant.get_parent() if plant != null else null
	if parent == null:
		return
	OneShotEffect.spawn_splash(parent, plant.position + SPLASH_OFFSET,
			plant.z_index + 1, SPLASH_SCALE)
#endregion


#region 内部
## 同一格里泡在水中的僵尸（原版 `FindTargetZombie(mRow, WEAPON_PRIMARY)` + `!mInPool` 过滤）
func _find_target() -> Zombie:
	var rect := Rect2(plant.position, Vector2(CELL_WIDTH, CELL_HEIGHT))
	var best: Zombie = null
	for zombie in get_zombies():
		if zombie.lane != plant.lane and not zombie.is_boss():
			continue
		if zombie.is_being_dragged():
			continue
		if not zombie.is_in_pool():
			continue
		if not zombie.effected_by_damage(_damage_flags):
			continue
		if rect_overlap(rect, zombie.get_zombie_rect()) < 0.0:
			continue
		if best == null or zombie.get_zombie_rect().position.x < best.get_zombie_rect().position.x:
			best = zombie
	return best


## 播一个动作（没有该动作时静默返回 false）
func play_action(role: StringName, loop: bool, speed: float = 1.0,
		blend_seconds: float = 0.0) -> bool:
	if definition == null or plant == null:
		return false
	var anim_name := definition.get_animation_name(role)
	if anim_name == &"":
		return false
	return plant.play_animation(anim_name, loop, speed, blend_seconds)
#endregion
