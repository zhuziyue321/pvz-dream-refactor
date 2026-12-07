class_name ZombieGargantuarComponent
extends Node
## 巨人僵尸 / 红眼巨人（原版 `ZOMBIE_GARGANTUAR` / `ZOMBIE_REDEYE_GARGANTUAR`，
## `Zombie::UpdateZombieGargantuar()`）。
##
## 两件事，按原版顺序判：
##   1. **砸击**：前方攻击框够到植物 → `anim_smash`（16fps、播一次停住）；
##      0.64 相位把**那一格全部植物**压扁（原版 `SquishAllInSquare()`），播完回走路；
##   2. **投小鬼**：还抱着小鬼、本体 < 半血、离房子还有 400 px（`x - 360 > 40`）→
##      `anim_throw`（24fps、播一次停住）；0.74 相位在 `x - 133` 生成小鬼（抛物线由
##      `ZombieImpComponent` 接），播完回走路。
##
## 巨人不会啃：`_setup_behavior()` 里直接把 `eat_blocked` 固定为 true（原版 `CanTargetPlant()`
## 不吃任何植物，只砸）。
##
## 与原版的差异：`Board::ShakeBoard(0, 3)` 的震屏没接（本作没有相机震动层）。

## 原版 `ShouldTriggerTimedEvent(0.64f)`：砸击判定落在 smash 动画 64%
const SMASH_PHASE := 0.64
## 原版 `ShouldTriggerTimedEvent(0.74f)`：投掷判定落在 throw 动画 74%
const THROW_PHASE := 0.74
## 原版 `anim_smash` 的帧率（16fps、混 20 tick）
const SMASH_FPS := 16.0
## 原版 `anim_throw` 的帧率（24fps、混 20 tick）
const THROW_FPS := 24.0
## 原版 `GetRectOverlap(...) >= 20` 才算够到植物
const MIN_OVERLAP := 20.0
## 原版 `mPosX - 360` 的投掷距离门槛
const THROW_DISTANCE_BASE := 360.0
const THROW_MIN_DISTANCE := 40.0
## 小鬼出生点相对巨人的横向偏移（原版 `mPosX - 133`）
const IMP_OFFSET_X := -133.0
## 小鬼被扔出时的初始海拔（原版 `mAltitude = 88`）
const IMP_START_ALTITUDE := 88.0
## 被扔出的小鬼横向速度（原版 `mVelX = 3`，px/tick → 300 px/s）
const IMP_THROW_SPEED := 300.0
## 扔出去后巨人身上要藏掉的部件（原版 `ReanimShowPrefix("Zombie_imp", HIDDEN)` 等）
const THROWN_HIDDEN_PREFIXES: Array[StringName] = [
	&"Zombie_imp", &"Zombie_gargantuar_whiterope",
]
const SOUND_SMASH := "res://pak/sounds/gargantuar_thump.ogg"
const SOUND_THROW := "res://pak/sounds/imp.ogg"
## 原版砸钢地刺：巨人自己吃 20、钢地刺按 `SpikeRockTakeDamage()` 掉 50（450 血 = 9 下）
const SPIKEROCK_SELF_DAMAGE := 20
const SPIKEROCK_DAMAGE := 50
## 被魅惑的巨人砸僵尸：红眼 1000、普通 500（原版 `TakeDamage(1000, 0U)` / `500`）
const RED_EYE_DAMAGE := 1000
const NORMAL_TARGET_DAMAGE := 500

enum Phase { NORMAL, SMASHING, THROWING }

var _zombie: Zombie = null
var _phase: Phase = Phase.NORMAL
## 还抱着小鬼（原版 `mHasObject`）
var _has_object := true
var _elapsed := 0.0
var _length := 0.0
var _fired := false
var _target: Plant = null


func setup(host: Zombie) -> void:
	_zombie = host


func _process(delta: float) -> void:
	if _zombie == null or not _zombie.is_alive() or _zombie.is_frozen():
		return
	match _phase:
		Phase.SMASHING:
			_advance_smash(delta)
		Phase.THROWING:
			_advance_throw(delta)
		Phase.NORMAL:
			_check_actions()


## 走路中：先判投掷（原版在找植物之前），再判砸击
##
## 被魅惑的巨人只砸僵尸、不砸植物（原版 `mMindControlled` 分支直接走 `FindZombieTarget()`）。
func _check_actions() -> void:
	if not _zombie.can_walk():
		return
	if _zombie.is_mind_controlled():
		if _find_zombie_target() != null:
			_begin_smash(null)
		return
	if _can_throw():
		_begin_throw()
		return
	var plant := _find_plant()
	if plant != null:
		_begin_smash(plant)


func _can_throw() -> bool:
	if not _has_object:
		return false
	if _zombie.get_health() >= _zombie.get_max_health() / 2:
		return false
	return _zombie.position.x - THROW_DISTANCE_BASE > THROW_MIN_DISTANCE


#region 砸击
func _begin_smash(plant: Plant) -> void:
	_target = plant
	_phase = Phase.SMASHING
	_fired = false
	_elapsed = 0.0
	_length = _zombie.play_gargantuar_smash()
	if _length <= 0.0:
		_length = 1.0
	_zombie.set_motion_hold(true)


func _advance_smash(delta: float) -> void:
	_elapsed += delta
	if not _fired and _elapsed >= _length * SMASH_PHASE:
		_fired = true
		_smash_current_cell()
	if _elapsed >= _length:
		_finish_action()


## 砸击那一帧：原版是现场重找目标（前摇期间被铲掉 / 换种都按新目标算）
##
## 两个原版特例：
##   · 被魅惑的巨人砸同行的僵尸（`mMindControlled` → `FindZombieTarget()`，红眼 1000 / 普通 500）；
##   · 砸到钢地刺：巨人自己吃 20，钢地刺按 `SpikeRockTakeDamage()` 掉 50、不整株消失（450 血 = 9 下）。
func _smash_current_cell() -> void:
	if _zombie.is_mind_controlled():
		_smash_zombie_target()
		return
	var plant := _find_plant()
	if plant == null:
		return
	var lane := plant.lane
	var col := plant.col
	var parent := _zombie.get_parent()
	if parent == null:
		return
	for child: Node in parent.get_children():
		var other := child as Plant
		if other == null or not other.is_alive():
			continue
		if other.lane != lane or other.col != col:
			continue
		if other.id == &"pvz:spike_rock":
			_zombie.take_body_damage(SPIKEROCK_SELF_DAMAGE)
			other.take_damage(DamageKeys.create(SPIKEROCK_DAMAGE, _zombie, 0,
					DamageKeys.TYPE_NORMAL))
			continue
		other.set_death_cause(&"gargantuar")
		other.die(DeathMethods.SMASH)
	_play_sound(SOUND_SMASH)


## 被魅惑的巨人：砸同行僵尸（原版 `Zombie::UpdateGargantuar()` 的 `mMindControlled` 分支）
func _smash_zombie_target() -> void:
	var target := _find_zombie_target()
	if target == null:
		return
	var damage := RED_EYE_DAMAGE if _zombie.definition != null \
			and _zombie.definition.id == &"pvz:redeye_gargantuar" else NORMAL_TARGET_DAMAGE
	target.take_damage(DamageKeys.create(damage, _zombie, 0, DamageKeys.TYPE_NORMAL))
	_play_sound(SOUND_SMASH)


