extends Node2D
## 泳池植物实战探针（临时）：真后院地图里验水草抓人 / 地刺扎人 / 三重射手跨行 / 水兵菇睡觉。
##
##   godot --headless --path . res://test/pool_plants_battle_probe.tscn

var _map: BattleMap = null
var _lawn: Node = null
var _records: Dictionary = {}


func _ready() -> void:
	var setting: BattleSceneSetting = BattleScenes.build_all()[2]
	_map = load(setting.map_scene).instantiate() as BattleMap
	add_child(_map)
	_map.activate(setting)
	await get_tree().process_frame
	_lawn = _map.get_node("Lawn")
	## 0 行：三重射手 + 远处僵尸（只为看三颗子弹出膛）
	_plant(&"pvz:threepeater", 1, 0)
	_zombie(&"pvz:normal", 0, 700.0)
	## 1 行：地刺 + 走上来的僵尸
	_plant(&"pvz:spikeweed", 4, 1)
	_records["spike_target"] = _zombie(&"pvz:normal", 1, 340.0)
	## 2 行（水道）：缠绕水草 + 水里僵尸
	_plant(&"pvz:tangle_kelp", 3, 2)
	_records["kelp_target"] = _zombie(&"pvz:normal", 2, 340.0)
	## 水兵菇：白天应该睡着
	_records["sea_shroom"] = _plant(&"pvz:sea_shroom", 6, 1)
	await _wait(1.0)
	Log.info("PROBE first second bullets=%d" % _count_bullets())
	await _wait(1.6)
	var kelp_target = _records["kelp_target"]
	var kelp_plant = _records["pvz:tangle_kelp"]
	Log.info("PROBE kelp target_valid=%s alive=%s plant_alive=%s splashes=%d" % [
		str(is_instance_valid(kelp_target)),
		str(kelp_target.is_alive() if is_instance_valid(kelp_target) else false),
		str(is_instance_valid(kelp_plant) and kelp_plant.is_alive()),
		_count_effects()])
	var spike_target: Zombie = _records["spike_target"]
	var spike_plant: Plant = _records["pvz:spikeweed"]
	var spike_comp := spike_plant.behavior as PlantSpikeComponent
	Log.info("PROBE spike hp=%d/%d zx=%.1f zrect=%s arect=%s state=%d" % [
		spike_target.health.current, spike_target.health.maximum,
		spike_target.position.x, str(spike_target.get_zombie_rect()),
		str(spike_comp.get_attack_rect()), spike_target.state])
	var shroom: Plant = _records["sea_shroom"]
	shroom.set_stage_night(false)
	await _wait(0.2)
	Log.info("PROBE sea_shroom asleep=%s" % str(shroom.is_asleep()))
	await _wait(1.6)
	Log.info("PROBE spike hp_late=%d bullets=%d" % [
		spike_target.health.current, _count_bullets()])
	Log.info("PROBE done")
	get_tree().quit()


func _plant(id: StringName, col: int, row: int) -> Plant:
	var plant := PlantRegistry.create_plant(ModLoader.registries, id)
	if plant == null:
		Log.error("PROBE 植物建不起来 %s" % String(id))
		return null
	plant.lane = row
	plant.col = col
	plant.position = _map.grid_to_pixel(col, row)
	_lawn.add_child(plant)
	_records[id] = plant
	return plant


func _zombie(id: StringName, row: int, x: float) -> Zombie:
	var zombie := ZombieRegistry.create_zombie(ModLoader.registries, id)
	if zombie == null:
		Log.error("PROBE 僵尸建不起来 %s" % String(id))
		return null
	zombie.lane = row
	zombie.position = Vector2(x, _map.get_zombie_y(x, row))
	_lawn.add_child(zombie)
	return zombie


func _count_bullets() -> int:
	var total := 0
	for child: Node in _lawn.get_children():
		if child is Bullet:
			total += 1
	return total


func _count_effects() -> int:
	var total := 0
	for child: Node in _lawn.get_children():
		if child is OneShotEffect:
			total += 1
	return total


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout
