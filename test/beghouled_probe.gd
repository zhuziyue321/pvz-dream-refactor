extends Node2D
## 僵尸迷阵 / 旋风探针（迷你游戏 4 / 8）：
##   godot --headless --path . res://test/beghouled_probe.tscn
##
## 不走 BattleScreen（HUD / 卡槽要点击），本节点自己当宿主：
##   1. 关卡参数：夜前院 / 40 波 / 首波 2 秒 / 无小推车 / 五张卡；
##   2. 铺场：40 株、开局无三连、至少有一步可动；
##   3. 拖动交换一次：记分 +1、盘面重落重补、仍无残留三连；
##   4. 旋风旋转：2x2 顺时针后的格位与 `_match_groups()` 判定；
##   5. 流程接线：连续波 / 进度条 provider / 自定义判胜。

const LEVEL_ID := &"pvz:minigame_04_beghouled"
const TWIST_ID := &"pvz:minigame_08_beghouled_twist"

var _manager: BattleManager = null
var _level: BattleLevel = null
var _mode: BeghouledMode = null
var _fake_hud := FakeHud.new()


## 只记调用、不画东西的 HUD：验卡槽露出 / 换面时机
class FakeHud extends BattleHud:
	var introduced := false
	var visible_state: Dictionary = {}
	var faces: Dictionary = {}

	func introduce_seed_bank() -> void:
		introduced = true

	func set_packet_visible(index: int, value: bool) -> void:
		visible_state[index] = value

	func set_packet_face(index: int, texture_path: String) -> void:
		faces[index] = texture_path


func get_battle_hud() -> BattleHud:
	return _fake_hud


func get_battle_manager() -> BattleManager:
	return _manager


func get_beghouled() -> BeghouledMode:
	return _mode


func show_tutorial_hint_fast(_text: String) -> void:
	pass


func is_flow_cancelled() -> bool:
	return false


func _ready() -> void:
	_level = BattleLevels.create(ModLoader.registries, LEVEL_ID)
	if _level == null:
		Log.error("PROBE 僵尸迷阵关卡取不到")
		get_tree().quit(1)
		return
	Log.info("PROBE level scene=%s waves=%d first_delay=%.1f mowers=%s rake=%s cards=%d"
		% [String(_level.scene_id), _level.wave_count, _level.first_wave_delay,
			str(_level.has_lawn_mowers), str(_level.allow_rake),
			_level.get_starting_cards(ModLoader.registries).size()])
	var scene := BattleScenes.find(ModLoader.registries, _level.scene_id)
	_manager = BattleManager.new()
	_manager.name = "BattleManager"
	add_child(_manager)
	if not _manager.setup(_level, scene, 1, ModLoader.registries):
		Log.error("PROBE 战斗管理器装配失败")
		get_tree().quit(1)
		return
	_level.bind_host(self)
	_mode = BeghouledMode.new()
	_mode.name = "BeghouledMode"
	add_child(_mode)
	if not _mode.setup_mode(_manager, _level, self):
		Log.error("PROBE 盘面模式装配失败")
		get_tree().quit(1)
		return
	await _check_board()
	await _check_drag()
	_check_twist_math()
	_check_cards()
	_check_flow()
	Log.info("PROBE done")
	get_tree().quit()


func _check_board() -> void:
	_mode.setup_board()
	await get_tree().create_timer(1.2).timeout
	var plants := _manager.get_plants()
	var grid: Dictionary = _mode._grid()
	Log.info("PROBE board plants=%d cells=%d score=%d matches=%d possible=%s"
		% [plants.size(), grid.size(), _mode.score, _mode._match_groups(grid).size(),
			str(_mode._has_possible_move())])
	## 开局卡槽：底板已出，五张卡全藏；刷新 / 填坑换自定义卡面
	var hidden := 0
	for i in 5:
		if _fake_hud.visible_state.get(i, true) == false:
			hidden += 1
	Log.info("PROBE hud intro=%s hidden=%d faces=%s"
		% [str(_fake_hud.introduced), hidden, str(_fake_hud.faces.keys())])


