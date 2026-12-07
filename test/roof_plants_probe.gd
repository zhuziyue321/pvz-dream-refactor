extends Node2D
## 屋顶植物探针（卷心菜 / 玉米 / 西瓜 / 大蒜 / 萝卜伞 / 金盏花）。
##
##   godot --headless --path . res://test/roof_plants_probe.tscn
##
## 只装 `BattleManager`（不跑 BattleScreen），验运行时行为：
##   1. 卷心菜投手：抛物线打到同行僵尸，40 点；
##   2. 黄油：落点定身 4 秒、动画停住，到点恢复；
##   3. 西瓜：主目标 80、旁边 26（同行 1/3 溅射）；
##   4. 大蒜：僵尸咬一口后换到相邻行，大蒜还活着；
##   5. 萝卜伞：蹦极落到保护圈里直接被弹走，植物没丢；
##   6. 金盏花：到点发一枚钱事件；
##   7. 水生植物不能种在花盆上。

const LEVEL_ID := &"pvz:adventure_05_01"
const POT_ID := &"pvz:flower_pot"
const CABBAGE_ID := &"pvz:cabbage_pult"
const KERNEL_ID := &"pvz:kernel_pult"
const MELON_ID := &"pvz:melon_pult"
const GARLIC_ID := &"pvz:garlic"
const UMBRELLA_ID := &"pvz:umbrella_leaf"
const MARIGOLD_ID := &"pvz:marigold"
const GATLING_ID := &"pvz:gatling_pea"
const LILY_ID := &"pvz:lily_pad"

var _manager: BattleManager = null
var _failures := 0
var _coin_events: Array[Dictionary] = []


func _ready() -> void:
	var level := BattleLevels.create(ModLoader.registries, LEVEL_ID)
	var scene := BattleScenes.find(ModLoader.registries, level.scene_id) if level != null else null
	if level == null or scene == null:
		_fail("5-1 关卡 / 场景取不到")
		return
	_manager = BattleManager.new()
	_manager.name = "BattleManager"
	add_child(_manager)
	if not _manager.setup(level, scene, 1, ModLoader.registries):
		_fail("战斗管理器装配失败")
		return
	if _manager.get_map() == null or not _manager.get_map().needs_flower_pot():
		_fail("5-1 不是屋顶")
		return
	_install_cards()
	## 探针不跑 BattleScreen，命中判定层要自己装一份
	var collision := BulletCollision.new()
	collision.name = "BulletCollision"
	add_child(collision)
	collision.setup(_manager)
	await _probe_aquatic_on_pot()
	await _probe_cabbage()
	await _probe_butter()
	await _probe_melon()
	await _probe_garlic()
	await _probe_umbrella()
	await _probe_marigold()
	_finish()


## 把屋顶植物都塞进卡槽（探针不点卡，只借 `place_plant()` 的叠种规则）
func _install_cards() -> void:
	var cards: Array[CardDef] = []
	for id: StringName in [POT_ID, CABBAGE_ID, KERNEL_ID, MELON_ID, GARLIC_ID,
			UMBRELLA_ID, MARIGOLD_ID, GATLING_ID, LILY_ID]:
		var def := PlantRegistry.find(ModLoader.registries, id)
		if def == null:
			_fail("植物表里没有 %s" % String(id))
			continue
		cards.append(CardDef.from_plant_def(def))
	_manager.seed_bank.setup(cards, 9999)
	for packet: SeedPacketState in _manager.seed_bank.packets:
		packet.cooldown_left = 0.0


func _probe_aquatic_on_pot() -> void:
	var pot := _place((POT_ID), 0, 0)
	_expect(pot != null, "花盆摆在裸屋顶")
	var reason := _manager.get_place_reject_reason(_find_card(LILY_ID), 0, 0)
	_expect(reason.contains("水生"), "莲叶不能种在花盆上（%s）" % reason)


func _probe_cabbage() -> void:
	var lane := 1
	var pot := _place((POT_ID), lane, 1)
	var cabbage := _place((CABBAGE_ID), lane, 1)
	_expect(pot != null and cabbage != null and cabbage.stack_level == 1,
		"卷心菜种在花盆上（stack=1）")
	if cabbage == null:
		return
	var zombie := _spawn_at(lane, 560.0)
	if zombie == null:
		_fail("卷心菜测试没生成僵尸")
		return
	var before := zombie.get_health()
	await _wait(5.5)
	_expect(before - zombie.get_health() >= 40,
		"卷心菜抛物线命中（%d → %d）" % [before, zombie.get_health()])


func _probe_butter() -> void:
	var lane := 2
	var zombie := _spawn_at(lane, 500.0)
	if zombie == null:
		_fail("黄油测试没生成僵尸")
		return
	var from := Vector2(300.0, _manager.get_map().get_zombie_y(300.0, lane) - 20.0)
	_fire_lobbed(&"pvz:butter", lane, from, zombie)
	await _wait(1.4)
	_expect(zombie.is_buttered(), "黄油把僵尸定住")
	_expect(zombie.get_health() == 230, "黄油 40 点（%d）" % zombie.get_health())
	var x_before := zombie.position.x
	await _wait(1.0)
	_expect(absf(zombie.position.x - x_before) < 1.0, "定身期间不前进")
	await _wait(4.8)
	_expect(not zombie.is_buttered(), "4 秒后黄油解除")
	_expect(zombie.position.x < x_before - 5.0, "解除后继续走（x=%.1f）" % zombie.position.x)


