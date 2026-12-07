class_name PlantSpikeComponent
extends PlantBehaviorComponent
## 地刺（`Caltrop`）：照原版 `Plant::UpdateSpikeweed()`。
##
## 僵尸踩着走过去（**不啃它**，见 `Plant.can_be_eaten()`）时：
##   · 每 100 tick 一轮：先播 `attack`（18 fps，一次性），第 75 tick 结算一次；
##   · 结算 = 同行、与攻击框 `Rect(mX + 20, mY, 30, 100)` 横轴相交的全部僵尸各吃 20；
##   · 一轮走完回 `idle`，下一轮从 0 重新计时。
## 伤害范围位照原版 `GetDamageRangeFlags()` 的默认值 `GROUND`（只扎地上的；气球 / 钻地不扎），
## 但结算标志用的是 `DoRowAreaDamage(20, 33U)`——33 含「已倒地也扎」，本作倒地尸体不再吃伤害，
## 等价于只结算活着的。
##
## 待机眨眼由本组件自己管（攻击段是 `plant.play_animation()` 直通，宿主的状态机停在旧状态，
## 交给宿主会在扎人的一半插一次眨眼），这里干脆不眨。

## 原版 `SpikeweedAttack()`：`PlayBodyReanim("anim_attack", ..., 18.0)`
const ATTACK_ANIM_FPS := 18.0
## R2GA 转出的 `.tres` 是 reanim 的 12 fps
const REANIM_FPS := 12.0
## 原版 `mStateCountdown = 100`，第 75 tick 结算（从起手算 0.25 秒）
const ATTACK_TICKS := 100
const HIT_TICKS := 75
## 原版 `GetPlantAttackRect(WEAPON_PRIMARY)` 的 SEED_CALTROP 分支
const ATTACK_LEFT := 20.0
const ATTACK_WIDTH := 30.0

var _damage := 20
var _damage_flags := DamageRangeFlags.GROUND
var _attack_seconds := ATTACK_TICKS / TICKS_PER_SECOND
var _attack_left := ATTACK_LEFT
var _attack_width := ATTACK_WIDTH
var _foley := ""
## 一轮里的多个结算时刻（秒，从起手算）；地刺一个，钢地刺两个
var _hit_times: Array[float] = []
## 本轮已经结算到第几个时刻
var _next_hit := 0
## 扎到载具：载具吃多少 / 自己掉多少（0 = 不认载具，普通地刺）
var _vehicle_damage := 0
var _vehicle_self_damage := 0
## 一轮攻击已经走了多久（秒）；不在攻击段时 < 0
var _elapsed := -1.0


func setup(host: Plant, def: PlantDef) -> void:
	super.setup(host, def)
	_damage = int(param(&"damage", 20))
	_damage_flags = int(param(&"damage_flags", DamageRangeFlags.GROUND))
	var attack_ticks := int(param(&"attack_ticks", ATTACK_TICKS))
	_attack_seconds = float(attack_ticks) / TICKS_PER_SECOND
	_attack_left = float(param(&"attack_left", ATTACK_LEFT))
	_attack_width = float(param(&"attack_width", ATTACK_WIDTH))
	_foley = String(param(&"foley", ""))
	_vehicle_damage = int(param(&"vehicle_damage", 0))
	_vehicle_self_damage = int(param(&"vehicle_self_damage", 0))
	_build_hit_times(attack_ticks, param(&"hit_ticks", HIT_TICKS))


## 把「第几 tick 结算」折算成秒并排好序（支持一个数或一串数：钢地刺 33 / 69 两下）
func _build_hit_times(attack_ticks: int, raw: Variant) -> void:
	var ticks: Array[int] = []
	if raw is Array:
		for value: Variant in raw:
			ticks.append(int(value))
	else:
		ticks.append(int(raw))
	_hit_times.clear()
	for tick in ticks:
		_hit_times.append(float(attack_ticks - tick) / TICKS_PER_SECOND)
	_hit_times.sort()


## 攻击段直接换动画，宿主别再插眨眼
func handles_own_blink() -> bool:
	return true


