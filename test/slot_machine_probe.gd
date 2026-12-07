extends Node2D
## 拉霸探针（迷你游戏 3）：真卡槽 / 真机身 / 真模式，验拉杆、卷轴、奖励、过关线。
##
##   godot --headless --path . res://test/slot_machine_probe.tscn
##
## 不起 BattleScreen（进关要点击），本节点自己当宿主：
##   1. 关卡参数：40 波、拉霸开关、三张固定卡、白名单；
##   2. 卡槽：`SeedBank.is_slot_machine` → 底板换 SunBank、三张卡不直接种；
##   3. 机身：`SlotMachineView` 三根卷轴 / 拉杆 / 字幕装得起来；
##   4. 拉杆：扣 25 阳光、卷轴转 3 秒停下、第三根卷轴加权偏向；
##   5. 奖励：三个阳光 20 枚 / 成对钻石 1 颗 / 三个植物 3 张种子包；
##   6. 过关：阳光到 2000 → `slot_award_ready`，流程 `advance()` 当帧判胜。

const LEVEL_ID := &"pvz:minigame_03_slot_machine"
const SUN_ID := &"pvz:sunflower"
const PEA_ID := &"pvz:peashooter"
const SNOW_ID := &"pvz:snow_pea"

var _manager: BattleManager = null
var _level: BattleLevel = null
var _bank: SeedBank = null
var _mode: SlotMachineMode = null
var _view: SlotMachineView = null
var _widget: SeedBankWidget = null
## 探针收到的奖励（宿主口子写进来）
var _sun_drops: Array[Vector2] = []
var _coin_drops: Array[StringName] = []
var _spawner := FakeSunSpawner.new()


## 假的阳光生成口：只记录落点（真 `SkySunSpawner` 要整套战斗层，探针不需要）
class FakeSunSpawner:
	extends Node
	var drops: Array = []

	func spawn_from_plant(at: Vector2, _value: int, _scale: float = 1.0) -> void:
		drops.append(at)


## ---------- 宿主口子 ----------
func get_battle_manager() -> BattleManager:
	return _manager


func get_battle_level() -> BattleLevel:
	return _level


func get_battle_hud() -> BattleHud:
	return null


func get_sun_spawner() -> Node:
	return _spawner


func is_operation_allowed() -> bool:
	return true


func is_flow_cancelled() -> bool:
	return false


func drop_bowling_coin(kind: StringName, _at: Vector2) -> void:
	_coin_drops.append(kind)


func _ready() -> void:
	_spawner.name = "FakeSunSpawner"
	add_child(_spawner)

	_level = BattleLevels.create(ModLoader.registries, LEVEL_ID)
	if _level == null:
		Log.error("PROBE 拉霸关卡取不到")
		get_tree().quit(1)
		return
	var scene := BattleScenes.find(ModLoader.registries, _level.scene_id)
	_manager = BattleManager.new()
	_manager.name = "BattleManager"
	add_child(_manager)
	if not _manager.setup(_level, scene, 1, ModLoader.registries):
		Log.error("PROBE 战斗管理器装配失败")
		get_tree().quit(1)
		return
	_level.bind_host(self)
	_check_level()
	_build_machine()
	_check_view()
	await _check_pull()
	_check_weights()
	await _check_awards()
	_check_win()
	_check_flow()
	Log.info("PROBE done")
	get_tree().quit()


func _check_level() -> void:
	var ok: bool = _level.is_slot_machine and _level.get_wave_count(1) == 40 \
		and _level.starting_cards == [SUN_ID, PEA_ID, SNOW_ID] \
		and _level.allowed_zombies.has(&"pvz:normal") and _level.allowed_zombies.has(&"pvz:bucket")
	Log.info("PROBE level id=%s waves=%d slot=%s cards=%s allowed=%s ok=%s"
		% [String(_level.level_id), _level.get_wave_count(1), str(_level.is_slot_machine),
			str(_level.starting_cards), str(_level.allowed_zombies), str(ok)])


## 真卡槽 + 真机身：卡槽走拉霸底板，机身挂三根卷轴 / 拉杆 / 字幕
func _build_machine() -> void:
	_bank = SeedBank.new()
	_bank.is_slot_machine = true
	var cards: Array[CardDef] = _level.get_starting_cards(ModLoader.registries)
	if not _bank.setup(cards, 1000):
		Log.error("PROBE 卡槽装配失败")
		return
	var ui := Control.new()
	ui.name = "UiHost"
	add_child(ui)
	_widget = AssetRegistry.instantiate("res://src/battle/card/seed_bank_ui.tscn") as SeedBankWidget
	ui.add_child(_widget)
	_widget.setup(_bank)
	_view = SlotMachineView.new()
	_widget.attach_slot_view(_view)
	var built := _view.setup()
	_mode = SlotMachineMode.new()
	_mode.name = "SlotMachineMode"
	add_child(_mode)
	_mode.setup_mode(_manager, _level, self)
	_mode._bank = _bank
	_mode._view = _view
	_view.lever_pressed.connect(_mode._on_lever_pressed)
	for i in SlotMachineView.REEL_COUNT:
		var face: Dictionary = _mode._face_spec(_mode._faces[i])
		_view.get_reel(i).set_faces(face, face)
	Log.info("PROBE machine built=%s widget=%s bg=%s reels=%d lever=%.1f..%.1f"
		% [str(built), str(_widget != null), str(_widget._background.texture),
			_view.REEL_COUNT, SlotMachineView.LEVER_RECT.position.x,
			SlotMachineView.LEVER_RECT.end.x])
	var reject := _bank.get_reject_reason(0)
	var ok: bool = built and reject.contains("拉霸")
	Log.info("PROBE machine card_reject=%s ok=%s" % [reject, str(ok)])