func _probe_melon() -> void:
	var lane := 3
	var front := _spawn_at(lane, 560.0)
	var back := _spawn_at(lane, 585.0)
	if front == null or back == null:
		_fail("西瓜测试没生成僵尸")
		return
	var from := Vector2(300.0, _manager.get_map().get_zombie_y(300.0, lane) - 30.0)
	_fire_lobbed(&"pvz:melon", lane, from, front)
	await _wait(1.5)
	_expect(front.get_health() == 190, "西瓜主目标 80（%d）" % front.get_health())
	_expect(back.get_health() == 244, "西瓜溅射 26（%d）" % back.get_health())


func _probe_garlic() -> void:
	var lane := 4
	var pot := _place((POT_ID), lane, 3)
	var garlic := _place((GARLIC_ID), lane, 3)
	_expect(pot != null and garlic != null, "大蒜种在花盆上")
	if garlic == null:
		return
	var anchor := garlic.position
	var zombie := _spawn_at(lane, anchor.x + 20.0)
	if zombie == null:
		_fail("大蒜测试没生成僵尸")
		return
	await _wait(3.4)
	_expect(zombie.lane != lane, "僵尸被大蒜赶到相邻行（%d）" % zombie.lane)
	_expect(garlic.is_alive(), "大蒜没被吃完")


func _probe_umbrella() -> void:
	var lane := 4
	_place((POT_ID), lane, 5)
	var umbrella := _place((UMBRELLA_ID), lane, 5)
	_place((POT_ID), lane, 6)
	var pea := _place((GATLING_ID), lane, 6)
	_expect(umbrella != null and pea != null, "萝卜伞 + 机枪射手就位")
	if pea == null:
		return
	var bungee := _manager.spawn_zombie(&"pvz:bungee", 0, 0.0, 10)
	_expect(bungee != null, "蹦极已生成")
	if bungee == null:
		return
	await _wait(8.8)
	_expect(is_instance_valid(pea) and pea.is_alive(), "蹦极被萝卜伞弹走，植物还在")
	_expect(not is_instance_valid(bungee) or not bungee.is_alive(), "蹦极升空退场")


func _probe_marigold() -> void:
	var lane := 0
	var pot := _place((POT_ID), lane, 7)
	var marigold := _place((MARIGOLD_ID), lane, 7)
	_expect(pot != null and marigold != null, "金盏花种在花盆上")
	if marigold == null or marigold.behavior == null:
		return
	_coin_events.clear()
	ModLoader.events.subscribe(CoreEvents.BATTLE_COIN_SPAWN_REQUESTED, _on_coin)
	marigold.behavior._countdown = 0.05
	await _wait(0.4)
	_expect(_coin_events.size() == 1, "金盏花冒了一枚钱（%d）" % _coin_events.size())
	if _coin_events.size() > 0:
		var kind := StringName(_coin_events[0].get("kind", &""))
		_expect(kind == &"silver" or kind == &"gold", "币种合法（%s）" % String(kind))
	ModLoader.events.unsubscribe(CoreEvents.BATTLE_COIN_SPAWN_REQUESTED, _on_coin)


func _on_coin(payload: Dictionary) -> void:
	_coin_events.append(payload.duplicate())


## 直接放一颗抛物线子弹（不借植物开火，瞄准 / 定身两件事分开验）
func _fire_lobbed(bullet_id: StringName, lane: int, from: Vector2, target: Zombie) -> void:
	var bullet := BulletRegistry.create(ModLoader.registries, bullet_id,
		Entity.Faction.PLANT, null)
	if bullet == null:
		_fail("子弹 %s 建不出来" % String(bullet_id))
		return
	bullet.set_cell(lane)
	_manager.get_battlefield().add_child(bullet)
	var map := _manager.get_map()
	var origin_ground := map.get_zombie_y(from.x, lane)
	var ground := func(x: float) -> float:
		return map.get_zombie_y(x, lane) - origin_ground
	var aim := target.get_zombie_rect()
	aim.position.x -= target.get_walk_speed_per_second() * Bullet.LOB_FLIGHT_SECONDS
	bullet.launch_lobbed(from, aim, ground)


func _spawn_at(lane: int, x: float) -> Zombie:
	var zombie := _manager.spawn_zombie(&"pvz:normal", lane, 0.0, 10)
	if zombie == null:
		return null
	zombie.position.x = x
	zombie.position.y = _manager.get_map().get_zombie_y(x, lane)
	return zombie


## 种一张卡并把冷却清零（探针连续摆多株，不等真实冷却）
func _place(plant_id: StringName, lane: int, col: int) -> Plant:
	var index := _find_card(plant_id)
	if index >= 0:
		_manager.seed_bank.packets[index].cooldown_left = 0.0
	var plant := _manager.place_plant(index, lane, col)
	if index >= 0:
		_manager.seed_bank.packets[index].cooldown_left = 0.0
	return plant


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


func _finish() -> void:
	Log.info("PROBE done failures=%d" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)