func _process(delta: float) -> void:
	if not is_active():
		return
	if _elapsed >= 0.0:
		_elapsed += delta
		while _next_hit < _hit_times.size() and _elapsed >= _hit_times[_next_hit]:
			_next_hit += 1
			_damage_row()
		if _elapsed >= _attack_seconds:
			_elapsed = -1.0
			plant.play_idle(Plant.TRANSITION_BLEND_SECONDS)
		return
	if _find_target() == null:
		return
	_elapsed = 0.0
	_next_hit = 0
	## 原版 `SpikeweedAttack()`：`SOUND_THROW` + `anim_attack`（18 fps）
	if not _foley.is_empty():
		SoundManager.play_foley(AssetRegistry.get_audio(_foley))
	play_action(&"attack", false, ATTACK_ANIM_FPS / REANIM_FPS,
			Plant.SHORT_BLEND_SECONDS)


## 攻击框：从植物原点往右 20、宽 30（原版 `Rect(mX + 20, mY, 30, 100)`）
func get_attack_rect() -> Rect2:
	return Rect2(plant.position + Vector2(_attack_left, 0.0),
			Vector2(_attack_width, CELL_HEIGHT))


## 同行攻击框里有没有可扎的僵尸（原版 `FindTargetZombie(mRow, WEAPON_PRIMARY)`）
func _find_target() -> Zombie:
	var rect := get_attack_rect()
	for zombie in get_zombies():
		if zombie.lane != plant.lane and not zombie.is_boss():
			continue
		if not zombie.effected_by_damage(_damage_flags):
			continue
		if rect_overlap(rect, zombie.get_zombie_rect()) < 0.0:
			continue
		return zombie
	return null


## 原版 `DoRowAreaDamage(20, 33U)`：攻击框里的每只僵尸都吃一口
##
## 钢地刺另有 `SpikeweedAttack()` 的载具分支：扎到冰车 / 投石车时，载具吃 1800、
## 自己按 `SpikeRockTakeDamage()` 掉 50 血（三根钢刺 = 450 血），这一次结算到此为止。
func _damage_row() -> void:
	var rect := get_attack_rect()
	for zombie in get_zombies():
		if zombie.lane != plant.lane and not zombie.is_boss():
			continue
		if not zombie.effected_by_damage(_damage_flags):
			continue
		if rect_overlap(rect, zombie.get_zombie_rect()) < 0.0:
			continue
		## 原版 `TakeDamage(..., DAMAGE_SPIKE)`：冰车第一次被地刺扎到就爆胎（普通地刺也能扎破）
		if zombie.definition != null and zombie.definition.is_zamboni():
			zombie.notify_spike_hit()
		if _vehicle_damage > 0 and _is_vehicle(zombie):
			zombie.take_damage(DamageKeys.create(_vehicle_damage, plant, 0,
					DamageKeys.TYPE_NORMAL))
			_hurt_self_by_vehicle(zombie)
			return
		zombie.take_damage(DamageKeys.create(_damage, plant, 0, DamageKeys.TYPE_NORMAL))


## 载具判定（原版 `Zombie::IsVehicle()`：冰车 / 投石车）
static func _is_vehicle(zombie: Zombie) -> bool:
	if zombie.definition == null:
		return false
	return zombie.definition.is_zamboni() or zombie.definition.id == &"pvz:catapult"


## 原版 `SpikeRockTakeDamage()`：钢刺每被载具碾一次掉 50 血，掉光就整株没
func _hurt_self_by_vehicle(zombie: Zombie) -> void:
	if _vehicle_self_damage <= 0:
		return
	plant.take_damage(DamageKeys.create(_vehicle_self_damage, zombie, 0,
			DamageKeys.TYPE_NORMAL))


## 播一个动作（没有该动作时静默返回 false）
func play_action(role: StringName, loop: bool, speed: float = 1.0,
		blend_seconds: float = 0.0) -> bool:
	if definition == null or plant == null:
		return false
	var anim_name := definition.get_animation_name(role)
	if anim_name == &"":
		return false
	return plant.play_animation(anim_name, loop, speed, blend_seconds)
