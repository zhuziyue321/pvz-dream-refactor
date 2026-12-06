extends Node2D
## 屋顶探针（冒险 5-1 ~ 5-4）：真地图里验「花盆载体 / 屋顶必须先垫盆 / 蹦极偷植物 /
## 5-2~5-4 关卡数据 / 梯子僵尸架梯与爬梯」。
##
##   godot --headless --path . res://test/roof_battle_probe.tscn
##
## 不跑 BattleScreen（戴夫台词 / 选卡要点击，headless 会卡），只装 BattleManager：
##   1. 裸屋顶种豌豆 → 被拒（要先放花盆）；
##   2. 摆花盆后同格种豌豆 → 成功（`stack_level = 1`，花盆还在下面）；
##   3. 花盆上不能再叠花盆；
##   4. 放一只蹦极：它会选中豌豆那格，约 8 秒后把豌豆抓走，花盆留下；
##   5. 5-2~5-4 的关号 / 波数 / 允许出怪 / 奖励；
##   6. 5-3 放梯子僵尸：架梯 → 自己爬过坚果 → 普通僵尸也跟着爬过去，坚果不掉血。

const LEVEL_ID := &"pvz:adventure_05_01"
const POT_ID := &"pvz:flower_pot"
const PEA_ID := &"pvz:peashooter"
const WALL_NUT_ID := &"pvz:wall_nut"
const TARGET_CELL := Vector2i(2, 2)

var _manager: BattleManager = null
var _failures := 0


func _ready() -> void:
	_probe_level_data()
	var level := BattleLevels.create(ModLoader.registries, LEVEL_ID)
	if level == null:
		_fail("取不到关卡 5-1")
		return
	_expect(level.adventure_level == 41 and level.wave_count == 10, "5-1 是第 41 关 / 10 波")
	_expect(level.allowed_zombies.has(&"pvz:bungee"), "5-1 允许蹦极")
	_expect(LootAwards.award_plant_id(41) == POT_ID, "5-1 首通奖励是花盆")
	var scene := BattleScenes.find(ModLoader.registries, level.scene_id)
	_manager = BattleManager.new()
	_manager.name = "BattleManager"
	add_child(_manager)
	if not _manager.setup(level, scene, 1, ModLoader.registries):
		_fail("战斗管理器装配失败")
		return
	var map := _manager.get_map()
	if map == null or not map.needs_flower_pot():
		_fail("5-1 地图不是屋顶 / needs_flower_pot=false")
		return
	_manager.seed_bank.sun = 2000
	var pea_card := _find_card(PEA_ID)
	if pea_card < 0:
		_fail("卡槽里没有豌豆射手卡")
		return

	var bare := _manager.get_place_reject_reason(pea_card, TARGET_CELL.y, TARGET_CELL.x)
	_expect(not bare.is_empty() and bare.contains("花盆"), "裸屋顶拒绝种豌豆（%s）" % bare)

	var pot := _manager.spawn_plant_at(POT_ID, TARGET_CELL.y, TARGET_CELL.x)
	_expect(pot != null and pot.is_carrier(), "花盆能摆在裸屋顶且是载体")
	var reason := _manager.get_place_reject_reason(pea_card, TARGET_CELL.y, TARGET_CELL.x)
	_expect(reason.is_empty(), "花盆上能种豌豆（%s）" % reason)

	var second := _manager.spawn_plant_at(POT_ID, TARGET_CELL.y, TARGET_CELL.x)
	_expect(second == null, "花盆上不能再叠花盆")

	var pea := _manager.place_plant(pea_card, TARGET_CELL.y, TARGET_CELL.x)
	_expect(pea != null and pea.stack_level == 1, "豌豆种在花盆上层（stack_level=1）")
	if pea == null:
		_finish()
		return

	var bungee := _manager.spawn_zombie(&"pvz:bungee", 0, 0.0, 10)
	_expect(bungee != null and bungee.bungee != null, "蹦极组件已挂上")
	if bungee == null or bungee.bungee == null:
		_finish()
		return
	await _wait(4.3)
	_expect(bungee.bungee.target_cell == TARGET_CELL,
		"蹦极选中豌豆那格（%s）" % str(bungee.bungee.target_cell))
	await _wait(5.2)
	_expect(not is_instance_valid(pea), "蹦极把豌豆抓走了")
	_expect(_manager.get_plant_at(TARGET_CELL.y, TARGET_CELL.x) != null,
		"花盆留在原地")
	_expect(not is_instance_valid(bungee) or not bungee.is_alive(), "蹦极升空后退场")
	await _probe_ladder()
	_finish()


