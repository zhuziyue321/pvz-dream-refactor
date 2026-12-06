class_name ZombieLadderComponent
extends Node
## 梯子僵尸（原版 `ZOMBIE_LADDER`）的扛梯 / 架梯行为。
##
## 原版 `Zombie::UpdateLadder()`：扛着梯子（`PHASE_LADDER_CARRYING`）时只找
## **坚果 / 高坚果 / 南瓜头**，且该格还没有梯子；走到攻击框重叠就停下播
## `anim_placeladder`（24fps、播一次停住），播完在格子上 `AddALadder()`、
## 播 `SOUND_LADDER_ZOMBIE`、`DetachShield()`（摘掉 500 梯盾），然后自己先爬过去。
##
## 扛梯期间不啃任何植物（原版 `CanTargetPlant()` 只认上面三种目标）；
## 梯盾被打破（`mShieldHealth == 0`）后梯子没了，恢复普通僵尸的走 / 啃。
## 架出去的梯子对所有僵尸生效，爬梯本身归 `ZombieClimbComponent`。

## 梯子只架在这三种植物上（原版 `ATTACKTYPE_LADDER` 的目标）
const LADDER_TARGET_IDS: Array[StringName] = [
	&"pvz:wall_nut", &"pvz:tall_nut", &"pvz:pumpkin",
]
## 原版 `GetRectOverlap(...) >= 20` 才算够到
const MIN_OVERLAP := 20.0
## `placeladder` 缺失时的兜底时长（模组品种）
const PLACE_FALLBACK_SECONDS := 0.9
## 原版架梯音效 `SOUND_LADDER_ZOMBIE`
const SOUND_PLACE := "res://pak/sounds/ladder_zombie.ogg"

var _zombie: Zombie = null
## 还扛着梯子、行为生效
var _active := false
## 正在播 `placeladder`，播完才真正落梯
var _placing := false
var _timer := 0.0
var _target: Plant = null


func setup(host: Zombie) -> void:
	_zombie = host
	if _zombie == null or _zombie.definition == null or not _zombie.definition.is_ladder():
		return
	_active = _zombie.shield_health > 0
	if _active:
		## 扛梯期间不啃：原版只对坚果 / 高坚果 / 南瓜头有目标，其他植物直接走过
		_zombie.set_eat_blocked(true)


func _process(delta: float) -> void:
	if not _active or _zombie == null or not _zombie.is_alive():
		return
	if _zombie.is_frozen():
		return
	## 梯盾先被打碎：梯子没了，恢复普通僵尸
	if _zombie.shield_health <= 0:
		_stop()
		return
	if _placing:
		_timer -= delta
		if _timer <= 0.0:
			_finish_place()
		return
	if not _zombie.can_walk():
		return
	var plant := _find_target()
	if plant != null:
		_begin_place(plant)


## 找同行、攻击框重叠 ≥ 20、且该格还没有梯子的坚果 / 高坚果 / 南瓜头（叠种取最上层）
func _find_target() -> Plant:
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
		if not LADDER_TARGET_IDS.has(plant.id):
			continue
		if plant.lane != _zombie.lane:
			continue
		if _zombie.has_ladder_at(plant):
			continue
		if _rect_overlap(attack, plant.get_collision_rect()) < MIN_OVERLAP:
			continue
		if best == null or plant.stack_level > best.stack_level:
			best = plant
	return best


func _begin_place(plant: Plant) -> void:
	_target = plant
	_placing = true
	_zombie.stop_eating()
	_zombie.set_eat_blocked(true)
	var seconds := _zombie.play_ladder_place()
	_timer = seconds if seconds > 0.0 else PLACE_FALLBACK_SECONDS


## 架梯动画播完：落梯 → 摘梯盾 → 自己先爬过去
func _finish_place() -> void:
	_placing = false
	var plant := _target
	_target = null
	if plant == null or not is_instance_valid(plant) or not plant.is_alive():
		## 目标在架梯途中没了：继续扛梯找下一个
		_zombie.set_motion_hold(false)
		_zombie.play_walk(0.0)
		return
	if _zombie.shield_health <= 0:
		_stop()
		return
	if not _zombie.ladder_add_service.is_valid():
		_stop()
		return
	_zombie.ladder_add_service.call(plant.lane, plant.col)
	_zombie.detach_carried_ladder()
	_play_place_sound()
	_active = false
	_zombie.set_motion_hold(false)
	if not _zombie.try_climb_ladder(plant):
		_zombie.set_eat_blocked(false)


## 梯子没了（梯盾碎 / 没有落梯服务）：解除扛梯限制，按普通僵尸继续
func _stop() -> void:
	_active = false
	_placing = false
	_target = null
	if _zombie == null:
		return
	_zombie.set_motion_hold(false)
	_zombie.set_eat_blocked(false)
	_zombie.play_walk(0.0)


func _play_place_sound() -> void:
	if not _zombie.is_inside_tree():
		return
	var stream := AssetRegistry.get_audio(SOUND_PLACE)
	if stream == null:
		Log.warn("梯子僵尸：缺少音效 %s" % SOUND_PLACE)
		return
	SoundManager.play_foley(stream)


## 原版 `Board::GetRectOverlap()`：只算横轴交集
func _rect_overlap(a: Rect2, b: Rect2) -> float:
	return minf(a.position.x + a.size.x, b.position.x + b.size.x) \
			- maxf(a.position.x, b.position.x)
