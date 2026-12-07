extends Node2D
## 我是僵尸探针：真地图里验植物盘铺满 / 5 颗脑子 / 放僵尸扣阳光 / 红线拒绝 / 脑子血量。
##
##   godot --headless --path . res://test/izombie_probe.tscn

const LEVEL_ID := &"pvz:puzzle_izombie_1"

var _manager: BattleManager = null
var _director: IzombieDirector = null


func _ready() -> void:
	var level := BattleLevels.create(ModLoader.registries, LEVEL_ID)
	if level == null or not level.is_izombie:
		Log.error("PROBE 我是僵尸第 1 关取不到")
		get_tree().quit(1)
		return
	var scene := BattleScenes.find(ModLoader.registries, level.scene_id)
	_manager = BattleManager.new()
	_manager.name = "BattleManager"
	add_child(_manager)
	if not _manager.setup(level, scene, 1, ModLoader.registries):
		Log.error("PROBE 战斗管理器装配失败")
		get_tree().quit(1)
		return
	_director = IzombieDirector.new()
	_director.name = "IzombieDirector"
	add_child(_director)
	if not _director.setup(_manager, self, level):
		Log.error("PROBE 导演装配失败")
		get_tree().quit(1)
		return
	if not _director.start_round(0):
		Log.error("PROBE 第 1 轮开局失败")
		get_tree().quit(1)
		return
	await _wait(0.2)
	var expected := level.izombie_plant_columns * _manager.get_row_count()
	var plants := _manager.get_plants()
	var cells: Dictionary = {}
	for plant: Plant in plants:
		cells[Vector2i(plant.col, plant.lane)] = true
	Log.info("PROBE 植物 %d/%d 格 / 脑子 %d / 卡 %d / 阳光 %d"
		% [plants.size(), expected, _manager.get_brain_count(),
			_manager.seed_bank.packets.size(), _manager.seed_bank.sun])
	var ok := plants.size() == expected and cells.size() == expected \
		and _manager.get_brain_count() == _manager.get_row_count()
	## 红线左侧放普通僵尸必须被拒
	var left_reason := _manager.get_izombie_place_reject_reason(0, 0, 0)
	## 右侧放第一张卡（普通僵尸 50）
	var zombie := _manager.place_izombie(0, 0, level.izombie_plant_columns)
	Log.info("PROBE 左侧拒绝=%s 右侧放怪=%s 阳光=%d"
		% [left_reason, str(zombie != null), _manager.seed_bank.sun])
	ok = ok and not left_reason.is_empty() and zombie != null \
		and _manager.seed_bank.sun == 100
	## 把这只僵尸挪到脑子上：应改啃脑子，约 2.8 秒吃完
	var brain := _manager.get_brain_at(0)
	if zombie != null:
		zombie.position.x = 0.0
		## headless 帧率很低，真等 3 秒只推进零点几秒游戏时间；直接按 4 tick 的节拍喂 80 口
		for i in 90:
			if not is_instance_valid(brain):
				break
			zombie.eat._process(0.04)
		await _wait(0.1)
		ok = ok and not is_instance_valid(brain) \
			and _manager.get_brain_count() == _manager.get_row_count() - 1
	## 另一颗脑子直接啃光，验吃完信号 / 计数
	var brain2 := _manager.get_brain_at(1)
	if brain2 != null:
		brain2.take_bite(IzombieBrain.MAX_HEALTH)
		await _wait(0.1)
		ok = ok and _manager.get_brain_count() == _manager.get_row_count() - 2
	Log.info("PROBE ok=%s 剩余脑子=%d" % [str(ok), _manager.get_brain_count()])
	## 九张盘 + 无尽三档：条目计数必须刚好铺满「植物列 × 5」
	for index in 9:
		var id := StringName("pvz:puzzle_izombie_%d" % (index + 1))
		var lv := BattleLevels.create(ModLoader.registries, id)
		if lv == null:
			Log.error("PROBE 取不到 %s" % String(id))
			ok = false
			continue
		var total := 0
		for entry: Dictionary in lv.izombie_layout:
			total += int(entry.get("count", 1))
		var want := lv.izombie_plant_columns * _manager.get_row_count()
		if total != want:
			Log.error("PROBE %s 植物盘 %d/%d 格" % [String(id), total, want])
			ok = false
	var endless := BattleLevels.create(ModLoader.registries, &"pvz:puzzle_izombie_endless")
	if endless == null:
		ok = false
	else:
		for stage in 3:
			var total := 0
			for entry: Dictionary in endless.get_izombie_layout(stage):
				total += int(entry.get("count", 1))
			var want := endless.izombie_plant_columns * _manager.get_row_count()
			if total != want:
				Log.error("PROBE 无尽第 %d 轮植物盘 %d/%d 格" % [stage + 1, total, want])
				ok = false
	Log.info("PROBE 植物盘合计复核 ok=%s" % str(ok))
	get_tree().quit(0 if ok else 1)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout
