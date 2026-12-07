extends Node2D
## 坚果愈合术探针：headless 里验「裂到 2/3 以下才能再种一次」这条判定。
##
##   godot --headless --path . res://test/first_aid_probe.tscn
##
## 只装 `BattleManager`（不走 `BattleScreen`）：买没买由 `wall_nut_first_aid_owned` 直接给，
## 卡槽每次重装一张卡并把冷却清零。逐项验：
##   1. 坚果裂到 2/3 以下：能再种，旧株退场、新株满血、同格只剩一株；
##   2. 坚果满血：不能种；
##   3. 坚果只掉一点血（还在 2/3 以上）：不能种；
##   4. 没买坚果愈合术：裂了也不能种；
##   5. 高坚果只能用高坚果修（坚果卡被拒）；
##   6. 南瓜头：裂了能换新壳，内层豌豆留下。

const LEVEL_ID := &"pvz:adventure_01_06"
const FIRST_AID := &"pvz:wall_nut_first_aid"

var _manager: BattleManager = null
var _failures := 0


func _ready() -> void:
	var level := BattleLevels.create(ModLoader.registries, LEVEL_ID)
	if level == null:
		Log.error("PROBE 取不到关卡 %s" % String(LEVEL_ID))
		get_tree().quit(1)
		return
	var scene := BattleScenes.find(ModLoader.registries, level.scene_id)
	_manager = BattleManager.new()
	_manager.name = "BattleManager"
	add_child(_manager)
	if not _manager.setup(level, scene, 6, ModLoader.registries):
		Log.error("PROBE 战斗管理器装配失败")
		get_tree().quit(1)
		return
	_manager.wall_nut_first_aid_owned = true
	Log.info("PROBE 关卡就绪 rows=%d" % _manager.get_row_count())

	await _check_cracked_repair()
	await _check_full_health()
	await _check_slightly_damaged()
	await _check_not_purchased()
	await _check_tall_nut_same_kind()
	await _check_pumpkin_keeps_inner()

	if _failures > 0:
		Log.error("PROBE 失败 %d 项" % _failures)
		get_tree().quit(1)
		return
	Log.info("PROBE 全部通过")
	get_tree().quit()


## 1. 裂开的坚果：能再种；旧株消失、新株满血
func _check_cracked_repair() -> void:
	_expect_card()
	var old := _manager.spawn_plant_at(&"pvz:wall_nut", 1, 1)
	old.health.apply_damage(1500)
	var old_health := old.get_health()
	_expect(old_health == 2500, "旧坚果应剩 2500 血")
	_expect(_manager.is_first_aid_target(old, &"pvz:wall_nut"), "裂开的坚果应可修")
	_expect(_manager.get_place_reject_reason(0, 1, 1).is_empty(), "裂开的坚果这一格应能种")
	var fresh := _manager.place_plant(0, 1, 1)
	_expect(fresh != null, "重建坚果应成功")
	if fresh == null:
		return
	_expect(not old.is_alive(), "旧坚果应退场")
	_expect(fresh.get_health() == 4000, "新坚果应满血")
	_expect(_manager.get_plant_at(1, 1) == fresh, "同一格最上层应是新坚果")
	_expect(_manager.get_plants_at(1, 1).size() == 1, "同一格只剩一株")
	Log.info("PROBE 1 裂开坚果修复：旧 %d → 新 %d" % [old_health, fresh.get_health()])


## 2. 满血的坚果：不能种
func _check_full_health() -> void:
	_expect_card()
	var nut := _manager.spawn_plant_at(&"pvz:wall_nut", 1, 2)
	_expect(not _manager.is_first_aid_target(nut, &"pvz:wall_nut"), "满血坚果不该算可修")
	_expect(not _manager.get_place_reject_reason(0, 1, 2).is_empty(), "满血坚果这一格应被拒")
	Log.info("PROBE 2 满血坚果：拒绝=%s"
		% _manager.get_place_reject_reason(0, 1, 2))


