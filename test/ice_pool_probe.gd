extends Node2D
## 临时探针：冰车铺冰 / 雪橇车滑行下车与脱轨 / 海豚骑士入水跃植物。
##   godot --headless --path . res://test/ice_pool_probe.tscn

var _map: BattleMap = null
var _lawn: Node = null


func _ready() -> void:
	var setting: BattleSceneSetting = BattleScenes.build_all()[2]
	_map = load(setting.map_scene).instantiate() as BattleMap
	add_child(_map)
	_map.activate(setting)
	await get_tree().process_frame
	_lawn = _map.get_node("Lawn")
	## 0 行：冰车 + 前方一株向日葵（验碾压与铺冰）
	var plant := _plant(&"pvz:sunflower", 7, 0)
	var zamboni := _zombie(&"pvz:zomboni", 0, 640.0)
	await _wait(4.0)
	Log.info("PROBE zamboni x=%.1f alive=%s plant_alive=%s ice=%.1f" % [
		zamboni.position.x, str(zamboni.is_alive()),
		str(is_instance_valid(plant) and plant.is_alive()),
		_map.get_ice_min_x(0)])
	## 1 行：手工铺一行满冰，验 5 秒滑行 + 起跳下车
	_map.lay_ice(1, 0.0)
	var sled := _zombie(&"pvz:bobsled", 1, 760.0)
	await _wait(2.0)
	Log.info("PROBE bobsled_on_ice x=%.1f hp=%d anim=%s" % [
		sled.position.x, sled.health.current, str(sled.get_current_animation())])
	await _wait(7.0)
	Log.info("PROBE bobsled_after_dismount x=%.1f hp=%d anim=%s eat_blocked=%s" % [
		sled.position.x, sled.health.current, str(sled.get_current_animation()),
		str(not sled.can_eat())])
	## 4 行：没有冰的雪橇车（应当很快散架）
	var sled2 := _zombie(&"pvz:bobsled", 4, 700.0)
	await _wait(1.5)
	Log.info("PROBE bobsled_off_ice alive=%s hp=%d" % [
		str(is_instance_valid(sled2) and sled2.is_alive()),
		sled2.health.current if is_instance_valid(sled2) else -1])
	## 2 行（水道）：海豚骑士 + 水上一株植物
	var plant2 := _plant(&"pvz:peashooter", 5, 2)
	var dolphin := _zombie(&"pvz:dolphin_rider", 2, 705.0)
	await _wait(3.0)
	Log.info("PROBE dolphin x=%.1f in_pool=%s arect=%s" % [
		dolphin.position.x, str(dolphin.is_in_pool()), str(dolphin.get_attack_rect())])
	await _wait(6.0)
	Log.info("PROBE dolphin_late x=%.1f in_pool=%s plant2_alive=%s alive=%s arect=%s" % [
		dolphin.position.x, str(dolphin.is_in_pool()),
		str(is_instance_valid(plant2) and plant2.is_alive()), str(dolphin.is_alive()),
		str(dolphin.get_attack_rect())])
	zamboni.take_body_damage(5000)
	await _wait(0.6)
	Log.info("PROBE zamboni_after_kill valid=%s" % str(is_instance_valid(zamboni)))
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


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout
