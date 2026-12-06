extends Node2D
## 砸罐子探针（冒险 4-5）：真地图里验三批罐子的数量 / 列段 / 提示罐 / 内容 / 砸开 / 清批。
##
##   godot --headless --path . res://test/pot_battle_probe.tscn
##
## 不走 BattleScreen（戴夫台词要点击，headless 会卡住），只装 BattleManager + 罐子层：
##   1. 第一批: 15 只罐子（第 7~9 列 × 5 行），10 株植物 + 5 只僵尸，无提示罐；
##   2. 全部砸开 → 植物信号 / 僵尸出场 → 打掉僵尸 → `is_batch_cleared()`；
##   3. 清场后第二批 20 只、2 只绿叶提示罐；第三批 25 只、3 只提示罐。

const LEVEL_ID := &"pvz:adventure_04_05"

var _manager: BattleManager = null
var _pots: ScaryPotDirector = null
var _packets: Array[Dictionary] = []

## 每批期望：罐子数 / 提示罐数 / 植物数 / 僵尸数
const EXPECT := [
	{"pots": 15, "hints": 0, "plants": 10, "zombies": 5},
	{"pots": 20, "hints": 2, "plants": 13, "zombies": 7},
	{"pots": 25, "hints": 3, "plants": 15, "zombies": 10},
]


func _ready() -> void:
	var level := BattleLevels.create(ModLoader.registries, LEVEL_ID)
	if level == null or not level.is_pot_mode:
		Log.error("PROBE 关卡 4-5 取不到 / 不是砸罐子关")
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
	_pots = ScaryPotDirector.new()
	_pots.name = "Pots"
	add_child(_pots)
	if not _pots.setup(_manager, self, level.pot_batches):
		Log.error("PROBE 罐子层装配失败")
		get_tree().quit(1)
		return
	_pots.seed_packet_dropped.connect(_on_seed_packet)
	Log.info("PROBE scene=%s rows=%d sun=%d cards=%d"
		% [String(scene.id), _manager.get_row_count(), _manager.seed_bank.sun,
			_manager.seed_bank.packets.size()])

	for index in EXPECT.size():
		if index > 0:
			_pots.clear_field()
			await _wait(0.3)
		_pots.spawn_batch(index)
		await _wait(0.2)
		_check_batch(index)
		await _break_all()
		await _clear_zombies()
		var cleared := _pots.is_batch_cleared()
		Log.info("PROBE batch %d cleared=%s pots_left=%d zombies_alive=%d packets=%d"
			% [index + 1, str(cleared), _pots.get_pot_count(),
				_manager.get_living_zombie_count(), _packets.size()])
	Log.info("PROBE done")
	get_tree().quit()


func _check_batch(index: int) -> void:
	var expect: Dictionary = EXPECT[index]
	var pots: Array = []
	var columns: Dictionary = {}
	var hints := 0
	var plants := 0
	var zombies := 0
	for child: Node in _manager.get_battlefield().get_children():
		var pot := child as ScaryPot
		if pot == null:
			continue
		pots.append(pot)
		columns[pot.col] = true
		if pot.look == ScaryPot.LOOK_LEAF:
			hints += 1
		if pot.kind == &"plant":
			plants += 1
		else:
			zombies += 1
	var ok := pots.size() == int(expect["pots"]) and hints == int(expect["hints"]) \
		and plants == int(expect["plants"]) and zombies == int(expect["zombies"])
	Log.info("PROBE batch %d ok=%s pots=%d/%d hints=%d/%d plants=%d/%d zombies=%d/%d cols=%s"
		% [index + 1, str(ok), pots.size(), int(expect["pots"]), hints, int(expect["hints"]),
			plants, int(expect["plants"]), zombies, int(expect["zombies"]), str(columns.keys())])


func _break_all() -> void:
	## 每批就把「按格子砸」走一遍（罐子位置随机，按场上还立着的逐个点）
	while _pots.get_pot_count() > 0:
		var target: ScaryPot = null
		for child: Node in _manager.get_battlefield().get_children():
			var pot := child as ScaryPot
			if pot != null and not pot.is_open:
				target = pot
				break
		if target == null:
			break
		_pots.break_at_cell(target.lane, target.col)
		await _wait(0.55)
	await _wait(0.3)


func _clear_zombies() -> void:
	for zombie: Zombie in _manager.get_zombies():
		if is_instance_valid(zombie) and zombie.is_alive():
			zombie.die()
	await _wait(0.5)


func _on_seed_packet(plant_id: StringName, board_position: Vector2) -> void:
	_packets.append({"plant": plant_id, "at": board_position})
	## 顺手验一次「可用种子包直接种」：空格就种，不动阳光
	var cell := _manager.get_map().get_cell_at(board_position)
	var plant := _manager.spawn_plant_at(plant_id, cell.y, cell.x) if cell.x >= 0 else null
	if plant != null:
		Log.info("PROBE 种子包 %s 种在 (%d,%d)" % [String(plant_id), cell.y, cell.x])
	else:
		Log.warn("PROBE 种子包 %s 种不下去（%s）" % [String(plant_id), str(cell)])


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout
