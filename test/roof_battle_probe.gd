extends Node2D
## 屋顶探针（冒险 5-1）：真地图里验「花盆载体 / 屋顶必须先垫盆 / 蹦极偷植物」。
##
##   godot --headless --path . res://test/roof_battle_probe.tscn
##
## 不跑 BattleScreen（戴夫台词 / 选卡要点击，headless 会卡），只装 BattleManager：
##   1. 裸屋顶种豌豆 → 被拒（要先放花盆）；
##   2. 摆花盆后同格种豌豆 → 成功（`stack_level = 1`，花盆还在下面）；
##   3. 花盆上不能再叠花盆；
##   4. 放一只蹦极：它会选中豌豆那格，约 8 秒后把豌豆抓走，花盆留下。

const LEVEL_ID := &"pvz:adventure_05_01"
const POT_ID := &"pvz:flower_pot"
const PEA_ID := &"pvz:peashooter"
const TARGET_CELL := Vector2i(2, 2)

var _manager: BattleManager = null
var _failures := 0


func _ready() -> void:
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
	_finish()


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