## 5-2~5-4 的静态数据（关号 / 波数 / 场景 / 允许出怪 / 奖励）
func _probe_level_data() -> void:
	var cases := [
		{"id": &"pvz:adventure_05_02", "level": 42, "waves": 20,
			"allowed": [&"pvz:bucket", &"pvz:pole_vaulter", &"pvz:bungee"]},
		{"id": &"pvz:adventure_05_03", "level": 43, "waves": 20,
			"allowed": [&"pvz:ladder"]},
		{"id": &"pvz:adventure_05_04", "level": 44, "waves": 30,
			"allowed": [&"pvz:football", &"pvz:pogo", &"pvz:ladder"]},
	]
	for item: Dictionary in cases:
		var level := BattleLevels.create(ModLoader.registries, item["id"])
		if level == null:
			_fail("取不到关卡 %s" % String(item["id"]))
			continue
		_expect(level.adventure_level == int(item["level"]) \
				and level.wave_count == int(item["waves"]), "%s 关号 / 波数" % level.display_name)
		_expect(level.scene_id == BattleScenes.ROOF, "%s 是屋顶" % level.display_name)
		for zombie_id: StringName in item["allowed"]:
			_expect(level.allowed_zombies.has(zombie_id),
				"%s 允许 %s" % [level.display_name, String(zombie_id)])
	_expect(LootAwards.award_plant_id(42) == &"pvz:kernel_pult", "5-2 奖励是玉米投手")
	_expect(LootAwards.award_plant_id(43) == &"pvz:coffee_bean", "5-3 奖励是咖啡豆")
	_expect(LootAwards.adventure_loot(44) == LootRegistry.WATERING_CAN, "5-4 奖励是洒水壶")


## 5-3：梯子僵尸架梯 → 自己翻过坚果 → 普通僵尸也跟着翻，坚果不掉血
func _probe_ladder() -> void:
	var level := BattleLevels.create(ModLoader.registries, &"pvz:adventure_05_03")
	var scene := BattleScenes.find(ModLoader.registries, level.scene_id) if level != null else null
	if level == null or scene == null:
		_fail("5-3 装配材料缺失")
		return
	var manager := BattleManager.new()
	manager.name = "LadderBattleManager"
	add_child(manager)
	if not manager.setup(level, scene, 1, ModLoader.registries):
		_fail("5-3 战斗管理器装配失败")
		return
	var nut := manager.spawn_plant_at(WALL_NUT_ID, TARGET_CELL.y, TARGET_CELL.x)
	if nut == null:
		_fail("5-3 坚果没摆上")
		return
	var nut_rect := nut.get_collision_rect()
	var health_before := nut.get_health()

	var ladder_zombie := manager.spawn_zombie(&"pvz:ladder", TARGET_CELL.y, 0.0, 10)
	if ladder_zombie == null or ladder_zombie.ladder == null:
		_fail("梯子僵尸没生成 / 组件没挂")
		return
	_expect(ladder_zombie.get_shield_health() == 500, "梯子僵尸带 500 梯盾")
	_place_at(ladder_zombie, manager, nut_rect.position.x - 15.0)
	await _wait(2.6)
	_expect(manager.has_ladder_at(TARGET_CELL.y, TARGET_CELL.x), "梯子已经架在坚果那格")
	_expect(manager.get_battlefield().get_node_or_null("Ladder_2_2") != null,
		"场上出现梯子节点")
	_expect(ladder_zombie.get_shield_health() == 0, "架梯后梯盾摘掉")
	_expect(nut.is_alive(), "架梯没把坚果吃掉")

	await _wait(2.4)
	_expect(ladder_zombie.position.x < nut_rect.position.x - 40.0,
		"梯子僵尸从梯子上翻过坚果（x=%.1f）" % ladder_zombie.position.x)
	_expect(nut.get_health() == health_before, "梯子僵尸没啃坚果（%d）" % nut.get_health())

	var normal := manager.spawn_zombie(&"pvz:normal", TARGET_CELL.y, 0.0, 10)
	if normal == null:
		_fail("普通僵尸没生成")
		return
	_place_at(normal, manager, nut_rect.position.x - 15.0)
	await _wait(2.2)
	_expect(normal.position.x < nut_rect.position.x - 40.0,
		"普通僵尸跟着梯子翻过坚果（x=%.1f）" % normal.position.x)
	_expect(nut.get_health() == health_before, "普通僵尸也没啃坚果（%d）" % nut.get_health())


## 把僵尸挪到指定 x，并按屋顶斜坡补 y（只用于探针缩短走近的时间）
func _place_at(zombie: Zombie, manager: BattleManager, x: float) -> void:
	zombie.position.x = x
	var map := manager.get_map()
	if map != null:
		zombie.position.y = map.get_zombie_y(x, zombie.lane)


func _find_card(plant_id: StringName) -> int:
	for index in _manager.seed_bank.packets.size():
		var card := _manager.seed_bank.get_card(index)
		if card != null and card.plant_id == plant_id:
			return index
	return -1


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
