extends Node2D
## 益智「花瓶终结者」探针：验十张盘的罐子数 / 列段 / 内容 / 提示罐，再真摆一盘砸开。
##
##   godot --headless --path . res://test/vasebreaker_probe.tscn
##
## 不走 BattleScreen（点罐 / 台词 / 结算都要真输入），只装 BattleManager + 罐子层：
##   1. 静态：十张关卡的关卡参数、每盘内容总数 = 列数 × 5、无尽各轮的盘；
##   2. 实摆：第 9 盘「破坏之王」真摆上草坪，数罐子 / 阳光罐 / 僵尸脸 / 列段；
##   3. 砸开全部罐子 → 阳光罐冒阳光、巨人出场 → 打掉僵尸 → `is_batch_cleared()`；
##   4. 换无尽第 4 轮的盘再摆一次（数量与巨人脸提示）。

## 九张盘的期望罐子数（原版 `ScaryPotterPopulate()` 各分支，列数 × 5）
const EXPECT_POTS: Array[int] = [25, 25, 30, 35, 35, 35, 30, 35, 35]
const LEVEL_IDS: Array[StringName] = [
	&"pvz:puzzle_vasebreaker_1", &"pvz:puzzle_vasebreaker_2", &"pvz:puzzle_vasebreaker_3",
	&"pvz:puzzle_vasebreaker_4", &"pvz:puzzle_vasebreaker_5", &"pvz:puzzle_vasebreaker_6",
	&"pvz:puzzle_vasebreaker_7", &"pvz:puzzle_vasebreaker_8", &"pvz:puzzle_vasebreaker_9",
]
const ENDLESS_ID := &"pvz:puzzle_vasebreaker_endless"

var _manager: BattleManager = null
var _pots: ScaryPotDirector = null
var _suns := 0


func _ready() -> void:
	if not _check_levels():
		get_tree().quit(1)
		return
	var level := BattleLevels.create(ModLoader.registries, &"pvz:puzzle_vasebreaker_9")
	if level == null:
		Log.error("PROBE 第 9 盘取不到")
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
	_pots.sun_pot_dropped.connect(_on_sun_pot)
	Log.info("PROBE 第 9 盘：rows=%d mowers=%s sun=%d cards=%d"
		% [_manager.get_row_count(), str(level.has_lawn_mowers),
			_manager.seed_bank.sun, _manager.seed_bank.packets.size()])

	_pots.spawn_batch(0)
	await _wait(0.2)
	_count_pots("第9盘")
	await _check_jack_chain()
	await _break_all()
	await _clear_zombies()
	Log.info("PROBE 第9盘 cleared=%s pots_left=%d suns=%d"
		% [str(_pots.is_batch_cleared()), _pots.get_pot_count(), _suns])

	## 无尽第 4 轮（stage=3）：35 格摆满 + 1 只阳光罐 + 2 只巨人脸
	var endless := BattleLevels.create(ModLoader.registries, ENDLESS_ID)
	_pots.clear_field()
	await _wait(0.3)
	var stage3: Dictionary = endless.get_pot_stage(3)
	_pots.set_batches([stage3])
	_pots.spawn_batch(0)
	await _wait(0.2)
	_count_pots("无尽第4轮")
	await _check_sun_pot()
	Log.info("PROBE done")
	get_tree().quit()


## 小丑炸开：直接发核心事件，验 3×3 的罐子被一起掀开（原版 `ScaryPotterJackExplode()`）
##
## 不真等小丑那 10 秒的引信，只验「事件 → 罐子层」这条线接上了。
func _check_jack_chain() -> void:
	var target: ScaryPot = null
	for child: Node in _manager.get_battlefield().get_children():
		var pot := child as ScaryPot
		if pot != null and pot.lane == 2 and pot.col == 5:
			target = pot
			break
	if target == null:
		Log.warn("PROBE 小丑炸开：找不到 (2,5) 的罐子，跳过")
		return
	var before := _pots.get_pot_count()
	CoreEvents.emit(CoreEvents.BATTLE_JACKBOX_EXPLODED, {
		"position": target.position - Vector2(0.0, _manager.get_map().cell_height * 0.5),
		"lane": 2,
	})
	await _wait(0.6)
	var after := _pots.get_pot_count()
	Log.info("PROBE 小丑炸开 ok=%s 罐子 %d→%d" % [str(after < before), before, after])


