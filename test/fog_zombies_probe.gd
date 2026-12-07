extends Node2D
## 迷雾僵尸实战探针（临时）：真浓雾地图里验小丑 / 气球 / 矿工 / 跳跳 / 雪人。
##
##   godot --headless --path . res://test/fog_zombies_probe.tscn
##
## 只跑行为骨架，不看画面：炸匣清场、气球爆掉落回地面、矿工出土掉头、
## 跳跳撞高坚果崩断、雪人掉头逃跑。

var _map: BattleMap = null
var _lawn: Node = null
var _failed := 0


func _ready() -> void:
	var setting: BattleSceneSetting = null
	for item: BattleSceneSetting in BattleScenes.build_all():
		if item.id == BattleScenes.FOG:
			setting = item
			break
	if setting == null:
		Log.error("PROBE 找不到浓雾场景")
		get_tree().quit(1)
		return
	_map = load(setting.map_scene).instantiate() as BattleMap
	add_child(_map)
	_map.activate(setting)
	await get_tree().process_frame
	_lawn = _map.get_node("Lawn")

	## 小丑：倒计时压到 0.2 秒，旁边放一只普通僵尸当靶子
	var jack := _zombie(&"pvz:jack_in_the_box", 0, 300.0)
	var victim := _zombie(&"pvz:normal", 0, 360.0)
	jack.jackbox._run_left = 0.2
	## 气球：刚出场应抬 25 px；打光 20 点飞行血，1.5 秒后应落地
	var balloon := _zombie(&"pvz:balloon", 1, 300.0)
	_check("balloon 出场抬升", absf(balloon.animator.position.y - (-8.0)) < 1.0,
			"animator.y=%.1f" % balloon.animator.position.y)
	balloon.take_damage(DamageKeys.create(25, null))
	## 矿工：放到 x=120，省掉 11 秒挖地
	var digger := _zombie(&"pvz:digger", 2, 120.0)
	## 跳跳：前方放高坚果，等它崩断高跷
	_plant(&"pvz:tall_nut", 3, 3)
	var pogo := _zombie(&"pvz:pogo", 3, 420.0)
	## 雪人：把 15~20 秒压到 0.1 秒
	var yeti := _zombie(&"pvz:yeti", 4, 400.0)
	yeti.yeti._walk_left = 10.0

	await _wait(1.6)
	_check("小丑炸完消失", not is_instance_valid(jack), "valid=%s" % str(is_instance_valid(jack)))
	_check("小丑炸死同行僵尸", not victim.is_alive(), "hp=%d" % victim.health.current)
	_check("气球落地回地面", not balloon.is_flying()
			and is_zero_approx(balloon._body_offset_y)
			and absf(balloon.animator.position.y - 17.0) < 1.0,
			"flying=%s body=%.0f y=%.0f" % [str(balloon.is_flying()),
				balloon._body_offset_y, balloon.animator.position.y])
	_check("气球只掉飞行血", balloon.health.current == 265,
			"hp=%d" % balloon.health.current)
	_check("雪人掉头往右跑", yeti.is_walking_backwards() and yeti.facing > 0,
			"backwards=%s facing=%d" % [str(yeti.is_walking_backwards()), yeti.facing])

	await _wait(4.0)
	_check("矿工出土后掉头慢走", digger.facing > 0 and is_equal_approx(digger.walk.speed, 0.12),
			"facing=%d speed=%.2f phase=%d" % [digger.facing, digger.walk.speed, digger.digger._phase])
	_check("矿工已钻到左侧", digger.position.x < 120.0,
			"x=%.0f" % digger.position.x)
	_check("跳跳崩断高跷后恢复走速", not pogo.pogo.is_bouncing()
			and pogo.walk.speed > 0.2 and pogo.position.x < 380.0,
			"bouncing=%s speed=%.2f x=%.0f" % [str(pogo.pogo.is_bouncing()),
				pogo.walk.speed, pogo.position.x])

	Log.info("PROBE %s" % ("PASS" if _failed == 0 else "FAIL %d" % _failed))
	get_tree().quit(0 if _failed == 0 else 1)


func _check(label: String, ok: bool, detail: String) -> void:
	if not ok:
		_failed += 1
	Log.info("PROBE [%s] %s (%s)" % ["PASS" if ok else "FAIL", label, detail])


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
