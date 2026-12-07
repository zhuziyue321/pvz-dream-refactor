class_name PlantCactusComponent
extends PlantBehaviorComponent
## 仙人掌：照原版 `Plant::UpdateCactus()` + `Fire()` 的 `SEED_CACTUS` 分支。
##
## 两个姿态、两套索敌：
##   · `CACTUS_LOW`（`anim_idle`）：只打**地面**僵尸（`GetDamageRangeFlags(WEAPON_SECONDARY)` = GROUND），
##     出膛点 `(mX + 70, mY + 23)`；
##   · 同行出现**飞行**僵尸（气球）→ 播 `anim_rise` 升到 `CACTUS_HIGH`（`anim_idlehigh`），
##     只打飞行僵尸（`WEAPON_PRIMARY` = FLYING），出膛点 `(mX + 93, mY - 50)`；
##   · 高姿态下同行没有飞行僵尸 → 播 `anim_lower` 落回 `CACTUS_LOW`。
##
## 升 / 落后 `mLaunchCounter = 1`：站起来的下一拍就开火。低姿态的节拍与豌豆系一致
## （`mLaunchRate = 150`，每次重置再 ±15）。
##
## 气球僵尸的「飞行」见 `Zombie.is_flying()`：飞行段抬 25 px、只吃 `FLYING` 位伤害，
## 20 点飞行血打空后落地变普通僵尸（`docs/模块/迷雾僵尸.md`）。

enum State { LOW, RISING, HIGH, LOWERING }

## 原版 `UpdateCactus()` 只在 `mShootingCounter == 0` 时判姿态
const STATE_CHECK_INTERVAL := 0.2
## 原版 `mShootingCounter = 35` 的仙人掌：起手后约 32 tick 出膛
const SHOT_DELAY := 0.32
## 高姿态 `mShootingCounter` 初值 23 → 22 tick 出膛
const SHOT_DELAY_HIGH := 0.22
## R2GA 转出的 `.tres` 是 reanim 的 12 fps
const REANIM_FPS := 12.0
## 原版 `FOLEY_PLANTGROW` / `FOLEY_THROW`
const PLANT_GROW_SOUND := "res://pak/sounds/plantgrow.ogg"
const THROW_SOUND := "res://pak/sounds/throw.ogg"

var _state := State.LOW
var _reload := 0.0
var _state_check := 0.0
var _shoot_fps := 35.0
var _bullet_id: StringName = &"pvz:spike"
var _muzzle_low := Vector2(70.0, 23.0)
var _muzzle_high := Vector2(93.0, -50.0)
## 待出膛的尖刺（到点后按当时的姿态选出膛点）
var _pending: Array[float] = []
var _pending_high: Array[bool] = []
var _rng := RandomNumberGenerator.new()


func setup(host: Plant, def: PlantDef) -> void:
	super.setup(host, def)
	_bullet_id = StringName(param(&"bullet", &"pvz:spike"))
	var raw_low: Variant = param(&"muzzle_low", null)
	if raw_low is Vector2:
		_muzzle_low = raw_low
	var raw_high: Variant = param(&"muzzle_high", null)
	if raw_high is Vector2:
		_muzzle_high = raw_high
	_shoot_fps = float(param(&"shoot_fps", 35.0))
	_rng.randomize()


func _ready() -> void:
	var rate := definition.launch_rate if definition != null else 150
	_reload = ticks_to_seconds(float(_rng.randi_range(0, maxi(rate - 1, 0))))
	if plant != null and plant.animator != null \
			and not plant.animator.animation_finished.is_connected(_on_animation_finished):
		plant.animator.animation_finished.connect(_on_animation_finished)


func _process(delta: float) -> void:
	if not is_active():
		return
	_advance_pending(delta)
	_advance_pose(delta)
	_reload -= delta
	if _reload <= 0.0:
		_fire_beat()


#region 姿态
## 低姿态看到飞行目标就起立；高姿态看不到就趴下（原版每 tick 判，这里 0.2 秒一次）
func _advance_pose(delta: float) -> void:
	if _state != State.LOW and _state != State.HIGH:
		return
	_state_check -= delta
	if _state_check > 0.0:
		return
	_state_check = STATE_CHECK_INTERVAL
	var has_flying := find_zombie_in_rect(get_attack_rect(), DamageRangeFlags.FLYING) != null
	if _state == State.LOW and has_flying:
		_state = State.RISING
		plant.play_animation(_anim(&"rise"), false, _anim_speed())
		SoundManager.play_foley(AssetRegistry.get_audio(PLANT_GROW_SOUND))
	elif _state == State.HIGH and not has_flying:
		_state = State.LOWERING
		plant.play_animation(_anim(&"lower"), false, _anim_speed())


func _on_animation_finished(anim_name: StringName) -> void:
	if definition == null:
		return
	if anim_name == _anim(&"rise") and _state == State.RISING:
		_state = State.HIGH
		plant.play_animation(_anim(&"idlehigh"), true, 1.0)
		## 原版 `mLaunchCounter = 1`：站起来立刻打一发
		_reload = ticks_to_seconds(1.0)
	elif anim_name == _anim(&"lower") and _state == State.LOWERING:
		_state = State.LOW
		plant.play_idle(Plant.TRANSITION_BLEND_SECONDS)
		_reload = ticks_to_seconds(1.0)
#endregion


#region 开火
func _fire_beat() -> void:
	var rate := definition.launch_rate if definition != null else 150
	_reload = ticks_to_seconds(float(rate - _rng.randi_range(0, 15)))
	if _state == State.HIGH:
		if find_zombie_in_rect(get_attack_rect(), DamageRangeFlags.FLYING) == null:
			return
		_play_shoot(true)
	elif _state == State.LOW:
		if find_zombie_in_rect(get_attack_rect(), DamageRangeFlags.GROUND) == null:
			return
		_play_shoot(false)


func _play_shoot(high: bool) -> void:
	var role: StringName = &"shootinghigh" if high else &"shooting"
	plant.play_animation(_anim(role), false, _shoot_fps / REANIM_FPS)
	_pending.append(SHOT_DELAY_HIGH if high else SHOT_DELAY)
	_pending_high.append(high)


func _advance_pending(delta: float) -> void:
	for index in range(_pending.size() - 1, -1, -1):
		_pending[index] -= delta
		if _pending[index] > 0.0:
			continue
		var high := _pending_high[index]
		_pending.remove_at(index)
		_pending_high.remove_at(index)
		_spawn_spike(high)


func _spawn_spike(high: bool) -> void:
	if not is_active():
		return
	var parent := plant.get_parent()
	if parent == null:
		return
	var muzzle := plant.position + (_muzzle_high if high else _muzzle_low)
	var bullet := BulletRegistry.spawn(ModLoader.registries, _bullet_id,
		muzzle, Entity.Faction.PLANT, plant, 0, null, plant.get_bullet_shadow_y())
	if bullet == null:
		Log.warn("仙人掌：子弹 %s 建不出来" % String(_bullet_id))
		return
	bullet.set_cell(plant.lane)
	## 原版同一份 WEAPON_SECONDARY 数据，靠两个 `GetDamageRangeFlags()` 分叉：
	## 低姿态只打地面（不误伤气球），高姿态只打空中
	bullet.damage_flags_override = DamageRangeFlags.FLYING if high else DamageRangeFlags.GROUND
	parent.add_child(bullet)
	SoundManager.play_foley(AssetRegistry.get_audio(THROW_SOUND))
#endregion


#region 内部
## 攻击框：原版默认分支 `Rect(mX + 60, mY, 棋盘余下宽度, 格高)`
func get_attack_rect() -> Rect2:
	return Rect2(plant.position + Vector2(60.0, 0.0), Vector2(BOARD_WIDTH, CELL_HEIGHT))


func _anim(role: StringName) -> StringName:
	return definition.get_animation_name(role) if definition != null else &""


func _anim_speed() -> float:
	return 18.0 / REANIM_FPS
#endregion
