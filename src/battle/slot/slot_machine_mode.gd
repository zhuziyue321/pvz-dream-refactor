class_name SlotMachineMode
extends BattleMode
## 拉霸（迷你游戏 03）的玩法本体：拉杆扣阳光 → 三根卷轴转 → 结算奖太阳 / 钻石 / 免费植物。
##
## 数值全照原版（`SeedPacket.cpp` / `Challenge::UpdateSlotMachine`）：
##   · 拉一次 25 阳光；三根卷轴一起起转，每根 300 tick（1 tick = 10ms → 3 秒），
##     翻转速度 `PvzpAnimateCurveFloat(400, 0, countdown, 6, 2)`，位置累加到 1 就换面；
##   · 抽面权重：向日葵 / 寒冰豌豆 / 坚果 / 阳光各 100，豌豆 200→100（场上每株 -20，5 株封底），
##     钻石 30；第三根卷轴若抽到与前两根「即将出现」的图案相同（钻石除外）权重 ×1.5；
##   · 奖励：三个钻石 → 5 钻；三个阳光 → 20 枚阳光币；三个植物 → 3 张免费种子包；
##     两个钻石 → 1 钻（360,85）；两个阳光 → 4 枚（x=320,335,350,365）；两个植物 → 1 张（360,85）；
##   · 卡片位上的三张卡（向日葵 / 豌豆 / 寒冰豌豆）就是三根卷轴的封面，不能点选、不显示价格
##     —— 原版 `SeedPacket::CanPickUp()` 对拉霸恒返回 false。
##
## 与逐帧原版的差异（记在 `docs/模块/拉霸.md`）：
##   · 原版用 100Hz 逻辑帧推卷轴，这里在 `_process` 里按 100Hz 累积 tick 补步（卡顿时一帧最多补 20）；
##   · 原版奖励的太阳币 / 钻石币 / 种子包落地后可以被收集，这里太阳币走 `SkySunSpawner`、
##     钻石走宿主 `drop_bowling_coin`、免费种子包走「拿在手里的卡」+ `place_free_plant()`。

const PULL_COST := 25
## 卷轴起转 tick 数（`SlotMachineStart()` 的 300；1 tick = 10ms）
const SPIN_COUNTDOWN := 300
## 翻转速度曲线的定义域（`SLOT_MACHINE_TIME`）
const SPIN_TIME := 400.0
const FLIPS_PER_SEC_FAST := 6.0
const FLIPS_PER_SEC_SLOW := 2.0
const TICKS_PER_SECOND := 100.0
const SECONDS_PER_TICK := 0.01
## 一颗太阳币的价值（`COIN_SUN`）
const SUN_VALUE := 25
## 图案编号（与 `SlotReel` 的画面对应）
enum Face { SUNFLOWER, PEASHOOTER, SNOW_PEA, WALL_NUT, SUN, DIAMOND }
const FACE_COUNT := 6
## 抽面权重用的植物 id
const FACE_PLANTS: Array[StringName] = [
	&"pvz:sunflower", &"pvz:peashooter", &"pvz:snow_pea", &"pvz:wall_nut",
]
const PEASHOOTER_PLANT := &"pvz:peashooter"
const PEASHOOTER_WEIGHT_MAX := 200
const PEASHOOTER_WEIGHT_MIN := 100
const PEASHOOTER_FULL_COUNT := 5
const DIAMOND_WEIGHT := 30
const BASE_WEIGHT := 100
const THIRD_REEL_BONUS := 1.5
## 奖励落点（棋盘坐标）：三连 x=320 起、成对 360
const REWARD_Y := 85.0
const COIN_START_X := 320.0
const PAIR_X := 360.0
const THREE_DIAMOND_STEP := 12.0
const THREE_SUN_STEP := 3.0
const THREE_PACKET_STEP := 20.0
const PAIR_SUN_STEP := 15.0
## 免费种子包：卡面场景 / 存在时间 / 落地高度 / 层级
const PACKET_SCENE := "res://src/battle/card/seed_packet_ui.tscn"
const PACKET_LIFE_SECONDS := 15.0
const PACKET_SIZE := Vector2(50.0, 70.0)
const PACKET_DROP_HEIGHT := 34.0
const PACKET_Z_INDEX := 3000
const HAND_PREVIEW_OFFSET := Vector2(-35.0, -60.0)
## 字幕文案（原版 `lawn_strings.txt` 同 key 的中文口径）
const ADVICE_PULL := "拉动手柄就有新的种子！"
const ADVICE_SPIN_AGAIN := "再拉一次！"
const ADVICE_ALMOST_THERE := "就要成功了！"
const ADVICE_TWO_DIAMONDS := "两个图案相同！钻石！"
const ADVICE_TWO_SUNS := "两个图案相同！奖励阳光！"
const ADVICE_TWO_OF_A_KIND := "两个图案相同！一株免费植物！"
const ADVICE_DIAMOND_JACKPOT := "钻石大奖！"
const ADVICE_SUN_JACKPOT := "阳光大奖！"
const ADVICE_THREE_OF_A_KIND := "三个图案相同！三株免费植物！"
## 音效（`Challenge::MouseDown` 的 `SOUND_SLOTMACHINE` / `SOUND_DIAMOND` / `SOUND_BUZZER`）
const SPIN_SOUND := "res://pak/sounds/slotmachine.ogg"
const WIN_SOUND := "res://pak/sounds/chime.ogg"
const BUZZER_SOUND := "res://pak/sounds/buzzer.ogg"
const PLANT_SOUND := "res://pak/sounds/plant.ogg"
## 前三次拉杆之前手柄闪烁（`mSlotMachineRollCount < 3`）
const LEVER_FLASH_ROLLS := 3

var _view: SlotMachineView = null
var _bank: SeedBank = null
var _rng := RandomNumberGenerator.new()

## 每根卷轴：当前图案 / 下一个图案 / 滚动位置 0..1 / 剩余 tick
var _faces: Array[int] = [Face.SUNFLOWER, Face.PEASHOOTER, Face.SNOW_PEA]
var _next_faces: Array[int] = [Face.SUNFLOWER, Face.PEASHOOTER, Face.SNOW_PEA]
var _positions: Array[float] = [0.0, 0.0, 0.0]
var _countdowns: Array[int] = [0, 0, 0]
var _spinning := false
## 100Hz tick 累积器（原版逻辑帧）
var _tick_accum := 0.0
## 已拉杆次数（前三次之前手柄闪）
var _roll_count := 0
## 第一次拉杆时才恢复天降阳光（原版 `TUTORIAL_SLOT_MACHINE_PULL` 期间 `UpdateSunSpawning` 直接 return）
var _sky_sun_resumed := false
## 场上的免费种子包（50x70 卡面）
var _packets: Array[SeedPacketWidget] = []
## 是否已经报过胜利（关卡胜利用 `level.slot_award_ready`）
var _win_reported := false


## 装配：从 HUD 取出卡槽控件，挂上机身 / 卷轴 / 拉杆
func setup_slot(host_node: Node) -> bool:
	var battle_manager: BattleManager = null
	var level_def: BattleLevel = null
	if host_node.has_method("get_battle_manager"):
		battle_manager = host_node.get_battle_manager()
	if host_node.has_method("get_battle_level"):
		level_def = host_node.get_battle_level()
	if not setup_mode(battle_manager, level_def, host_node):
		Log.error("SlotMachineMode：管理器或关卡为空，拉霸没有装上")
		return false
	var hud: BattleHud = host_node.get_battle_hud() if host_node.has_method("get_battle_hud") else null
	if hud == null:
		Log.error("SlotMachineMode：战斗 HUD 缺失，拉霸不可用")
		return false
	var widget := hud.get_seed_bank_widget()
	if widget == null or widget.bank == null:
		Log.error("SlotMachineMode：卡槽控件缺失，拉霸不可用")
		return false
	_bank = widget.bank
	_view = SlotMachineView.new()
	widget.attach_slot_view(_view)
	if not _view.setup():
		Log.error("SlotMachineMode：拉霸视图装配失败")
		_view.queue_free()
		_view = null
		return false
	_view.lever_pressed.connect(_on_lever_pressed)
	for i in SlotMachineView.REEL_COUNT:
		var reel := _view.get_reel(i)
		if reel == null:
			continue
		reel.set_faces(_face_spec(_faces[i]), _face_spec(_faces[i]))
		reel.set_spinning(false)
	_view.set_message(ADVICE_PULL)
	_view.set_lever_flash(_roll_count < LEVER_FLASH_ROLLS)
	## 原版第一次拉杆之前不掉天降阳光：先掐住，拉到第一把再放开
	_pause_sky_sun()
	_rng.randomize()
	return true


func get_view() -> SlotMachineView:
	return _view


## 每帧：推进卷轴（100Hz 逻辑帧）、查是否过关、刷手柄闪烁 / 待机字幕
func _process(delta: float) -> void:
	if _bank == null or _view == null:
		return
	_advance_tick_clock(delta)
	_render_reels()
	_check_win()
	if not _spinning and not _win_reported:
		_refresh_idle_advice()


func clear_packets() -> void:
	for packet in _packets:
		if is_instance_valid(packet):
			packet.queue_free()
	_packets.clear()


#region 拉杆 / 卷轴
func _on_lever_pressed() -> void:
	if _spinning or _win_reported or _view == null or not _view.is_lever_ready():
		return
	## 手上端着免费植物时，原版把光标当成「非普通」状态，拉杆不响应
	if host != null and host.has_method("get_hand_system"):
		var hand: HandSystem = host.get_hand_system()
		if hand != null and hand.has_item():
			return
	if _bank.get_available_sun() < PULL_COST:
		_play_sfx(BUZZER_SOUND)
		_flash_sun()
		return
	_bank.set_sun(_bank.get_available_sun() - PULL_COST)
	_play_sfx(SPIN_SOUND)
	_roll_count += 1
	_view.set_lever_flash(_roll_count < LEVER_FLASH_ROLLS)
	_view.set_message("")
	_view.play_pull()
	_resume_sky_sun_once()
	for i in SlotMachineView.REEL_COUNT:
		_countdowns[i] = SPIN_COUNTDOWN
		_positions[i] = 0.0
		_next_faces[i] = _pick_next_face(i)
	_spinning = true
	_tick_accum = 0.0


## 原版每 tick：位置 += flips*0.01，到 1 就换面；倒计时归零时再给一帧把这张翻完
func _advance_tick_clock(delta: float) -> void:
	if not _spinning:
		return
	_tick_accum += delta * TICKS_PER_SECOND
	var ticks := mini(int(_tick_accum), 20)
	if ticks <= 0:
		return
	_tick_accum -= float(int(_tick_accum))
	for _tick in ticks:
		var any_spinning := false
		for i in SlotMachineView.REEL_COUNT:
			if _countdowns[i] <= 0:
				continue
			any_spinning = true
			_countdowns[i] -= 1
			_positions[i] += _flips_per_tick(_countdowns[i]) * SECONDS_PER_TICK
			if _positions[i] >= 1.0:
				_faces[i] = _next_faces[i]
				if _countdowns[i] <= 0:
					_positions[i] = 0.0
				else:
					_positions[i] -= 1.0
					_next_faces[i] = _pick_next_face(i)
			elif _countdowns[i] <= 0:
				_countdowns[i] = 1
		if not any_spinning:
			break
	if not _any_reel_spinning():
		_finish_spin()


func _any_reel_spinning() -> bool:
	for countdown in _countdowns:
		if countdown > 0:
			return true
	return false


## 原版 `PvzpAnimateCurveFloat(400, 0, countdown, 6, 2)`
func _flips_per_tick(countdown: int) -> float:
	var progress := clampf((SPIN_TIME - float(countdown)) / SPIN_TIME, 0.0, 1.0)
	return lerpf(FLIPS_PER_SEC_FAST, FLIPS_PER_SEC_SLOW, progress)


func _render_reels() -> void:
	if _view == null:
		return
	for i in SlotMachineView.REEL_COUNT:
		var reel := _view.get_reel(i)
		if reel == null:
			continue
		reel.set_faces(_face_spec(_faces[i]), _face_spec(_next_faces[i]))
		reel.set_scroll(_positions[i])
		reel.set_spinning(_countdowns[i] > 0)


func _finish_spin() -> void:
	_spinning = false
	for i in SlotMachineView.REEL_COUNT:
		_positions[i] = 0.0
		_next_faces[i] = _faces[i]
	_render_reels()
	_play_sfx(WIN_SOUND)
	_view.play_return()
	_award()
	if _win_reported:
		return
	_view.set_message(ADVICE_SPIN_AGAIN)
#endregion


#region 抽面权重
func _pick_next_face(reel: int) -> int:
	var weights := _face_weights(reel)
	var total := 0
	for weight in weights:
		total += weight
	var roll := _rng.randi_range(0, maxi(total - 1, 0))
	for face in FACE_COUNT:
		roll -= weights[face]
		if roll < 0:
			return face
	return FACE_COUNT - 1


## 权重：向日葵 / 寒冰豌豆 / 坚果 / 阳光各 100、钻石 30，豌豆 200→100；
## 第三根卷轴抽到与前两根「下一面」相同的数（钻石除外）时 ×1.5
func _face_weights(reel: int) -> Array[int]:
	var weights: Array[int] = []
	var peashooters := _count_plants(PEASHOOTER_PLANT)
	for face in FACE_COUNT:
		var weight := BASE_WEIGHT
		if face == Face.PEASHOOTER:
			var ratio := clampf(float(peashooters) / float(PEASHOOTER_FULL_COUNT), 0.0, 1.0)
			weight = int(round(lerpf(float(PEASHOOTER_WEIGHT_MAX),
				float(PEASHOOTER_WEIGHT_MIN), ratio)))
		elif face == Face.DIAMOND:
			weight = DIAMOND_WEIGHT
		if reel == SlotMachineView.REEL_COUNT - 1 and face != Face.DIAMOND:
			if face == _next_faces[0] or face == _next_faces[1]:
				weight = int(round(float(weight) * THIRD_REEL_BONUS))
		weights.append(weight)
	return weights
#endregion


#region 奖励
## 停稳结算：三个相同 / 两个相同（原版 `Challenge::UpdateSlotMachine`）
func _award() -> void:
	var a := _faces[0]
	var b := _faces[1]
	var c := _faces[2]
	if a == b and b == c:
		_award_all_same(a)
	elif a == b or b == c or a == c:
		var matched := a if (a == b or a == c) else b
		_award_pair(matched)
	_check_win()


func _award_all_same(face: int) -> void:
	match face:
		Face.DIAMOND:
			_view.set_message(ADVICE_DIAMOND_JACKPOT)
			for i in 5:
				_drop_coin(COIN_START_X + THREE_DIAMOND_STEP * float(i))
		Face.SUN:
			_view.set_message(ADVICE_SUN_JACKPOT)
			for i in 20:
				_drop_sun(COIN_START_X + THREE_SUN_STEP * float(i))
		_:
			_view.set_message(ADVICE_THREE_OF_A_KIND)
			for i in 3:
				_drop_seed_packet(FACE_PLANTS[face], COIN_START_X + THREE_PACKET_STEP * float(i))
			_point_out_packets()


func _award_pair(face: int) -> void:
	match face:
		Face.DIAMOND:
			_view.set_message(ADVICE_TWO_DIAMONDS)
			_drop_coin(PAIR_X)
		Face.SUN:
			_view.set_message(ADVICE_TWO_SUNS)
			for i in 4:
				_drop_sun(COIN_START_X + PAIR_SUN_STEP * float(i))
		_:
			_view.set_message(ADVICE_TWO_OF_A_KIND)
			_drop_seed_packet(FACE_PLANTS[face], PAIR_X)
			_point_out_packets()


## 阳光不够：卡槽上的阳光数红黑闪（`SeedBankWidget.flash_out_of_money()`）
func _flash_sun() -> void:
	if host == null or not host.has_method("get_battle_hud"):
		return
	var hud: BattleHud = host.get_battle_hud()
	if hud == null:
		return
	var widget := hud.get_seed_bank_widget()
	if widget != null:
		widget.flash_out_of_money()


## 掉一颗钻石：走项目已有的钻石币（值 100 阳光，点一下进钱袋）
func _drop_coin(screen_x: float) -> void:
	if host == null or not host.has_method("drop_bowling_coin"):
		return
	host.drop_bowling_coin(&"diamond", Vector2(screen_x, REWARD_Y))


## 掉一枚阳光币：从机器里弹出来落在地上（`SkySunSpawner` 那颗，值 25）
func _drop_sun(screen_x: float) -> void:
	if host == null or not host.has_method("get_sun_spawner"):
		return
	var spawner: Node = host.get_sun_spawner()
	if spawner == null or not spawner.has_method("spawn_from_plant"):
		return
	spawner.spawn_from_plant(Vector2(screen_x, REWARD_Y) + Sun.CENTER_OFFSET, SUN_VALUE)


## 掉一张免费种子包：卡面落在草坪上，点一下端着去种（原版 `COIN_USABLE_SEED_PACKET`）
func _drop_seed_packet(plant_id: StringName, screen_x: float) -> void:
	if manager == null:
		return
	var card := _find_card(plant_id)
	if card == null:
		Log.error("SlotMachineMode：%s 没有登记卡片，免费种子包没有掉出来" % String(plant_id))
		return
	var battlefield := manager.get_battlefield()
	if battlefield == null:
		return
	var packet := AssetRegistry.instantiate(PACKET_SCENE) as SeedPacketWidget
	if packet == null:
		Log.error("SlotMachineMode：卡面场景取不到，免费种子包没有掉出来")
		return
	packet.name = "SlotPrizePacket_%s" % String(plant_id)
	packet.z_index = PACKET_Z_INDEX
	packet.size = PACKET_SIZE
	battlefield.add_child(packet)
	if not packet.setup(0, card):
		packet.queue_free()
		return
	## 免费卡口径：不画价格、不判冷却（原版 `aDrawCost = false`）
	packet.set_conveyor_mode()
	packet.clicked.connect(_on_seed_packet_clicked.bind(packet))
	var land := Vector2(screen_x - PACKET_SIZE.x * 0.5, REWARD_Y + PACKET_SIZE.y * 0.5)
	packet.position = land - Vector2(0.0, PACKET_DROP_HEIGHT)
	var tween := packet.create_tween()
	tween.tween_property(packet, "position", land, 0.28) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_packets.append(packet)
	## 到点没收：原版这张卡只存在 15 秒
	var expire := func() -> void:
		if not is_instance_valid(packet):
			return
		_packets.erase(packet)
		packet.queue_free()
	get_tree().create_timer(PACKET_LIFE_SECONDS, false).timeout.connect(expire)


func _point_out_packets() -> void:
	hint("点一下免费种子包，端着去种！")


func _on_seed_packet_clicked(_index: int, packet: SeedPacketWidget) -> void:
	if not is_instance_valid(packet) or _win_reported:
		return
	if host == null or not host.has_method("get_hand_system"):
		return
	var hand: HandSystem = host.get_hand_system()
	if hand == null or hand.has_item():
		return
	var card := packet.card
	if card == null:
		return
	var item := HeldItem.new()
	item.setup(card.id, "%s（免费）" % card.display_name, _on_hand_place)
	item.payload = {"plant_id": card.plant_id, "slot_packet": true}
	item.preview_node = host.make_plant_preview(card) if host.has_method("make_plant_preview") else null
	item.cursor_offset = HAND_PREVIEW_OFFSET
	item.hint_filter = _can_plant_hint
	if not hand.take(item):
		if item.preview_node != null and is_instance_valid(item.preview_node):
			item.preview_node.free()
		return
	if item.preview_node is PlantAnimator:
		(item.preview_node as PlantAnimator).play_static(card.thumbnail_animation)
	_packets.erase(packet)
	packet.queue_free()


