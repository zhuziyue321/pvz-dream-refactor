extends Node
## 僵尸迷阵 关卡级探针（迷你游戏 4）：真起 `BattleScreen`，验 HUD 卡槽 / 盘面接线。
##
##   godot --headless --path . res://test/beghouled_screen_probe.tscn
##
## 只跑第一张（拖动版）：进关过场不弹选卡、不需要点击，headless 能自己走到开战。

const LEVEL_ID := &"pvz:minigame_04_beghouled"
const SETTLE_SECONDS := 6.0

var _screen: Node = null


func _ready() -> void:
	var entry := ChallengeProgress.build_entry(19, LEVEL_ID)
	if entry.is_empty():
		Log.error("PROBE screen 进关参数为空")
		get_tree().quit(1)
		return
	if not BattleLauncher.prepare(entry):
		Log.error("PROBE screen 进关参数校验失败")
		get_tree().quit(1)
		return
	_screen = AssetRegistry.instantiate("res://src/battle/battle_screen.tscn")
	if _screen == null:
		Log.error("PROBE screen 战斗场景实例化失败")
		get_tree().quit(1)
		return
	add_child(_screen)
	await _wait(SETTLE_SECONDS)
	var mode: BeghouledMode = _screen.get_beghouled()
	if mode == null:
		Log.error("PROBE screen 盘面模式没建起来")
		get_tree().quit(1)
		return
	## 过场长短会受预加载影响：等盘面真铺到 40 格再断言
	var waited := 0.0
	while mode._grid().size() < 40 and waited < 20.0:
		await _wait(0.5)
		waited += 0.5
	while not _screen.is_operation_allowed() and waited < 25.0:
		await _wait(0.5)
		waited += 0.5
	await _wait(0.5)
	var plants: int = _screen.get_battle_manager().get_plants().size()
	Log.info("PROBE screen plants=%d score=%d waves=%d" % [plants, mode.score,
		_screen.get_battle_flow().wave_count])
	_check_packets("开局")
	await _drag_once(mode)
	_check_packets("第一次配对后")
	await _buy_repeater_upgrade()
	await _check_crater_packet()
	Log.info("PROBE screen done")
	get_tree().quit()


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _packet_layer() -> Node:
	var hud: BattleHud = _screen.get_battle_hud()
	if hud == null:
		return null
	var slot := hud.get_node_or_null("Board/SeedBankSlot")
	if slot == null or slot.get_child_count() == 0:
		return null
	return slot.get_child(0).get_node_or_null("PacketLayer")


func _check_packets(tag: String) -> void:
	var layer := _packet_layer()
	if layer == null:
		Log.error("PROBE screen %s 找不到卡槽 PacketLayer" % tag)
		return
	var visible: Array[bool] = []
	for child: Node in layer.get_children():
		visible.append((child as Control).visible)
	Log.info("PROBE screen %s packets=%s" % [tag, str(visible)])


## 灌够阳光点第 1 张升级卡：豌豆射手应全变双重射手，卡永久置灰
func _buy_repeater_upgrade() -> void:
	var bank: SeedBank = _screen.get_seed_bank()
	if bank == null:
		Log.error("PROBE screen 找不到 SeedBank")
		return
	bank.sun = 5000
	var peas := 0
	for plant: Plant in _screen.get_battle_manager().get_plants():
		if plant != null and plant.is_alive() and plant.id == &"pvz:peashooter":
			peas += 1
	_screen._on_packet_selected(0, bank.get_card(0))
	await _wait(0.6)
	var repeaters := 0
	for plant: Plant in _screen.get_battle_manager().get_plants():
		if plant != null and plant.is_alive() and plant.id == &"pvz:repeater":
			repeaters += 1
	var packet := bank.get_packet(0)
	var cooldown: float = packet.cooldown_left if packet != null else -1.0
	Log.info("PROBE screen upgrade peas=%d repeaters=%d cooldown=%.0f sun=%d"
		% [peas, repeaters, cooldown, bank.sun])


## 模拟僵尸咬死一株（cause 为空）→ 第 5 张包出现；花 200 填掉
func _check_crater_packet() -> void:
	var bank: SeedBank = _screen.get_seed_bank()
	var mode: BeghouledMode = _screen.get_beghouled()
	var plants: Array[Plant] = _screen.get_battle_manager().get_plants()
	if bank == null or mode == null or plants.is_empty():
		Log.error("PROBE screen 弹坑测试前置缺失")
		return
	plants[0].die()
	await _wait(0.3)
	var after_die := mode._craters.size()
	_check_packets("植物被吃后")
	var sun_before := bank.sun
	_screen._on_packet_selected(4, bank.get_card(4))
	await _wait(0.8)
	Log.info("PROBE screen crater after_die=%d after_fill=%d sun %d->%d"
		% [after_die, mode._craters.size(), sun_before, bank.sun])


## 从当前盘面找一步真能消的，直接调模式入口（绕过鼠标，验 HUD 露出）
func _drag_once(mode: BeghouledMode) -> void:
	var grid: Dictionary = mode._grid()
	for row in BeghouledMode.BOARD_ROWS:
		for col in BeghouledMode.BOARD_COLS:
			for dir: Vector2i in [Vector2i(1, 0), Vector2i(0, 1)]:
				var to := Vector2i(col, row) + dir
				if not mode._in_board(to) or mode._craters.has(to):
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
				if mode._has_match(probe):
					var before := mode.score
					await mode._try_drag(from_key, Vector2(float(dir.x), float(dir.y)) * 30.0)
					await _wait(1.5)
					Log.info("PROBE screen drag (%d,%d) %s score %d->%d"
						% [col, row, str(dir), before, mode.score])
					return
	Log.error("PROBE screen 找不到可动的第一步")