## 机身：卷轴换面 / 拉杆动画帧 / 字幕
func _check_view() -> void:
	var reel := _view.get_reel(0)
	reel.set_faces({"prize": 5}, {"prize": 6})
	reel.set_scroll(0.5)
	var spec := reel.get_face_spec()
	_view.set_message("测试")
	var message := _view.get_message()
	_view.play_pull()
	_view._process(0.2)
	var pulled := _view._lever_state
	_view.play_return()
	_view._process(0.5)
	var returned := _view._lever_state
	var ok: bool = int(spec.get("prize", 0)) == 5 and message == "测试" \
		and pulled == SlotMachineView.LeverState.HOLD \
		and returned == SlotMachineView.LeverState.IDLE
	Log.info("PROBE view face=%s message=%s pull=%d return=%d ok=%s"
		% [str(spec), message, int(pulled), int(returned), str(ok)])


## 拉杆：扣 25、卷轴 300 tick 起转、3 秒后停下
func _check_pull() -> void:
	var before := _bank.get_available_sun()
	_mode._on_lever_pressed()
	var after := _bank.get_available_sun()
	Log.info("PROBE pull sun %d -> %d spinning=%s countdown=%s"
		% [before, after, str(_mode._spinning), str(_mode._countdowns)])
	var waited := 0.0
	while _mode._spinning and waited < 5.0:
		await get_tree().create_timer(0.1).timeout
		waited += 0.1
	var ok: bool = before - after == SlotMachineMode.PULL_COST and not _mode._spinning \
		and _mode._countdowns == [0, 0, 0] and _mode._positions == [0.0, 0.0, 0.0]
	Log.info("PROBE pull stopped=%.1fs faces=%s message=%s ok=%s"
		% [waited, str(_mode._faces), _view.get_message(), str(ok)])


## 权重：豌豆 200→100；第三根卷轴对前两面 ×1.5
func _check_weights() -> void:
	_mode._next_faces = [SlotMachineMode.Face.SUNFLOWER, SlotMachineMode.Face.PEASHOOTER,
		SlotMachineMode.Face.SNOW_PEA]
	var weights: Array[int] = _mode._face_weights(0)
	var third: Array[int] = _mode._face_weights(2)
	for i in 5:
		_manager.spawn_plant_at(PEA_ID, i, 1)
	var with_peas: Array[int] = _mode._face_weights(0)
	var ok: bool = weights[SlotMachineMode.Face.DIAMOND] == 30 \
		and weights[SlotMachineMode.Face.PEASHOOTER] == 200 \
		and with_peas[SlotMachineMode.Face.PEASHOOTER] == 100 \
		and third[SlotMachineMode.Face.SUNFLOWER] == 150 \
		and third[SlotMachineMode.Face.PEASHOOTER] == 300 \
		and third[SlotMachineMode.Face.DIAMOND] == 30
	Log.info("PROBE weights base=%s with_peas=%s third=%s ok=%s"
		% [str(weights), str(with_peas), str(third), str(ok)])


## 奖励：三个阳光 20 枚 / 成对钻石 1 颗 / 三个植物 3 张种子包
func _check_awards() -> void:
	_sun_drops.clear()
	_spawner.drops.clear()
	## 前面拉杆落到的两张同花可能已经掉过一张，先收干净再数
	_mode.clear_packets()
	await get_tree().process_frame
	_mode._faces = [SlotMachineMode.Face.SUN, SlotMachineMode.Face.SUN,
		SlotMachineMode.Face.SUN]
	_mode._award()
	var sun_count := _spawner.drops.size()
	_coin_drops.clear()
	_mode._faces = [SlotMachineMode.Face.DIAMOND, SlotMachineMode.Face.SUN,
		SlotMachineMode.Face.DIAMOND]
	_mode._award()
	var diamonds := _coin_drops.count(&"diamond")
	_mode._faces = [SlotMachineMode.Face.WALL_NUT, SlotMachineMode.Face.WALL_NUT,
		SlotMachineMode.Face.WALL_NUT]
	_mode._award()
	await get_tree().create_timer(0.6).timeout
	var packets := 0
	for child: Node in _manager.get_battlefield().get_children():
		if child is SeedPacketWidget:
			packets += 1
	var ok: bool = sun_count == 20 and diamonds == 1 and packets == 3
	Log.info("PROBE awards suns=%d diamonds=%d packets=%d ok=%s"
		% [sun_count, diamonds, packets, str(ok)])


## 过关：阳光到 2000 → 关卡标记 → 流程当帧判胜
func _check_win() -> void:
	_bank.set_sun(_level.slot_win_sun)
	_mode._check_win()
	var ok: bool = _level.slot_award_ready and _level.is_custom_victory_met()
	Log.info("PROBE win sun=%d award_ready=%s ok=%s"
		% [_bank.get_available_sun(), str(_level.slot_award_ready), str(ok)])


func _check_flow() -> void:
	var scene := BattleScenes.find(ModLoader.registries, _level.scene_id)
	var flow: BattleFlow = BattleFlows.create(ModLoader.registries, _level.flow_id)
	_level.configure_flow(flow, scene, 1)
	Log.info("PROBE flow provider=%s repeat=%s final_banner=%s waves=%d"
		% [str(flow.victory_provider.is_valid()), str(flow.repeat_last_wave),
			str(flow.use_final_wave_banner), flow.wave_count])
	flow.start_battle()
	flow.advance(0.2)
	var ok: bool = flow.phase == BattleFlow.Phase.WIN \
		and flow.victory_provider.is_valid() and flow.repeat_last_wave
	Log.info("PROBE flow phase=%d (WIN=%d) ok=%s"
		% [int(flow.phase), int(BattleFlow.Phase.WIN), str(ok)])