## 3. 只掉一点血（仍在 2/3 以上）：不能种
func _check_slightly_damaged() -> void:
	_expect_card()
	var nut := _manager.spawn_plant_at(&"pvz:wall_nut", 1, 3)
	nut.health.apply_damage(200)
	_expect(nut.get_health() == 3800, "轻伤坚果应剩 3800 血")
	_expect(not _manager.is_first_aid_target(nut, &"pvz:wall_nut"), "轻伤坚果不该算可修")
	_expect(not _manager.get_place_reject_reason(0, 1, 3).is_empty(), "轻伤坚果这一格应被拒")
	Log.info("PROBE 3 轻伤坚果（%d 血）：拒绝=%s"
		% [nut.get_health(), _manager.get_place_reject_reason(0, 1, 3)])


## 4. 没买坚果愈合术：裂了也不能种
func _check_not_purchased() -> void:
	_expect_card()
	var nut := _manager.spawn_plant_at(&"pvz:wall_nut", 2, 1)
	nut.health.apply_damage(1500)
	_manager.wall_nut_first_aid_owned = false
	_expect(not _manager.is_first_aid_target(nut, &"pvz:wall_nut"), "没买时不该算可修")
	var reason := _manager.get_place_reject_reason(0, 2, 1)
	_expect(not reason.is_empty(), "没买时这一格应被拒")
	_manager.wall_nut_first_aid_owned = true
	Log.info("PROBE 4 未购买：拒绝=%s" % reason)


## 5. 高坚果只能用高坚果修
func _check_tall_nut_same_kind() -> void:
	_expect_card()
	var tall := _manager.spawn_plant_at(&"pvz:tall_nut", 2, 2)
	tall.health.apply_damage(3000)
	_expect(_manager.is_first_aid_target(tall, &"pvz:tall_nut"), "裂开的高坚果应可修")
	_expect(not _manager.get_place_reject_reason(0, 2, 2).is_empty(), "坚果卡不该修高坚果")
	_expect_card(&"pvz:tall_nut")
	_expect(_manager.get_place_reject_reason(0, 2, 2).is_empty(), "高坚果卡应能修高坚果")
	var fresh := _manager.place_plant(0, 2, 2)
	_expect(fresh != null and fresh.id == &"pvz:tall_nut", "重建高坚果应成功")
	if fresh != null:
		_expect(fresh.get_health() == 8000, "新高坚果应满血")
	Log.info("PROBE 5 高坚果：坚果卡=%s / 高坚果卡=%s"
		% ["拒", "可种"])


## 6. 南瓜头：裂了换新壳，内层豌豆保留
func _check_pumpkin_keeps_inner() -> void:
	var inner := _manager.spawn_plant_at(&"pvz:peashooter", 3, 3)
	_expect_card(&"pvz:pumpkin")
	var shell := _manager.place_plant(0, 3, 3)
	_expect(shell != null and shell.id == &"pvz:pumpkin", "南瓜头应能罩在豌豆上")
	if shell == null:
		return
	shell.health.apply_damage(1500)
	_expect_card(&"pvz:pumpkin")
	_expect(_manager.get_place_reject_reason(0, 3, 3).is_empty(), "裂开的南瓜头应能换壳")
	var fresh := _manager.place_plant(0, 3, 3)
	_expect(fresh != null and fresh.id == &"pvz:pumpkin", "换新壳应成功")
	_expect(not shell.is_alive(), "旧南瓜头应退场")
	_expect(inner.is_alive() and _manager.get_plants_at(3, 3).size() == 2, "内层豌豆应留下")
	Log.info("PROBE 6 南瓜头：新壳=%s 豌豆存活=%s 同格 %d 株"
		% [str(fresh != null), str(inner.is_alive()), _manager.get_plants_at(3, 3).size()])


## 装一张卡：清冷却、给足阳光
func _expect_card(plant_id: StringName = &"pvz:wall_nut") -> void:
	var card := CardRegistry.find(ModLoader.registries, plant_id)
	if card == null:
		Log.error("PROBE 找不到卡 %s" % String(plant_id))
		_failures += 1
		return
	_manager.seed_bank.setup([card], 2000)
	_manager.seed_bank.packets[0].cooldown_left = 0.0


func _expect(condition: bool, what: String) -> void:
	if condition:
		return
	_failures += 1
	Log.error("PROBE 断言失败：%s" % what)