## 端着免费植物落地：走系统摆位（不扣阳光），水面 / 屋顶 / 已有植物照样拦
func _on_hand_place(item: HeldItem, at: Vector2) -> bool:
	if manager == null or item == null or not (item.payload is Dictionary):
		return false
	if not _is_operation_allowed():
		return false
	var plant_id := StringName((item.payload as Dictionary).get("plant_id", &""))
	var map := manager.get_map()
	if map == null:
		return false
	var cell := map.get_cell_at(at)
	if cell.x < 0:
		return false
	var plant := manager.place_free_plant(plant_id, cell.y, cell.x)
	if plant == null:
		return false
	_play_sfx(PLANT_SOUND)
	return true


## 操作提示：手里这张免费种子包能种在哪
func _can_plant_hint(cell: Vector2i) -> bool:
	if manager == null or cell.x < 0 or not _is_operation_allowed():
		return false
	var hand: HandSystem = host.get_hand_system() if host.has_method("get_hand_system") else null
	if hand == null or not hand.has_item():
		return false
	var item := hand.get_item()
	if item == null or not (item.payload is Dictionary):
		return false
	var plant_id := StringName((item.payload as Dictionary).get("plant_id", &""))
	return manager.get_plant_place_reject_reason(plant_id, cell.y, cell.x).is_empty()


func _is_operation_allowed() -> bool:
	if host != null and host.has_method("is_operation_allowed"):
		return host.is_operation_allowed()
	return true


## 胜利：原版 `UpdateSlotMachine` 在阳光 ≥ 2000 时掉奖杯；这里由关卡每帧读 `slot_award_ready`
func _check_win() -> void:
	if _win_reported or _bank == null or level == null or level.slot_win_sun <= 0:
		return
	var sun := _bank.get_available_sun()
	if sun >= level.slot_win_sun:
		_win_reported = true
		level.slot_award_ready = true
		_view.set_message("")
		_view.set_lever_flash(false)
	elif sun >= level.slot_win_sun - 100:
		if _view != null and _view.get_message().is_empty():
			_view.set_message(ADVICE_ALMOST_THERE)


## 没转、没赢的时候：机器上循环显示「再拉一次！」；从没拉过就提示怎么玩
func _refresh_idle_advice() -> void:
	if _view == null or _spinning:
		return
	if _view.get_message().is_empty():
		_view.set_message(ADVICE_PULL if _roll_count == 0 else ADVICE_SPIN_AGAIN)
#endregion


#region 小工具
func _face_spec(face: int) -> Dictionary:
	match face:
		Face.SUN:
			return {"prize": 5}
		Face.DIAMOND:
			return {"prize": 6}
	return {"plant_id": FACE_PLANTS[face]}


func _find_card(plant_id: StringName) -> CardDef:
	return CardRegistry.find(ModLoader.registries, plant_id)


func _count_plants(plant_id: StringName) -> int:
	if manager == null:
		return 0
	var count := 0
	for plant in manager.get_plants():
		if plant != null and is_instance_valid(plant) and plant.id == plant_id:
			count += 1
	return count


func _play_sfx(path: String) -> void:
	var stream := AssetRegistry.get_audio(path)
	if stream != null:
		SoundManager.play_sfx_with_pool(stream)


func _pause_sky_sun() -> void:
	if host == null or not host.has_method("get_sun_spawner"):
		return
	var spawner: Node = host.get_sun_spawner()
	if spawner != null and spawner.has_method("set_enabled"):
		spawner.set_enabled(false)


func _resume_sky_sun_once() -> void:
	if _sky_sun_resumed:
		return
	_sky_sun_resumed = true
	if host == null or not host.has_method("get_sun_spawner"):
		return
	var spawner: Node = host.get_sun_spawner()
	if spawner != null and spawner.has_method("set_enabled"):
		spawner.set_enabled(true)
#endregion