## 原版 `FindZombieTarget()`：同行、离得最近、横向重叠 ≥ 20 的僵尸（跳过自己和同类魅惑僵尸）
func _find_zombie_target() -> Zombie:
	var parent := _zombie.get_parent()
	if parent == null:
		return null
	var zombie_rect := _zombie.get_attack_rect()
	var attack := Rect2(_zombie.position + zombie_rect.position, zombie_rect.size)
	var best: Zombie = null
	for child: Node in parent.get_children():
		var other := child as Zombie
		if other == null or other == _zombie or not other.is_alive():
			continue
		if other.lane != _zombie.lane or other.is_mind_controlled():
			continue
		if _rect_overlap(attack, other.get_zombie_rect()) < MIN_OVERLAP:
			continue
		if best == null or other.position.x < best.position.x:
			best = other
	return best


## 攻击框够得到的最上层植物（同行 + 横向重叠 ≥ 20）
func _find_plant() -> Plant:
	var parent := _zombie.get_parent()
	if parent == null:
		return null
	var zombie_rect := _zombie.get_attack_rect()
	var attack := Rect2(_zombie.position + zombie_rect.position, zombie_rect.size)
	var best: Plant = null
	for child: Node in parent.get_children():
		var plant := child as Plant
		if plant == null or not plant.is_alive():
			continue
		if plant.lane != _zombie.lane:
			continue
		if _rect_overlap(attack, plant.get_collision_rect()) < MIN_OVERLAP:
			continue
		if best == null or plant.stack_level > best.stack_level:
			best = plant
	return best
#endregion


#region 投掷
func _begin_throw() -> void:
	_phase = Phase.THROWING
	_fired = false
	_elapsed = 0.0
	_length = _zombie.play_gargantuar_throw()
	if _length <= 0.0:
		_length = 1.0
	_zombie.set_motion_hold(true)


func _advance_throw(delta: float) -> void:
	_elapsed += delta
	if not _fired and _elapsed >= _length * THROW_PHASE:
		_fired = true
		_throw_imp()
	if _elapsed >= _length:
		_finish_action()


## 0.74 相位：松开小鬼 → 隐掉抱着的部件 → 在 `x - 133` 生成一只抛物线小鬼
func _throw_imp() -> void:
	_has_object = false
	var zombie_animator := _zombie.animator as ZombieAnimator
	if zombie_animator != null:
		zombie_animator.add_hidden_prefixes(THROWN_HIDDEN_PREFIXES)
	var distance := _throw_distance()
	var vel_z := 0.5 * (distance / 3.0) * 0.05 * Zombie.LOGIC_TICKS_PER_SECOND
	if _zombie.summon_service.is_valid():
		var imp := _zombie.summon_service.call(&"pvz:imp", _zombie.lane,
				Vector2(_zombie.position.x + IMP_OFFSET_X, 0.0), _zombie.from_wave) as Zombie
		if imp != null and imp.imp != null:
			imp.imp.start_thrown(IMP_THROW_SPEED, vel_z, IMP_START_ALTITUDE)
	_play_sound(SOUND_THROW)


## 原版投掷距离：`mPosX - 360`，夹在 40~140；屋顶再减 180、下限 -140
func _throw_distance() -> float:
	var distance := _zombie.position.x - THROW_DISTANCE_BASE
	var min_distance := THROW_MIN_DISTANCE
	if _zombie.stage_has_roof:
		distance -= 180.0
		min_distance = -140.0
	if distance < min_distance:
		distance = min_distance
	elif distance > 140.0:
		distance -= randf_range(0.0, 100.0)
	return distance
#endregion


func _finish_action() -> void:
	_phase = Phase.NORMAL
	_zombie.set_motion_hold(false)
	_zombie.play_walk(0.2)


func _play_sound(path: String) -> void:
	if not _zombie.is_inside_tree():
		return
	var stream := AssetRegistry.get_audio(path)
	if stream == null:
		Log.warn("巨人僵尸：缺少音效 %s" % path)
		return
	SoundManager.play_foley(stream)


## 原版 `Board::GetRectOverlap()`：只算横轴交集
func _rect_overlap(a: Rect2, b: Rect2) -> float:
	return minf(a.position.x + a.size.x, b.position.x + b.size.x) \
			- maxf(a.position.x, b.position.x)
