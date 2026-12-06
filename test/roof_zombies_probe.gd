extends Node2D
## 屋顶僵尸探针（冒险 5-x）：真地图里验「投石车扔篮球打植物 / 巨人砸扁一格植物 /
## 巨人半血投小鬼落地行走」。
##
##   godot --headless --path . res://test/roof_zombies_probe.tscn
##
## 不跑 BattleScreen，只装 BattleManager（同 `roof_battle_probe.gd`）。

const LEVEL_ID := &"pvz:adventure_05_01"
const POT_ID := &"pvz:flower_pot"
const PEA_ID := &"pvz:peashooter"

var _manager: BattleManager = null
var _failures := 0


func _ready() -> void:
	await _probe_catapult()
	await _probe_gargantuar()
	await _probe_imp_throw()
	_finish()


## 每段探针换一套干净的管理器（卡槽冷却 / 场地都不互相干扰）
func _new_manager() -> bool:
	if _manager != null and is_instance_valid(_manager):
		_manager.queue_free()
	var level := BattleLevels.create(ModLoader.registries, LEVEL_ID)
	var scene := BattleScenes.find(ModLoader.registries, level.scene_id) if level != null else null
	if level == null or scene == null:
		_fail("取不到 5-1 关卡 / 场景")
		return false
	_manager = BattleManager.new()
	_manager.name = "BattleManager"
	add_child(_manager)
	if not _manager.setup(level, scene, 1, ModLoader.registries):
		_fail("战斗管理器装配失败")
		return false
	_manager.seed_bank.sun = 5000
	## 子弹命中层平时由 BattleScreen 装；探针里自己补一层
	var collision := BulletCollision.new()
	collision.name = "BulletCollision"
	add_child(collision)
	collision.setup(_manager)
	return true


func _probe_catapult() -> void:
	if not await _new_manager():
		return
	var plant := _spawn_on_pot()
	if plant == null:
		_fail("投石车：豌豆没摆上")
		return
	var plant_rect := plant.get_collision_rect()
	var health_before := plant.get_health()
	var catapult := _manager.spawn_zombie(&"pvz:catapult", plant.lane, 0.0, 10)
	if catapult == null or catapult.catapult == null:
		_fail("投石车没生成 / 组件没挂")
		return
	_place_at(catapult, minf(plant_rect.position.x + 320.0, 640.0))
	await _wait(0.9)
	_expect(_count_bullets(&"pvz:basketball") > 0, "投石车把篮球扔出来了")
	await _wait(2.4)
	_expect(plant.get_health() <= health_before - 75,
			"篮板砸中豌豆（%d → %d）" % [health_before, plant.get_health()])
	catapult.queue_free()
	await _wait(0.2)


func _probe_gargantuar() -> void:
	if not await _new_manager():
		return
	var plant := _spawn_on_pot()
	if plant == null:
		_fail("巨人：豌豆没摆上")
		return
	var plant_rect := plant.get_collision_rect()
	var gargantuar := _manager.spawn_zombie(&"pvz:gargantuar", plant.lane, 0.0, 10)
	if gargantuar == null or gargantuar.gargantuar == null:
		_fail("巨人没生成 / 组件没挂")
		return
	_place_at(gargantuar, plant_rect.position.x + plant_rect.size.x + 25.0)
	await _wait(2.2)
	_expect(not is_instance_valid(plant) or not plant.is_alive(), "巨人把豌豆砸扁了")
	if is_instance_valid(gargantuar):
		gargantuar.queue_free()
	await _wait(0.2)


## 半血巨人在屋顶投小鬼：`mPosX - 360 > 40` 才投；小鬼抛物线落地后接走路
func _probe_imp_throw() -> void:
	if not await _new_manager():
		return
	var gargantuar := _manager.spawn_zombie(&"pvz:gargantuar", 3, 0.0, 10)
	if gargantuar == null or gargantuar.gargantuar == null:
		_fail("投掷：巨人没生成")
		return
	_place_at(gargantuar, 760.0)
	gargantuar.health.current = gargantuar.get_max_health() / 3
	var before := _count_zombies(&"pvz:imp")
	await _wait(3.2)
	_expect(_count_zombies(&"pvz:imp") > before, "半血巨人把小鬼扔出来了")
	await _wait(4.0)
	var imp := _find_zombie(&"pvz:imp")
	if imp == null or imp.imp == null:
		_fail("小鬼没留在场上")
		return
	_expect(not imp.imp.is_busy(), "小鬼已经落地")
	var map := _manager.get_map()
	if map != null:
		var ground := map.get_zombie_y(imp.position.x, imp.lane)
		_expect(absf(imp.position.y - ground) < 2.0,
				"落地后回到地面（y=%.1f / 地面 %.1f）" % [imp.position.y, ground])


func _spawn_on_pot() -> Plant:
	var card := _find_card(PEA_ID)
	if card < 0:
		return null
	for lane in _manager.get_row_count():
		for col in 5:
			if _manager.get_plant_at(lane, col) != null:
				continue
			var pot := _manager.spawn_plant_at(POT_ID, lane, col)
			if pot == null:
				continue
			return _manager.place_plant(card, lane, col)
	return null


func _find_card(plant_id: StringName) -> int:
	for index in _manager.seed_bank.packets.size():
		var packet := _manager.seed_bank.get_card(index)
		if packet != null and packet.plant_id == plant_id:
			return index
	return -1


func _place_at(zombie: Zombie, x: float) -> void:
	zombie.position.x = x
	var map := _manager.get_map()
	if map != null:
		zombie.position.y = map.get_zombie_y(x, zombie.lane)


func _count_bullets(bullet_id: StringName) -> int:
	var count := 0
	for child: Node in _manager.get_battlefield().get_children():
		var bullet := child as Bullet
		if bullet != null and bullet.definition != null and bullet.definition.id == bullet_id:
			count += 1
	return count


func _count_zombies(zombie_id: StringName) -> int:
	var count := 0
	for zombie: Zombie in _manager.get_zombies():
		if zombie.definition != null and zombie.definition.id == zombie_id:
			count += 1
	return count


func _find_zombie(zombie_id: StringName) -> Zombie:
	for zombie: Zombie in _manager.get_zombies():
		if zombie.definition != null and zombie.definition.id == zombie_id:
			return zombie
	return null


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _expect(ok: bool, label: String) -> void:
	if ok:
		Log.info("PROBE OK   %s" % label)
	else:
		_failures += 1
		Log.error("PROBE FAIL %s" % label)


func _fail(label: String) -> void:
	_failures += 1
	Log.error("PROBE FAIL %s" % label)
	_finish()


func _finish() -> void:
	Log.info("PROBE done failures=%d" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)