## 阳光罐：砸开一只，验「1~3 颗阳光」真的冒出来
func _check_sun_pot() -> void:
	for child: Node in _manager.get_battlefield().get_children():
		var pot := child as ScaryPot
		if pot == null or pot.kind != &"sun":
			continue
		_suns = 0
		_pots.break_at_cell(pot.lane, pot.col)
		await _wait(1.0)
		Log.info("PROBE 阳光罐 ok=%s 颗数=%d" % [str(_suns >= 1 and _suns <= 3), _suns])
		return
	Log.warn("PROBE 阳光罐：这一盘没有阳光罐，跳过")


## 静态：十张关卡的参数与每盘内容
func _check_levels() -> bool:
	var ok := true
	for i in LEVEL_IDS.size():
		var level := BattleLevels.create(ModLoader.registries, LEVEL_IDS[i])
		if level == null:
			Log.error("PROBE %s 建不出来" % String(LEVEL_IDS[i]))
			ok = false
			continue
		var config: Dictionary = level.get_pot_stage(0)
		var contents := 0
		for key: Variant in (config.get("plants", {}) as Dictionary):
			contents += int((config["plants"] as Dictionary)[key])
		for key: Variant in (config.get("zombies", {}) as Dictionary):
			contents += int((config["zombies"] as Dictionary)[key])
		contents += int(config.get("sun_pots", 0))
		var cells := (config.get("columns", []) as Array).size() * 5
		var pass_level: bool = level.is_pot_mode and not level.has_lawn_mowers \
			and not level.is_pot_endless and level.pot_batches.size() == 1 \
			and contents == EXPECT_POTS[i] and cells == EXPECT_POTS[i] \
			and level.challenge_index == 35 + i
		Log.info("PROBE 关卡%d ok=%s name=%s 罐子=%d/%d 格=%d 下标=%d"
			% [i + 1, str(pass_level), level.display_name, contents, EXPECT_POTS[i],
				cells, level.challenge_index])
		ok = ok and pass_level
	var endless := BattleLevels.create(ModLoader.registries, ENDLESS_ID)
	if endless == null or not endless.is_pot_endless or endless.challenge_index != 44:
		Log.error("PROBE 无尽关卡参数不对")
		ok = false
	else:
		var expect := {0: 15, 1: 20, 2: 25, 3: 35, 10: 35, 80: 35, 81: 35}
		for stage: int in expect:
			var config: Dictionary = endless.get_pot_stage(stage)
			var total := 0
			for key: Variant in (config.get("plants", {}) as Dictionary):
				total += int((config["plants"] as Dictionary)[key])
			for key: Variant in (config.get("zombies", {}) as Dictionary):
				total += int((config["zombies"] as Dictionary)[key])
			total += int(config.get("sun_pots", 0))
			var pass_stage: bool = total == int(expect[stage])
			Log.info("PROBE 无尽 stage=%d ok=%s 罐子=%d/%d 巨人=%d 阳光罐=%d"
				% [stage, str(pass_stage), total, int(expect[stage]),
					int((config.get("zombies", {}) as Dictionary).get("pvz:gargantuar", 0)),
					int(config.get("sun_pots", 0))])
			ok = ok and pass_stage
	return ok


## 数场上的罐子：总数 / 列 / 植物 / 僵尸 / 阳光 / 绿叶 / 僵尸脸
func _count_pots(tag: String) -> void:
	var pots := 0
	var plants := 0
	var zombies := 0
	var suns := 0
	var leaf := 0
	var faces := 0
	var columns: Dictionary = {}
	for child: Node in _manager.get_battlefield().get_children():
		var pot := child as ScaryPot
		if pot == null:
			continue
		pots += 1
		columns[pot.col] = true
		match pot.kind:
			&"plant":
				plants += 1
			&"zombie":
				zombies += 1
			&"sun":
				suns += 1
		if pot.look == ScaryPot.LOOK_LEAF:
			leaf += 1
		if pot.look == ScaryPot.LOOK_ZOMBIE:
			faces += 1
	Log.info("PROBE %s pots=%d plants=%d zombies=%d suns=%d leaf=%d faces=%d cols=%s"
		% [tag, pots, plants, zombies, suns, leaf, faces, str(columns.keys())])


func _break_all() -> void:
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
	var cell := _manager.get_map().get_cell_at(board_position)
	if cell.x >= 0:
		_manager.spawn_plant_at(plant_id, cell.y, cell.x)


func _on_sun_pot(_top_left: Vector2, count: int) -> void:
	_suns += count


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout
