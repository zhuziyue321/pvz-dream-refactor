extends Node2D
## 屋顶探针（冒险 5-1 ~ 5-9）：真地图里验「花盆载体 / 屋顶必须先垫盆 / 蹦极偷植物 /
## 5-2~5-9 关卡数据 / 梯子僵尸架梯与爬梯」。
##
##   godot --headless --path . res://test/roof_battle_probe.tscn
##
## 不跑 BattleScreen（戴夫台词 / 选卡要点击，headless 会卡），只装 BattleManager：
##   1. 裸屋顶种豌豆 → 被拒（要先放花盆）；
##   2. 摆花盆后同格种豌豆 → 成功（`stack_level = 1`，花盆还在下面）；
##   3. 花盆上不能再叠花盆；
##   4. 放一只蹦极：它会选中豌豆那格，约 8 秒后把豌豆抓走，花盆留下；
##   5. 5-2~5-9 的关号 / 波数 / 允许出怪 / 奖励；
##   6. 5-3 放梯子僵尸：架梯 → 自己爬过坚果 → 普通僵尸也跟着爬过去，坚果不掉血；
##   7. 屋顶清洁车：没买时一辆不摆；买过之后每行一辆 `RoofCleaner`，按屋顶斜坡落位、碾僵尸。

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
	await _probe_bungee_drop()
	await _probe_roof_mower()
	_finish()


## 5-2~5-9 的静态数据（关号 / 波数 / 场景 / 允许出怪 / 奖励）
func _probe_level_data() -> void:
	var cases := [
		{"id": &"pvz:adventure_05_02", "level": 42, "waves": 20,
			"allowed": [&"pvz:bucket", &"pvz:pole_vaulter", &"pvz:bungee"]},
		{"id": &"pvz:adventure_05_03", "level": 43, "waves": 20,
			"allowed": [&"pvz:ladder"]},
		{"id": &"pvz:adventure_05_04", "level": 44, "waves": 30,
			"allowed": [&"pvz:football", &"pvz:pogo", &"pvz:ladder"]},
		{"id": &"pvz:adventure_05_05", "level": 45, "waves": 20,
			"allowed": [&"pvz:bucket", &"pvz:ladder"]},
		{"id": &"pvz:adventure_05_06", "level": 46, "waves": 20,
			"allowed": [&"pvz:catapult"]},
		{"id": &"pvz:adventure_05_07", "level": 47, "waves": 30,
			"allowed": [&"pvz:bungee", &"pvz:ladder", &"pvz:catapult"]},
		{"id": &"pvz:adventure_05_08", "level": 48, "waves": 20,
			"allowed": [&"pvz:gargantuar", &"pvz:imp"]},
		{"id": &"pvz:adventure_05_09", "level": 49, "waves": 30,
			"allowed": [&"pvz:bucket", &"pvz:jack_in_the_box", &"pvz:bungee",
				&"pvz:ladder", &"pvz:catapult", &"pvz:gargantuar", &"pvz:imp"]},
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
	_expect(LootAwards.award_plant_id(45) == &"pvz:garlic", "5-5 奖励是大蒜")
	var blitz := BattleLevels.create(ModLoader.registries, &"pvz:adventure_05_05")
	if blitz != null:
		_expect(blitz.conveyor_mode and not blitz.can_choose_cards, "5-5 是传送带关、不选卡")
		_expect(is_equal_approx(blitz.zombie_points_multiplier, 2.0), "5-5 出怪点数 ×2")
		_expect(blitz.conveyor_cards.has(&"pvz:flower_pot") and blitz.conveyor_cards.size() == 4,
			"5-5 传送带是花盆 / 大嘴花 / 南瓜头 / 樱桃 4 张")
	else:
		_fail("取不到关卡 5-5")
	_expect(LootAwards.award_plant_id(46) == &"pvz:umbrella_leaf", "5-6 奖励是叶子保护伞")
	_expect(LootAwards.award_plant_id(47) == &"pvz:marigold", "5-7 奖励是金盏花")
	_expect(LootAwards.award_plant_id(48) == &"pvz:melon_pult", "5-8 奖励是西瓜投手")
	_expect(LootAwards.adventure_loot(49) == LootRegistry.note_id(5), "5-9 奖励是第 5 张纸条")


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


## 5-5：蹦极空投 —— 被吊的僵尸落地前不显示，落地后显形并开走，蹦极升空退场
func _probe_bungee_drop() -> void:
	var level := BattleLevels.create(ModLoader.registries, &"pvz:adventure_05_05")
	var scene := BattleScenes.find(ModLoader.registries, level.scene_id) if level != null else null
	if level == null or scene == null:
		_fail("5-5 装配材料缺失")
		return
	var manager := BattleManager.new()
	manager.name = "BungeeBattleManager"
	add_child(manager)
	if not manager.setup(level, scene, 1, ModLoader.registries):
		_fail("5-5 战斗管理器装配失败")
		return
	var cell := Vector2i(5, 2)
	var carried := manager.spawn_zombie(&"pvz:normal", cell.y, 0.0, 10)
	if carried == null:
		_fail("5-5 被空投的僵尸没生成")
		return
	carried.visible = false
	carried.set_motion_hold(true)
	carried.set_eat_blocked(true)
	var bungee := manager.spawn_zombie(&"pvz:bungee", cell.y, 0.0, 10)
	if bungee == null or bungee.bungee == null:
		_fail("5-5 空投蹦极没生成 / 组件没挂")
		return
	bungee.bungee.setup_drop(carried, cell)
	await _wait(3.0)
	_expect(not carried.visible, "空投途中被吊的僵尸不显示")
	await _wait(1.4)
	_expect(carried.visible, "空投落地后僵尸显形")
	_expect(not carried.is_motion_held(), "空投落地后僵尸松开、开始走")
	var drop_x := manager.get_map().grid_to_pixel(cell.x, cell.y).x \
		- ZombieBungeeComponent.DROP_X_OFFSET
	_expect(absf(carried.position.x - drop_x) < 80.0,
		"僵尸落在目标列附近（x=%.1f / 期望 %.1f）" % [carried.position.x, drop_x])
	await _wait(1.0)
	_expect(not is_instance_valid(bungee) or not bungee.is_alive(), "空投完蹦极升空退场")

	var spawner := ZombieSpawner.new()
	spawner.name = "BungeeSpawner"
	add_child(spawner)
	if not spawner.setup(manager, ModLoader.registries):
		_fail("5-5 出怪执行器装配失败")
		return
	var made := level.spawn_wave_zombies(spawner, [&"pvz:normal", &"pvz:cone"], 5, false)
	await _wait(0.2)
	_expect(made.size() == 2, "普通波 2 只常规僵尸全部空投（%d）" % made.size())
	_expect(_count_zombies(manager, &"pvz:bungee") == 2, "普通波配 2 只空投蹦极")
	var flag_made := level.spawn_wave_zombies(spawner, [&"pvz:normal", &"pvz:flag"], 10, true)
	await _wait(0.2)
	_expect(flag_made.size() == 5, "非最终旗帜波整波只有 5 只（%d）" % flag_made.size())
	_expect(_count_zombies(manager, &"pvz:bungee") == 7, "旗帜波另加 5 只偷植物的蹦极")


## 屋顶清洁车：没买时一辆不摆；买过之后每行一辆、按斜坡落位、僵尸到车头就被碾倒
func _probe_roof_mower() -> void:
	var level := BattleLevels.create(ModLoader.registries, LEVEL_ID)
	var scene := BattleScenes.find(ModLoader.registries, level.scene_id) if level != null else null
	if level == null or scene == null:
		_fail("屋顶清洁车：装配材料缺失")
		return
	_expect(scene.has_lawn_mower, "屋顶场景允许摆车（买没买由用户档决定）")

	var without := BattleManager.new()
	without.name = "NoRoofCleanerManager"
	add_child(without)
	if not without.setup(level, scene, 1, ModLoader.registries):
		_fail("屋顶清洁车：未购买的管理器装配失败")
		return
	without.play_lawn_mower_intro()
	_expect(without.get_mower_for_lane(0) == null, "没买屋顶清洁车时屋顶一辆都不摆")

	var bought_level := BattleLevels.create(ModLoader.registries, LEVEL_ID)
	var manager := BattleManager.new()
	manager.name = "RoofCleanerManager"
	add_child(manager)
	if bought_level == null or not manager.setup(bought_level, scene, 1, ModLoader.registries):
		_fail("屋顶清洁车：已购买的管理器装配失败")
		return
	manager.roof_cleaner_owned = true
	manager.play_lawn_mower_intro()
	var mower := manager.get_mower_for_lane(2)
	_expect(mower != null and mower.roof_cleaner, "买过之后屋顶是 RoofCleaner")
	if mower == null:
		return
	_expect(manager.get_mower_for_lane(0) != null and manager.get_mower_for_lane(4) != null,
		"屋顶 5 行都摆了清洁车")
	_expect(mower.get_node_or_null("Animator") != null, "RoofCleaner 的 reanim 场景装上了")
	await _wait(0.8)
	_expect(mower.state == LawnMower.State.READY, "清洁车已经滚进待命位")
	var map := manager.get_map()
	var expected_y := map.get_zombie_y(LawnMower.STAND_X + 40.0, 2) + 23.0
	_expect(absf(mower.position.y - expected_y) < 1.0,
		"清洁车按屋顶斜坡落位（y=%.1f / 期望 %.1f）" % [mower.position.y, expected_y])

	## 僵尸受击框是 `position + (36, 0, 42, 115)`，摆到 -40 才压进车头那 50 px
	var zombie := manager.spawn_summoned_zombie(&"pvz:normal", 2, Vector2(-40.0, 0.0), 0)
	if zombie == null:
		_fail("屋顶清洁车：僵尸没生成")
		return
	await _wait(0.4)
	_expect(mower.state == LawnMower.State.TRIGGERED, "僵尸走到车头就发车")
	_expect(zombie.is_mowed(), "屋顶清洁车把这一行的僵尸碾倒")
	await _wait(1.4)
	_expect(not is_instance_valid(zombie) or not zombie.is_alive(), "被碾的僵尸退场")


func _count_zombies(manager: BattleManager, zombie_id: StringName) -> int:
	var count := 0
	for zombie in manager.get_zombies():
		if is_instance_valid(zombie) and zombie.is_alive() and zombie.id == zombie_id:
			count += 1
	return count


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
