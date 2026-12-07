extends Node2D
## 植物僵尸实战探针（临时）：白天前院验六种植物头的挂载与行为骨架。
##
##   godot --headless --path . res://test/zombotany_probe.tscn
##
## 只跑行为，不看画面：豌豆发弹、坚果裂纹 / 掉壳、辣椒炸行、窝瓜起跳砸植物。

var _map: BattleMap = null
var _lawn: Node = null
var _failed := 0
var _pea_bullet_seen := false
var _watchdog_at := 0


## 兜底：探针卡住（帧还在跑但 case 没走完）就在 180 秒后退出
func _process(_delta: float) -> void:
	if _watchdog_at > 0 and Time.get_ticks_msec() > _watchdog_at:
		Log.error("PROBE watchdog timeout")
		get_tree().quit(2)


func _ready() -> void:
	_watchdog_at = Time.get_ticks_msec() + 180000
	Log.info("PROBE begin")
	var setting: BattleSceneSetting = null
	for item: BattleSceneSetting in BattleScenes.build_all():
		if item.id == BattleScenes.FRONT_DAY:
			setting = item
			break
	if setting == null:
		Log.error("PROBE 找不到白天前院场景")
		get_tree().quit(1)
		return
	_map = load(setting.map_scene).instantiate() as BattleMap
	add_child(_map)
	_map.activate(setting)
	await get_tree().process_frame
	_lawn = _map.get_node("Lawn")

	## 六种头都建得出来，且头都挂上了
	var ids: Array[StringName] = [&"pvz:pea_head", &"pvz:wallnut_head", &"pvz:jalapeno_head",
		&"pvz:gatling_head", &"pvz:tallnut_head", &"pvz:squash_head"]
	for index in ids.size():
		var zombie := _zombie(ids[index], index % 5, 620.0)
		if zombie == null:
			_check("建出 %s" % String(ids[index]), false, "null")
			continue
		_check("%s 挂上植物头" % String(ids[index]),
				zombie.zombotany != null and zombie.zombotany._attach != null,
				"component=%s" % str(zombie.zombotany != null))
		zombie.free()

	## 豌豆头：一轮 150 tick 打一发；headless 一帧只推一两个 tick，把倒计时压到 3 tick 再等
	var pea := _zombie(&"pvz:pea_head", 0, 600.0)
	pea.zombotany._phase_ticks = 3
	## 坚果头：先把壳打到第二档裂纹，再打空
	var nut := _zombie(&"pvz:wallnut_head", 1, 600.0)
	nut.take_damage(DamageKeys.create(800, null))
	await get_tree().process_frame
	var cracked_after_first := nut.zombotany._cracked_index
	nut.take_damage(DamageKeys.create(400, null))
	_check("坚果头两档裂纹换图", cracked_after_first == 2,
			"index=%d" % cracked_after_first)
	_check("坚果壳打空后头消失", nut.zombotany._attach == null and nut.is_alive(),
			"alive=%s" % str(nut.is_alive()))

	## 辣椒头：倒计时压到 1.2 秒，本行放一株植物
	var jalapeno_plant := _plant(&"pvz:wall_nut", 1, 2)
	var jalapeno := _zombie(&"pvz:jalapeno_head", 2, 500.0)
	jalapeno.zombotany._phase_ticks = 20

	## 窝瓜头：贴着植物站，让啃食立刻触发
	var squash_plant := _plant(&"pvz:wall_nut", 4, 3)
	var squash := _zombie(&"pvz:squash_head", 3, squash_plant.position.x + 25.0)
	if squash != null:
		squash.walk.speed = 1.0

	## 旗波开关：关掉普僵补齐后，旗帜波里不该出现普通 / 旗帜僵尸
	var plan := ZombieWaves.build_wave(ModLoader.registries,
			[&"pvz:pea_head", &"pvz:wallnut_head"] as Array[StringName],
			0, 1, 3, true, 20, null, 1.0, false, {"flag_wave_plain": false})
	_check("旗帜波不补普僵 / 旗手", not plan.has(&"pvz:normal") and not plan.has(&"pvz:flag")
			and not plan.is_empty(), "plan=%s" % str(plan))

	## 边等边看豌豆弹（headless 一帧只推一两个 tick，按墙钟给足 30 秒）
	var deadline := Time.get_ticks_msec() + 30000
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		if _has_pea_bullet():
			_pea_bullet_seen = true
			break
	_check("豌豆头打出僵尸豌豆", _pea_bullet_seen, "seen=%s" % str(_pea_bullet_seen))
	## 辣椒：倒计时压到 20 tick，等它炸完（炸完本行植物没了、自己也死）
	deadline = Time.get_ticks_msec() + 30000
	while Time.get_ticks_msec() < deadline and _alive(jalapeno_plant):
		await get_tree().process_frame
	_check("辣椒头炸完自己死", not _alive(jalapeno), "alive=%s" % str(_alive(jalapeno)))
	_check("辣椒烧掉本行植物", not _alive(jalapeno_plant),
			"alive=%s" % str(_alive(jalapeno_plant)))

	## 窝瓜：headless 一帧只推一两个 tick，三段（起跳 95 / 下落 10 / 自毁 100）全快进，
	## 只验「啃到就起跳 → 压格 → 自己死」这条链，tick 数本身以常量 + 文档为准
	## 被压扁的植物 500 tick 后会自己 free，所以边等边记结果，别等完再读
	var squished := false
	deadline = Time.get_ticks_msec() + 30000
	while Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
		if is_instance_valid(squash_plant) and squash_plant.is_squished():
			squished = true
			break
		if not _alive(squash):
			break
		if squash.zombotany._phase > 0:
			squash.zombotany._phase_ticks = mini(squash.zombotany._phase_ticks, 3)
	_check("窝瓜压扁目标格植物", squished, "squished=%s" % str(squished))
	deadline = Time.get_ticks_msec() + 30000
	while Time.get_ticks_msec() < deadline and _alive(squash):
		await get_tree().process_frame
		if _alive(squash) and squash.zombotany._phase > 0:
			squash.zombotany._phase_ticks = mini(squash.zombotany._phase_ticks, 3)
	_check("窝瓜自毁", not _alive(squash), "alive=%s" % str(_alive(squash)))

	if pea != null and is_instance_valid(pea):
		pea.queue_free()

	Log.info("PROBE %s" % ("PASS" if _failed == 0 else "FAIL %d" % _failed))
	get_tree().quit(0 if _failed == 0 else 1)


func _has_pea_bullet() -> bool:
	return _count_bullets(self, &"pvz:zombie_pea") > 0


func _count_bullets(node: Node, bullet_id: StringName = &"") -> int:
	var total := 0
	for child: Node in node.get_children():
		var bullet := child as Bullet
		if bullet != null:
			if bullet_id == &"" or (bullet.definition != null
					and bullet.definition.id == bullet_id):
				total += 1
		if child.get_child_count() > 0:
			total += _count_bullets(child, bullet_id)
	return total


## 死透的僵尸会被 `die()` 收走，读字段前先确认对象还活着。
## 参数刻意不标 `Node`：已经 free 的引用传进带类型的参数会直接报类型错
func _alive(entity) -> bool:
	if entity == null or not is_instance_valid(entity):
		return false
	var living := entity as Entity
	return living != null and living.is_alive()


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