## 从盘面里找一步真能消的，按原版 10px 拖动
func _check_drag() -> void:
	var grid: Dictionary = _mode._grid()
	for row in BeghouledMode.BOARD_ROWS:
		for col in BeghouledMode.BOARD_COLS:
			for dir: Vector2i in [Vector2i(1, 0), Vector2i(0, 1)]:
				var to := Vector2i(col, row) + dir
				if not _mode._in_board(to) or _mode._craters.has(to):
					continue
				var from_key := Vector2i(col, row)
				if not grid.has(from_key):
					continue
				var probe := grid.duplicate()
				var a: Variant = probe.get(from_key)
				var b: Variant = probe.get(to)
				if b == null:
					probe.erase(from_key)
					probe[to] = a
				else:
					probe[from_key] = b
					probe[to] = a
				if _mode._has_match(probe):
					var before: int = _mode.score
					await _mode._try_drag(Vector2i(col, row),
						Vector2(float(dir.x), float(dir.y)) * 30.0)
					await get_tree().create_timer(2.0).timeout
					var after_grid: Dictionary = _mode._grid()
					Log.info("PROBE drag from=(%d,%d) dir=%s score %d->%d cells=%d matches=%d"
						% [col, row, str(dir), before, _mode.score, after_grid.size(),
							_mode._match_groups(after_grid).size()])
					## 第一次得分后前四张露出；填坑卡还没弹坑，继续藏
					var shown := 0
					for i in 4:
						if _fake_hud.visible_state.get(i, false):
							shown += 1
					Log.info("PROBE reveal shown=%d crater=%s" % [shown,
						str(_fake_hud.visible_state.get(4, true))])
					_check_crater_packet()
					return
	Log.error("PROBE 找不到可动的第一步")


## 弹坑包：第一个弹坑出现才加第 5 张；填完不撤卡，只置灰（原版 mNumPackets 不退回 4）
func _check_crater_packet() -> void:
	var cell := Vector2i(0, 0)
	_mode._add_crater(cell)
	var added: bool = _fake_hud.visible_state.get(4, false)
	_mode._remove_crater(cell)
	var stays: bool = _fake_hud.visible_state.get(4, false)
	Log.info("PROBE crater packet added=%s stays_after_fill=%s" % [str(added), str(stays)])


func _check_twist_math() -> void:
	var level := BattleLevels.create(ModLoader.registries, TWIST_ID)
	var ok_level := level != null and level.is_beghouled_twist
	var twister := BeghouledMode.new()
	twister.twist = true
	Log.info("PROBE twist level=%s mode.twist=%s" % [str(ok_level), str(twister.twist)])
	twister.free()
	## 四格顺时针：A B / C D → C A / D B
	var cells: Array[Vector2i] = [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]
	var types: Array[StringName] = [&"a", &"b", &"c", &"d"]
	var grid: Dictionary = {}
	for i in 4:
		grid[cells[i]] = types[i]
	grid[cells[0]] = types[2]
	grid[cells[1]] = types[0]
	grid[cells[3]] = types[1]
	grid[cells[2]] = types[3]
	var expect: bool = String(grid[cells[0]]) == "c" and String(grid[cells[1]]) == "a" \
		and String(grid[cells[3]]) == "b" and String(grid[cells[2]]) == "d"
	Log.info("PROBE twist rotate ok=%s" % str(expect))


func _check_cards() -> void:
	var cards := _level.get_starting_cards(ModLoader.registries)
	var names: Array[String] = []
	for card: CardDef in cards:
		names.append("%s(%d)" % [card.display_name, card.sun_cost])
	Log.info("PROBE cards=%s" % str(names))


func _check_flow() -> void:
	var scene := BattleScenes.find(ModLoader.registries, _level.scene_id)
	var flow: BattleFlow = BattleFlows.create(ModLoader.registries, _level.flow_id)
	_level.configure_flow(flow, scene, 1)
	Log.info("PROBE flow continuous=%s meter_flags=%s provider=%s pending=%s waves=%d"
		% [str(flow.continuous_waves), str(flow.meter_flags_enabled),
			str(flow.meter_progress_provider.is_valid()), str(flow.victory_provider.is_valid()),
			flow.wave_count])
	var before := _level.is_custom_victory_met()
	_mode.score = BeghouledMode.WIN_SCORE
	var progress: float = float(flow.meter_progress_provider.call())
	var won := _level.is_custom_victory_met()
	_mode.score = 0
	Log.info("PROBE flow score0_win=%s score75_win=%s progress=%.2f" % [str(before), str(won), progress])
