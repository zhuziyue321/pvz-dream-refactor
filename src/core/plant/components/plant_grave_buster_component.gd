class_name PlantGraveBusterComponent
extends PlantBehaviorComponent
## 咬咬碑：照原版 `Plant::UpdateGraveBuster()`。
##
##   · `STATE_GRAVEBUSTER_LANDING`：播 `anim_land`，播完（`mLoopCount > 0`）→ 换 `anim_idle`
##     （12 fps 循环）+ `PARTICLE_GRAVE_BUSTER`（每 tick 撒碎石），`mStateCountdown = 400`；
##   · 400 tick（4 秒）后：咬掉本格墓碑（原版 `GetGraveStoneAt()`；本作走 `pvz:gravestone` 组 +
##     本格矩形，节点需暴露 `remove_grave()`），撒 `PARTICLE_GRAVE_BUSTER_DIE`，`Die()`。
##
## 墓碑的生成 / 占位 / 校验在 `grave_stone.gd` + `BattleManager`（见 `docs/模块/墓碑.md`）。

## 原版 `mStateCountdown = 400`
const EAT_SECONDS := 4.0
## 原版 `PlayBodyReanim("anim_idle", LOOP, 10, 12.0f)`
const IDLE_FPS := 12.0
const REANIM_FPS := 12.0
## `GraveBuster.xml`：每 tick 20 颗、方块发射器（±25 / -10~-18）、向上 140°~220°
const GRAVE_BUSTER_PARTICLE := {
	"texture": "res://pak/images/RockSmall.png",
	"cols": 8,
	"rows": 1,
	"row": 0,
	"frames": 8,
	"spawn_rate": 20.0,
	"spawn_rate_end": 20.0,
	"duration_min": 40.0,
	"duration_max": 50.0,
	"system_duration": 400,
	"scale_min": 0.3,
	"scale_max": 0.8,
	"box_x": [-25.0, 25.0],
	"box_y": [-18.0, -10.0],
	"speed_min": 100.0,
	"speed_max": 200.0,
	"angle_min": 140.0,
	"angle_max": 220.0,
	"accel_y": 5.0,
	"friction_x": 0.02,
	"friction_y": 0.02,
	"random_launch_spin": true,
	"spin_min": -720.0,
	"spin_max": 720.0,
	"particle_alpha_fade_from": 0.7,
	"alpha_fade_from": 0.92,
}
## 原版 `PARTICLE_GRAVE_BUSTER_DIE`：一撮碎石（不再持续，短促一把）
const GRAVE_BUSTER_DIE := {
	"texture": "res://pak/images/RockSmall.png",
	"cols": 8,
	"rows": 1,
	"row": 0,
	"frames": 8,
	"count_min": 10,
	"count_max": 14,
	"duration_min": 40.0,
	"duration_max": 50.0,
	"system_duration": 60,
	"scale_min": 0.3,
	"scale_max": 0.8,
	"radius_min": 0.0,
	"radius_max": 25.0,
	"speed_min": 100.0,
	"speed_max": 200.0,
	"angle_min": 140.0,
	"angle_max": 220.0,
	"accel_y": 5.0,
	"friction_x": 0.02,
	"friction_y": 0.02,
	"random_launch_spin": true,
	"spin_min": -720.0,
	"spin_max": 720.0,
	"particle_alpha_fade_from": 0.7,
}
## 墓碑节点组（本作墓碑模块未接；将来按这个组登记就能被咬掉）
const GRAVESTONE_GROUP := &"pvz:gravestone"

enum GraveState { LANDING, EATING }

var _state := GraveState.LANDING
var _countdown := EAT_SECONDS
var _chomping := false


func _ready() -> void:
	if plant != null and plant.animator != null:
		plant.animator.animation_finished.connect(_on_animation_finished)
	_start_landing.call_deferred()


func _process(delta: float) -> void:
	if not is_active() or _state != GraveState.EATING:
		return
	_countdown -= delta
	if _countdown <= 0.0:
		_finish()


#region 内部
## 落地：`anim_land` 播完再开始啃（缺动画就直接啃）
func _start_landing() -> void:
	if not is_active():
		return
	_state = GraveState.LANDING
	if not play_action(&"land", false, 1.0):
		_start_eating()


func _on_animation_finished(anim_name: StringName) -> void:
	if not is_active() or definition == null or _state != GraveState.LANDING:
		return
	if anim_name == definition.get_animation_name(&"land"):
		_start_eating()


## 开始啃：`anim_idle` 循环 + 碎石粒子，4 秒后收工
func _start_eating() -> void:
	if _state == GraveState.EATING or not is_active():
		return
	_state = GraveState.EATING
	_countdown = EAT_SECONDS
	_chomping = true
	## 原版 `PlayBodyReanim("anim_idle", LOOP, 10, 12.0f)`：落地姿势 → 低头啃，混 10 tick
	play_action(&"idle", true, IDLE_FPS / REANIM_FPS, Plant.SHORT_BLEND_SECONDS)
	_spawn_particle(GRAVE_BUSTER_PARTICLE)


## 4 秒到：咬掉本格墓碑（有的话），撒一把碎石，消失
func _finish() -> void:
	if not is_active() or not _chomping:
		return
	_chomping = false
	_eat_gravestone()
	_spawn_particle(GRAVE_BUSTER_DIE)
	## 原版 `mBoard->DropLootPiece(mX + 40, mY, 12)`：咬完在顶上掉一颗 12 阳光
	CoreEvents.emit(CoreEvents.BATTLE_SUN_SPAWN_REQUESTED, {
		"position": plant.position + Vector2(40.0, 0.0),
		"value": 12,
		"scale": 0.5,
		"plant": plant,
	})
	plant.die()


## 找本格的墓碑节点并移除（节点组 + 同一格；没有就是咬空）
func _eat_gravestone() -> void:
	var parent := plant.get_parent()
	if parent == null:
		return
	for node: Node in parent.get_tree().get_nodes_in_group(GRAVESTONE_GROUP):
		var item := node as Node2D
		if item == null or item.get_parent() != parent:
			continue
		if not _same_cell(item):
			continue
		if item.has_method(&"remove_grave"):
			item.call(&"remove_grave")
		else:
			item.queue_free()


## 墓碑节点落在本格（80x100 的格子框与植物原点对齐）
func _same_cell(item: Node2D) -> bool:
	var cell := Rect2(plant.position, Vector2(Plant.COLLISION_SIZE.x, 100.0))
	return cell.has_point(item.position) or cell.grow(20.0).has_point(item.position)


func _spawn_particle(definition: Dictionary) -> void:
	var parent := plant.get_parent()
	if parent != null:
		TodParticle.spawn(parent, plant.position + Vector2(40.0, 40.0), definition)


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
