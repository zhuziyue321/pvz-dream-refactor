class_name BeghouledMode
extends BattleMode
## 僵尸迷阵（原版 `GAMEMODE_CHALLENGE_BEGHOULED`）与「僵尸迷阵 旋风」
## （`GAMEMODE_CHALLENGE_BEGHOULED_TWIST`）共用的三消盘面。
##
## 原版这一整块逻辑住在 `Challenge.cpp`（`BeghouledMouseDown` / `BeghouledDragUpdate` /
## `BeghouledRotateMatch` / `BeghouledRemoveMatches` / `BeghouledMakePlantsFall` …），
## 本作按「模式节点」落位：宿主只负责建节点、关卡脚本只排入场 / 开打 / 结算，
## 盘面、输入、配对、掉落、弹坑、升级包全在这里。
##
## 玩法（原版口径，见 `Challenge.cpp`）：
##   · 夜前院 5 行 × 8 列铺满植物（第 9 列留空给僵尸走进来）；
##   · 拖动一株到相邻格（位移 >= 10px 就结算，不是点两下）；旋风版点 2x2 顺时针转一格；
##   · 三个及以上同类横 / 竖连线消失，每连一次记 1 分，满 75 分过关；
##   · 每连给阳光：n 连 = clamp(n-2 + 本步第几连, 1, 5) × 25（5 连额外 +2）；
##   · 僵尸吃掉一株留永久弹坑（不能种 / 不能落），200 阳光填；100 阳光重排；
##   · 三档升级（1000 双重射手 / 500 大喷菇 / 250 高坚果）买一次永久生效；
##   · 没有小推车，僵尸进屋直接判负；波次发完继续挂着，不会因为「打完最后一波」判胜。

## 原版 `BEGHOULED_MAX_GRIDSIZEX` / `Y`（棋盘 8 列 × 5 行；第 9 列是僵尸入场通道）
const BOARD_COLS := 8
const BOARD_ROWS := 5
## 原版 `BEGHOULED_WINNING_SCORE`
const WIN_SCORE := 75
## 原版 100 阳光重排、200 阳光填弹坑
const SHUFFLE_SUN := 100
const CRATER_SUN := 200
## 原版拖动 10 像素就算一次交换（`BeghouledDragUpdate`）
const SWAP_THRESHOLD := 10.0
## 原版 `BeghouledScore` 战后阳光先在格子上弹一下再给
const SUN_VALUE := 25

## 开局盘面的六种植物（原版 `BeghouledMakeStartBoard` 的 `aSeedList`）
const START_PLANTS: Array[StringName] = [
	&"pvz:peashooter",
	&"pvz:wall_nut",
	&"pvz:snow_pea",
	&"pvz:puff_shroom",
	&"pvz:starfruit",
	&"pvz:magnet_shroom",
]
## 三档升级：原版 `aUpgradeList`（from / to / 价格）
const UPGRADE_LIST: Array[Dictionary] = [
	{"from": &"pvz:peashooter", "to": &"pvz:repeater", "sun": 1000},
	{"from": &"pvz:puff_shroom", "to": &"pvz:fume_shroom", "sun": 500},
	{"from": &"pvz:wall_nut", "to": &"pvz:tall_nut", "sun": 250},
]
## 升级包在卡槽里的下标（0~2 升级，3 刷新，4 填坑）
const PACKET_SHUFFLE := 3
const PACKET_CRATER := 4

const CRATER_TEXTURE := "res://pak/images/crater.png"
const TWIST_OVERLAY_TEXTURE := "res://pak/images/Beghouled_Twist_overlay.png"
const MATCH_SOUND := "res://pak/sounds/chime.ogg"
const FLOOP_SOUND := "res://pak/sounds/floop.ogg"
const BUZZER_SOUND := "res://pak/sounds/buzzer.ogg"

## 文本（原版 LawnStrings 的中文版）
const ADVICE_DRAG := "点击并拖动来使3个相同植物配对"
const ADVICE_TWIST := "点击并扭转来使3个相同植物配对"
const ADVICE_NO_MOVES := "没有可以移动的植物了！"
const ADVICE_CRATER_1 := "僵尸们吃掉了你的一株植物！"
const ADVICE_CRATER_2 := "花点阳光来填平地上的弹坑！"
const ADVICE_SAVE_SUN := "收集阳光来升级你的植物们！"
const ADVICE_ALMOST := "再完成5组配对！"

## 旋风版（点 2x2 旋转）而不是拖动交换
var twist: bool = false
## 已配对次数（= 分数；一次横 / 竖连线各记 1）
var score: int = 0

var _running := false
var _resolving := false
## 拖动状态：从哪一格按下、按下时的视口坐标（位移 >= 10px 才结算）
var _drag_active := false
var _drag_cell := Vector2i(-1, -1)
var _drag_start := Vector2.ZERO
## 弹坑：Vector2i(列, 行) → Sprite2D（原版 `mBeghouledEated` 是**永久**的，填掉才清）
var _craters: Dictionary = {}
## 三档升级是否已买（买过的 from 植物以后长出来直接是 to）
var _upgrades: Array[bool] = [false, false, false]
## 卡槽第一次露出升级 / 刷新包了没有
var _packets_revealed := false
## 填坑包加进卡槽了没有（原版 `mNumPackets` 从 4 变 5 后不再退回 4）
var _crater_packet_added := false
## 填坑包现在能不能点（有弹坑才行）
var _crater_packet_ready := false
## 「再完成 5 组配对」提示过没有
var _almost_hinted := false
## 「花点阳光来填平弹坑」提示过没有（原版 `ADVICE_BEGHOULED_USE_CRATER_2` 只提示一次）
var _crater_use_hinted := false
## 第 5 张包刚出现时先让「僵尸吃掉了植物」那条提示播完，再提示去填坑
var _crater_use_delay := 0.0
## 死局：没路可走时倒计时 5 秒，到点免费重排（原版 `BeghouledCheckStuckState` 的 500 tick）
var _stuck_left := -1.0
## 环境提示：每 15 秒闪一次可动的一对（原版 `BeghouledFlashAMatch`）
var _flash_left := 15.0
var _highlight: ColorRect = null
var _twist_hover: TextureRect = null
var _twist_cell := Vector2i(-1, -1)
var _rng := RandomNumberGenerator.new()


func setup_mode(battle_manager: BattleManager, level_def: BattleLevel, host_node: Node = null) -> bool:
	if not super.setup_mode(battle_manager, level_def, host_node):
		return false
	_rng.randomize()
	_build_overlays()
	if manager.plant_removed.is_connected(_on_plant_removed):
		manager.plant_removed.disconnect(_on_plant_removed)
	manager.plant_removed.connect(_on_plant_removed)
	set_process(true)
	return true


func _build_overlays() -> void:
	var map := manager.get_map()
	if map == null:
		return
	var lawn := map.get_lawn()
	_highlight = ColorRect.new()
	_highlight.name = "BeghouledHighlight"
	_highlight.size = Vector2(80, 100)
	_highlight.color = Color(1.0, 1.0, 0.55, 0.28)
	_highlight.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_highlight.z_index = 9
	_highlight.visible = false
	lawn.add_child(_highlight)
	if twist:
		var texture := AssetRegistry.get_texture(TWIST_OVERLAY_TEXTURE)
		if texture != null:
			_twist_hover = TextureRect.new()
			_twist_hover.name = "BeghouledTwistOverlay"
			_twist_hover.texture = texture
			_twist_hover.size = Vector2(160, 160)
			_twist_hover.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			_twist_hover.stretch_mode = TextureRect.STRETCH_SCALE
			_twist_hover.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_twist_hover.modulate = Color(1, 1, 1, 0.85)
			_twist_hover.z_index = 1000
			_twist_hover.visible = false
			lawn.add_child(_twist_hover)


#region 摆场
## 铺满 40 格（避开开局就有三连）并让植物从上方落进来（原版 `BeghouledMakeStartBoard`）
func setup_board() -> bool:
	if manager == null:
		return false
	var map := manager.get_map()
	if map == null:
		return false
	var grid: Dictionary = {}
	for lane in BOARD_ROWS:
		for col in BOARD_COLS:
			var plant_id := _pick_initial_type(grid, col, lane)
			grid[Vector2i(col, lane)] = plant_id
			var plant := manager.spawn_plant_at(plant_id, lane, col)
			if plant == null:
				Log.error("僵尸迷阵：(%d, %d) 的 %s 摆不下来" % [lane, col, String(plant_id)])
				continue
			var target := plant.position
			plant.position = target + Vector2(0.0, -100.0 * float(lane + 1))
			var tween := create_tween()
			tween.tween_property(plant, "position", target, 0.35 + 0.05 * float(BOARD_ROWS - lane))
	## 卡槽：底板与阳光数开局就在，五张卡先全藏（原版 `mNumPackets = 0`）
	var hud := _hud()
	if hud != null:
		hud.introduce_seed_bank()
		for i in 5:
			hud.set_packet_visible(i, false)
		hud.set_packet_face(PACKET_SHUFFLE, "res://assets/images/ui/ui_card/SeedPacket_Beghouled_Refresh.png")
		hud.set_packet_face(PACKET_CRATER, "res://assets/images/ui/ui_card/SeedPacket_Beghouled_Fill.png")
	_running = true
	return true


## 开局选一株不会立刻成三连的（原版 `BeghouledPickSeed`：优先避开，扭 10 次还不行就随便）
func _pick_initial_type(grid: Dictionary, col: int, lane: int) -> StringName:
	for _attempt in 20:
		var candidate: StringName = _random_type()
		grid[Vector2i(col, lane)] = candidate
		if _match_groups(grid).is_empty():
			grid.erase(Vector2i(col, lane))
			return candidate
	grid.erase(Vector2i(col, lane))
	return _random_type()


func _random_type() -> StringName:
	var pool := START_PLANTS
	return pool[_rng.randi_range(0, pool.size() - 1)]


## 未来的随机株：买过升级就把 from 换成 to（原版 `BeghouledPickSeed` 也会走升级后的表）
func _pick_type() -> StringName:
	var plant_id := _random_type()
	for i in UPGRADE_LIST.size():
		if _upgrades[i] and plant_id == StringName(UPGRADE_LIST[i]["from"]):
			return StringName(UPGRADE_LIST[i]["to"])
	return plant_id
#endregion


#region 入场提示
func show_intro_hint() -> void:
	hint(ADVICE_TWIST if twist else ADVICE_DRAG)


## 第一次配对后才把升级 / 刷新包放出来
func _reveal_packets() -> void:
	if _packets_revealed:
		return
	_packets_revealed = true
	var hud := _hud()
	if hud == null:
		return
	for i in 4:
		hud.set_packet_visible(i, true)
	if not _craters.is_empty():
		_crater_packet_added = true
		hud.set_packet_visible(PACKET_CRATER, true)
		_crater_use_delay = 3.0
	_sync_crater_packet()
	hint(ADVICE_SAVE_SUN)


## 原版 `BeghouledUpdateCraters()`：第 5 张包一旦加进来就不再撤掉，
## 只按「场上有没有弹坑」在可用 / 置灰之间切（`mNumPackets` 不会从 5 退回 4）。
func _sync_crater_packet() -> void:
	var hud := _hud()
	if hud == null or not _packets_revealed:
		return
	var has_crater := not _craters.is_empty()
	if not _crater_packet_added:
		if not has_crater:
			return
		_crater_packet_added = true
		hud.set_packet_visible(PACKET_CRATER, true)
	elif has_crater == _crater_packet_ready:
		return
	_crater_packet_ready = has_crater
	var bank := manager.get_seed_bank() if manager != null else null
	if bank != null:
		var packet := bank.get_packet(PACKET_CRATER) if bank.has_method("get_packet") else null
		if packet != null:
			packet.set_cooldown_left(0.0 if has_crater else 99999.0)
#endregion


#region 输入
## 宿主 `_unhandled_input` 转发：按下时记起点（拖动）或直接旋转（旋风）
func handle_pointer_down(board_point: Vector2) -> bool:
	if not _can_interact():
		return false
	var map := manager.get_map()
	if map == null:
		return false
	var cell := map.get_cell_at(board_point)
	if cell.x < 0 or cell.x >= BOARD_COLS or cell.y < 0 or cell.y >= BOARD_ROWS:
		return false
	if twist:
		var twist_cell := _twist_anchor_at(board_point)
		if twist_cell.x < 0:
			return false
		_try_twist(twist_cell)
		return true
	if manager.get_plant_at(cell.y, cell.x) == null:
		return false
	_drag_active = true
	_drag_cell = cell
	_drag_start = get_viewport().get_mouse_position()
	return true


## 拖动 / 松手走 `_input`：按下之后才有的整段鼠标轨迹（GUI 吃掉也照样收得到）
func _input(event: InputEvent) -> void:
	if not _drag_active:
		return
	if event is InputEventMouseMotion:
		if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			_drag_active = false
			return
		var motion := event as InputEventMouseMotion
		var delta := motion.position - _drag_start
		if absf(delta.x) < SWAP_THRESHOLD and absf(delta.y) < SWAP_THRESHOLD:
			return
		_drag_active = false
		_try_drag(_drag_cell, delta)
	elif event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index == MOUSE_BUTTON_LEFT and not button.pressed:
			_drag_active = false


func _process(delta: float) -> void:
	if not _running or manager == null:
		return
	if _highlight != null:
		_highlight.visible = false
	if twist:
		_update_twist_hover()
	if not _can_interact():
		return
	if _crater_use_delay > 0.0:
		_crater_use_delay -= delta
	if not _crater_use_hinted and _crater_packet_added and _crater_use_delay <= 0.0 \
			and not _craters.is_empty():
		var bank := manager.get_seed_bank()
		## 原版 `ADVICE_BEGHOULED_USE_CRATER_2`：有坑、包里第 5 格在、且已经攒够 200
		if bank != null and bank.sun >= CRATER_SUN:
			_crater_use_hinted = true
			hint(ADVICE_CRATER_2)
	if _stuck_left > 0.0 and not _resolving:
		_stuck_left -= delta
		if _stuck_left <= 0.0:
			_stuck_left = -1.0
			_free_shuffle()
	_flash_left -= delta
	if _flash_left <= 0.0:
		_flash_left = 15.0
		_flash_a_match()


func _can_interact() -> bool:
	if not _running or _resolving:
		return false
	if host == null or not is_instance_valid(host):
		return false
	if host.has_method("is_operation_allowed") and not host.is_operation_allowed():
		return false
	if get_tree().paused:
		return false
	if GlobalUtils.is_modal_overlay_open():
		return false
	return not is_battle_over()


func _try_drag(from_cell: Vector2i, delta: Vector2) -> void:
	var direction := Vector2i(signi(int(delta.x)), 0) \
		if absf(delta.x) > absf(delta.y) else Vector2i(0, signi(int(delta.y)))
	var to_cell := from_cell + direction
	var plant_from := manager.get_plant_at(from_cell.y, from_cell.x)
	if plant_from == null or not _in_board(to_cell) or _craters.has(to_cell):
		if plant_from != null:
			_nudge(plant_from, Vector2(direction.x, direction.y) * 30.0)
		_play(FLOOP_SOUND)
		return
	var plant_to := manager.get_plant_at(to_cell.y, to_cell.x)
	var grid := _grid()
	var type_from: StringName = grid.get(from_cell, &"")
	var type_to: StringName = grid.get(to_cell, &"")
	if type_to != &"":
		grid[from_cell] = type_to
		grid[to_cell] = type_from
	else:
		grid.erase(from_cell)
		grid[to_cell] = type_from
	if _match_groups(grid).is_empty():
		_nudge(plant_from, Vector2(direction.x, direction.y) * 30.0)
		_play(FLOOP_SOUND)
		return
	## 交换成立：两株（或一株 + 空格）一起挪，落地后再结算（原版 `mChallengeState = MOVING`）
	_resolving = true
	var from_pos := plant_from.position
	manager.relocate_plant(plant_from, to_cell.y, to_cell.x)
	plant_from.position = from_pos
	var tween := create_tween()
	tween.tween_property(plant_from, "position", manager.get_map().get_plant_anchor(to_cell.x, to_cell.y), 0.18)
	if plant_to != null:
		var to_pos := plant_to.position
		manager.relocate_plant(plant_to, from_cell.y, from_cell.x)
		plant_to.position = to_pos
		tween.parallel().tween_property(plant_to, "position",
			manager.get_map().get_plant_anchor(from_cell.x, from_cell.y), 0.18)
	await tween.finished
	_resolving = false
	await _resolve_board()


## 旋风点哪一格：原版 `BeghouledTwistSquareFromMouse()` 先把鼠标减 (40, 40) 再取格，
## 即点 2x2 的中间；越出 0..6 / 0..3 就不算（不是往里夹）
func _twist_anchor_at(board_point: Vector2) -> Vector2i:
	var map := manager.get_map()
	if map == null:
		return Vector2i(-1, -1)
	var cell := map.get_cell_at(board_point - Vector2(40, 40))
	if cell.x < 0 or cell.x > BOARD_COLS - 2 or cell.y < 0 or cell.y > BOARD_ROWS - 2:
		return Vector2i(-1, -1)
	return cell


## 旋风：顺时针转一格（原版 `BeghouledTwistMouseDown()`）
func _try_twist(top_left: Vector2i) -> void:
	var cells: Array[Vector2i] = [
		top_left,
		top_left + Vector2i(1, 0),
		top_left + Vector2i(0, 1),
		top_left + Vector2i(1, 1),
	]
	var plants: Array[Plant] = []
	for c: Vector2i in cells:
		var plant := manager.get_plant_at(c.y, c.x)
		if plant == null or _craters.has(c):
			return
		plants.append(plant)
	var grid := _grid()
	var types: Array[StringName] = []
	for c: Vector2i in cells:
		types.append(StringName(grid.get(c, &"")))
	## 顺时针：左上→右上→右下→左下→左上
	grid[cells[0]] = types[2]
	grid[cells[1]] = types[0]
	grid[cells[3]] = types[1]
	grid[cells[2]] = types[3]
	if _match_groups(grid).is_empty():
		var nudges: Array[Vector2] = [Vector2(20, 0), Vector2(0, 20), Vector2(0, -20), Vector2(-20, 0)]
		for i in plants.size():
			_nudge(plants[i], nudges[i])
		_play(FLOOP_SOUND)
		return
	_resolving = true
	var starts: Array[Vector2] = []
	for plant in plants:
		starts.append(plant.position)
	var targets: Array[int] = [1, 3, 0, 2]
	for i in plants.size():
		var target: Vector2i = cells[targets[i]]
		manager.relocate_plant(plants[i], target.y, target.x)
		plants[i].position = starts[i]
	var tween := create_tween()
	for i in plants.size():
		var target_cell: Vector2i = cells[targets[i]]
		tween.parallel().tween_property(plants[i], "position",
			manager.get_map().get_plant_anchor(target_cell.x, target_cell.y), 0.20)
	await tween.finished
	_resolving = false
	await _resolve_board()


func _in_board(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.x < BOARD_COLS and cell.y >= 0 and cell.y < BOARD_ROWS


func _nudge(plant: Plant, offset: Vector2) -> void:
	if plant == null or not is_instance_valid(plant):
		return
	var target := manager.get_map().get_plant_anchor(plant.col, plant.lane)
	var tween := create_tween()
	tween.tween_property(plant, "position", target + offset, 0.06)
	tween.tween_property(plant, "position", target, 0.12)


## 旋风版悬浮 2x2：四株都在才亮旋转图标
func _update_twist_hover() -> void:
	if _twist_hover == null:
		return
	if not _can_interact():
		_twist_hover.visible = false
		return
	var map := manager.get_map()
	if map == null:
		_twist_hover.visible = false
		return
	var cell := _twist_anchor_at(get_viewport().get_mouse_position() - map.get_battle_origin())
	if cell.x < 0:
		_twist_hover.visible = false
		_twist_cell = Vector2i(-1, -1)
		return
	var top_left := cell
	for c: Vector2i in [top_left, top_left + Vector2i(1, 0),
			top_left + Vector2i(0, 1), top_left + Vector2i(1, 1)]:
		if manager.get_plant_at(c.y, c.x) == null or _craters.has(c):
			_twist_hover.visible = false
			return
	_twist_cell = top_left
	var anchor := map.get_plant_anchor(top_left.x, top_left.y)
	_twist_hover.position = anchor + Vector2(0, 20)
	_twist_hover.visible = true
#endregion


#region 结算
func _grid() -> Dictionary:
	var grid: Dictionary = {}
	if manager == null:
		return grid
	for plant in manager.get_plants():
		if plant == null or not is_instance_valid(plant) or not plant.is_alive():
			continue
		if plant.lane < 0 or plant.lane >= BOARD_ROWS:
			continue
		if plant.col < 0 or plant.col >= BOARD_COLS:
			continue
		grid[Vector2i(plant.col, plant.lane)] = plant.id
	return grid


## 所有横 / 竖 >= 3 的连线（起点制：只在「前一格不同」的那一格起算，T / 十字各算两段）
func _match_groups(grid: Dictionary) -> Array:
	var groups: Array = []
	for row in BOARD_ROWS:
		for col in BOARD_COLS:
			var key := Vector2i(col, row)
			var type: StringName = grid.get(key, &"")
			if type == &"":
				continue
			## 横
			if col == 0 or grid.get(Vector2i(col - 1, row), &"") != type:
				var hcells: Array[Vector2i] = []
				var c := col
				while c < BOARD_COLS and grid.get(Vector2i(c, row), &"") == type:
					hcells.append(Vector2i(c, row))
					c += 1
				if hcells.size() >= 3:
					groups.append(hcells)
			## 竖
			if row == 0 or grid.get(Vector2i(col, row - 1), &"") != type:
				var vcells: Array[Vector2i] = []
				var r := row
				while r < BOARD_ROWS and grid.get(Vector2i(col, r), &"") == type:
					vcells.append(Vector2i(col, r))
					r += 1
				if vcells.size() >= 3:
					groups.append(vcells)
	return groups


func _has_match(grid: Dictionary) -> bool:
	return not _match_groups(grid).is_empty()


## 结算循环：消 → 落 → 补 → 再看（级联），直到盘面没有三连
func _resolve_board() -> void:
	if not _running:
		return
	_resolving = true
	var guard := 0
	## 原版 `mBeghouledMatchesThisMove` 只在「整步落完、不再级联」后清零；
	## 级联里的第 2、3 段连线继续往后数，阳光才越掉越多
	var matches_this_move := 0
	while guard < 50:
		guard += 1
		var groups := _match_groups(_grid())
		if groups.is_empty():
			break
		for group: Array in groups:
			var won := _score_group(group, matches_this_move)
			matches_this_move += 1
			_remove_group(group)
			if won:
				_resolving = false
				_on_won()
				return
		await _apply_gravity_and_refill()
	_resolving = false
	if not _has_possible_move():
		_begin_stuck()
	else:
		_stuck_left = -1.0


## 一段连线记 1 分 + 掉阳光；返回是不是刚好到 75
func _score_group(group: Array, matches_this_move: int) -> bool:
	if score >= WIN_SCORE:
		return true
	var length := group.size()
	score = mini(score + 1, WIN_SCORE)
	_play(MATCH_SOUND)
	## 原版 `BeghouledScore()`：第一次得分才把 4 张包放进卡槽
	if not _packets_revealed:
		_reveal_packets()
	if score >= 70 and not _almost_hinted:
		_almost_hinted = true
		hint(ADVICE_ALMOST)
	if score >= WIN_SCORE:
		return true
	var count := length - 2 + matches_this_move
	if length >= 5:
		count += 2
	count = clampi(count, 1, 5)
	var first: Vector2i = group[0]
	var map := manager.get_map()
	if map == null:
		return false
	## 原版 `BeghouledScore()`：阳光堆在连线的中段（3 连 +80 / 4 连 +120 / 5 连 +160），
	## 横线加在 x、竖线加在 y
	var along := 80.0 if length == 3 else (120.0 if length == 4 else 160.0)
	var center := map.get_plant_anchor(first.x, first.y)
	var second: Vector2i = group[1]
	if second.y == first.y:
		center.x += along
	else:
		center.y += along
	var spawner := _sun_spawner()
	if spawner == null:
		return false
	for i in count:
		var offset := Vector2(20.0 * float(i) - 10.0 * float(count - 1), 0.0)
		spawner.spawn_from_plant(center + offset, SUN_VALUE)
	return false


func _remove_group(group: Array) -> void:
	for c: Vector2i in group:
		var plant := manager.get_plant_at(c.y, c.x)
		if plant == null:
			continue
		plant.set_death_cause(&"beghouled_match")
		plant.die()


## 下落 + 补充：先让上面的落进空位（弹坑挡住），再从顶上掉新株
func _apply_gravity_and_refill() -> void:
	var map := manager.get_map()
	if map == null:
		return
	var tween: Tween = null
	for col in BOARD_COLS:
		var write_row := BOARD_ROWS - 1
		for row in range(BOARD_ROWS - 1, -1, -1):
			if _craters.has(Vector2i(col, row)):
				write_row = row - 1
				continue
			var plant := manager.get_plant_at(row, col)
			if plant == null:
				continue
			if write_row != row:
				var start := plant.position
				manager.relocate_plant(plant, write_row, col)
				plant.position = start
				var distance := absi(write_row - row)
				if tween == null:
					tween = create_tween()
				tween.parallel().tween_property(plant, "position",
					map.get_plant_anchor(col, write_row), 0.12 * float(distance))
			write_row -= 1
	if tween != null:
		await tween.finished
	## 补新株：盘面已经有三连时允许继续级联（原版 `BeghouledPopulateBoard(aAllowMatches)`）
	var allow_matches := _has_match(_grid())
	var grid := _grid()
	var spawned := 0
	var fall_tween: Tween = null
	for col in BOARD_COLS:
		for row in BOARD_ROWS:
			var key := Vector2i(col, row)
			if _craters.has(key) or manager.get_plant_at(row, col) != null:
				continue
			var plant_id := _pick_fill_type(grid, col, row, allow_matches)
			grid[key] = plant_id
			var plant := manager.spawn_plant_at(plant_id, row, col)
			if plant == null:
				continue
			var target := plant.position
			plant.position = target + Vector2(0.0, -100.0 * float(row + 1))
			if fall_tween == null:
				fall_tween = create_tween()
			fall_tween.parallel().tween_property(plant, "position", target, 0.25 + 0.03 * float(row))
			spawned += 1
	if fall_tween != null:
		await fall_tween.finished


func _pick_fill_type(grid: Dictionary, col: int, row: int, allow_matches: bool) -> StringName:
	if allow_matches:
		return _pick_type()
	for _attempt in 10:
		var candidate := _pick_type()
		grid[Vector2i(col, row)] = candidate
		if not _has_match(grid):
			grid.erase(Vector2i(col, row))
			return candidate
	grid.erase(Vector2i(col, row))
	return _pick_type()
#endregion


#region 弹坑 / 死局
func _on_plant_removed(plant: Plant) -> void:
	if plant == null or not is_instance_valid(plant):
		return
	var cause := plant.death_cause
	if cause in [&"beghouled_match", &"beghouled_upgrade", &"beghouled_shuffle", &"beghouled_replace"]:
		return
	if plant.lane < 0 or plant.lane >= BOARD_ROWS or plant.col < 0 or plant.col >= BOARD_COLS:
		return
	var first_crater := _craters.is_empty()
	var adds_packet := _packets_revealed and not _crater_packet_added
	_add_crater(Vector2i(plant.col, plant.lane))
	## 原版 `BeghouledEated()`：只有「已经露出 4 张包、这是第 1 个坑」才弹
	## 「僵尸们吃掉了你的一株植物！」；坑在第一次配对前就有的话，等配对时静默加第 5 张
	if _running and adds_packet and first_crater:
		_crater_use_delay = 3.0
		hint(ADVICE_CRATER_1)


func _add_crater(cell: Vector2i) -> void:
	if _craters.has(cell):
		return
	var map := manager.get_map()
	if map == null:
		return
	var texture := AssetRegistry.get_texture(CRATER_TEXTURE)
	var sprite := Sprite2D.new()
	sprite.name = "BeghouledCrater"
	if texture != null:
		## crater.png 是 3 帧横排（每帧 60x61），裁第一帧
		var atlas := AtlasTexture.new()
		atlas.atlas = texture
		atlas.region = Rect2(0, 0, 60, 61)
		sprite.texture = atlas
	sprite.position = map.get_plant_anchor(cell.x, cell.y)
	sprite.z_index = cell.y * 50 + 5
	manager.get_battlefield().add_child(sprite)
	_craters[cell] = sprite
	_sync_crater_packet()


func _remove_crater(cell: Vector2i) -> void:
	var sprite: Sprite2D = _craters.get(cell, null)
	if sprite != null and is_instance_valid(sprite):
		sprite.queue_free()
	_craters.erase(cell)
	_sync_crater_packet()


func _begin_stuck() -> void:
	if _stuck_left > 0.0:
		return
	hint(ADVICE_NO_MOVES)
	_stuck_left = 5.0


## 免费重排（原版死局 / 刷新包共用：所有植物 Die，弹坑保留，然后落 + 补）
func _free_shuffle() -> void:
	if _resolving:
		return
	_resolving = true
	_stuck_left = -1.0
	for plant in manager.get_plants():
		if plant == null or not is_instance_valid(plant) or not plant.is_alive():
			continue
		if plant.lane < 0 or plant.lane >= BOARD_ROWS or plant.col < 0 or plant.col >= BOARD_COLS:
			continue
		plant.set_death_cause(&"beghouled_shuffle")
		plant.die()
	await _apply_gravity_and_refill()
	_resolving = false
	if not _has_possible_move():
		_begin_stuck()
#endregion


#region 可动性
func _has_possible_move() -> bool:
	var grid := _grid()
	if twist:
		for row in range(0, BOARD_ROWS - 1):
			for col in range(0, BOARD_COLS - 1):
				var cells: Array[Vector2i] = [Vector2i(col, row), Vector2i(col + 1, row),
					Vector2i(col, row + 1), Vector2i(col + 1, row + 1)]
				var ok := true
				for c: Vector2i in cells:
					if not grid.has(c) or _craters.has(c):
						ok = false
						break
				if not ok:
					continue
				var probe := grid.duplicate()
				var types: Array = [probe.get(cells[0]), probe.get(cells[1]),
					probe.get(cells[2]), probe.get(cells[3])]
				probe[cells[0]] = types[2]
				probe[cells[1]] = types[0]
				probe[cells[3]] = types[1]
				probe[cells[2]] = types[3]
				if _has_match(probe):
					return true
		return false
	for row in BOARD_ROWS:
		for col in BOARD_COLS:
			for dir: Vector2i in [Vector2i(1, 0), Vector2i(0, 1)]:
				var to := Vector2i(col, row) + dir
				if not _in_board(to) or _craters.has(to):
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
				if _has_match(probe):
					return true
	return false


## 每 15 秒闪一对可动的植物（原版 `BeghouledFlashAMatch`，纯提示不加分）
func _flash_a_match() -> void:
	if _resolving or not _running:
		return
	var grid := _grid()
	if twist:
		for row in range(0, BOARD_ROWS - 1):
			for col in range(0, BOARD_COLS - 1):
				var top_left := Vector2i(col, row)
				var cells: Array[Vector2i] = [top_left, top_left + Vector2i(1, 0),
					top_left + Vector2i(0, 1), top_left + Vector2i(1, 1)]
				var missing := false
				for c: Vector2i in cells:
					if not grid.has(c) or _craters.has(c):
						missing = true
						break
				if missing:
					continue
				var probe := grid.duplicate()
				var types: Array = [probe.get(cells[0]), probe.get(cells[1]),
					probe.get(cells[2]), probe.get(cells[3])]
				probe[cells[0]] = types[2]
				probe[cells[1]] = types[0]
				probe[cells[3]] = types[1]
				probe[cells[2]] = types[3]
				if _has_match(probe):
					_flash_cells(cells)
					return
		return
	for row in BOARD_ROWS:
		for col in BOARD_COLS:
			for dir: Vector2i in [Vector2i(1, 0), Vector2i(0, 1)]:
				var to := Vector2i(col, row) + dir
				if not _in_board(to) or _craters.has(to):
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
				if _has_match(probe):
					_flash_cells([from_key, to])
					return


func _flash_cells(cells: Array) -> void:
	for c: Vector2i in cells:
		var plant := manager.get_plant_at(c.y, c.x)
		if plant != null:
			plant.set_flash(1.0)
	var timer := get_tree().create_timer(0.5, false)
	timer.timeout.connect(func() -> void:
		for c: Vector2i in cells:
			var plant := manager.get_plant_at(c.y, c.x)
			if plant != null:
				plant.set_flash(0.0))
#endregion


#region 卡槽：升级 / 刷新 / 填坑
## 宿主选卡回调：属于本关的 5 张包就吃掉，返回 true（不再进手持物）
func try_buy_packet(index: int) -> bool:
	if index < 0 or index > PACKET_CRATER:
		return false
	if not _running:
		return false
	if _resolving:
		_play(BUZZER_SOUND)
		return true
	if index < UPGRADE_LIST.size():
		_buy_upgrade(index)
	elif index == PACKET_SHUFFLE:
		_buy_shuffle()
	else:
		_buy_crater()
	return true


func _buy_upgrade(index: int) -> void:
	if _upgrades[index]:
		_play(BUZZER_SOUND)
		return
	var bank := manager.get_seed_bank()
	if bank == null or not bank.try_use(index):
		_play(BUZZER_SOUND)
		return
	_upgrades[index] = true
	var from_id := StringName(UPGRADE_LIST[index]["from"])
	var to_id := StringName(UPGRADE_LIST[index]["to"])
	var targets: Array[Plant] = []
	for plant in manager.get_plants():
		if plant != null and is_instance_valid(plant) and plant.is_alive() and plant.id == from_id:
			if plant.lane >= 0 and plant.lane < BOARD_ROWS and plant.col >= 0 and plant.col < BOARD_COLS:
				targets.append(plant)
	for plant in targets:
		var lane := plant.lane
		var col := plant.col
		plant.set_death_cause(&"beghouled_upgrade")
		plant.die()
		manager.spawn_plant_at(to_id, lane, col)
	## 买过一次永久置灰（原版 `SeedPacket::Deactivate()`）
	var packet := bank.get_packet(index) if bank.has_method("get_packet") else null
	if packet != null:
		packet.set_cooldown_left(99999.0)


func _buy_shuffle() -> void:
	var bank := manager.get_seed_bank()
	if bank == null or not bank.try_use(PACKET_SHUFFLE):
		_play(BUZZER_SOUND)
		return
	_free_shuffle()


func _buy_crater() -> void:
	if _craters.is_empty():
		_play(BUZZER_SOUND)
		return
	var bank := manager.get_seed_bank()
	if bank == null or not bank.try_use(PACKET_CRATER):
		_play(BUZZER_SOUND)
		return
	var cell: Vector2i = _craters.keys()[0]
	for key: Vector2i in _craters.keys():
		if key.x < cell.x or (key.x == cell.x and key.y < cell.y):
			cell = key
	_remove_crater(cell)
	_free_after_crater()


## 填坑后要落 + 补（原版只把 `mBeghouledEated` 清掉，下一拍 UpdateBeghouled 走 falling）
func _free_after_crater() -> void:
	_resolving = true
	await _apply_gravity_and_refill()
	_resolving = false
	if not _has_possible_move():
		_begin_stuck()
#endregion


#region 收尾
func _on_won() -> void:
	_running = false
	_resolving = true
	_stuck_left = -1.0
	if _highlight != null:
		_highlight.visible = false
	if _twist_hover != null:
		_twist_hover.visible = false


func get_progress() -> float:
	return clampf(float(score) / float(WIN_SCORE), 0.0, 1.0)


func get_score() -> int:
	return score


func stop() -> void:
	_running = false
	_resolving = false
	_drag_active = false
	_stuck_left = -1.0
	if _highlight != null and is_instance_valid(_highlight):
		_highlight.visible = false
	if _twist_hover != null and is_instance_valid(_twist_hover):
		_twist_hover.visible = false
#endregion


#region 小工具
func _hud() -> BattleHud:
	if host != null and is_instance_valid(host) and host.has_method("get_battle_hud"):
		return host.get_battle_hud()
	return null


func _sun_spawner() -> SkySunSpawner:
	if host != null and is_instance_valid(host) and host.has_method("get_sun_spawner"):
		return host.get_sun_spawner()
	return null


func _play(path: String) -> void:
	var stream := AssetRegistry.get_audio(path)
	if stream != null:
		SoundManager.play_sfx_with_pool(stream)
#endregion
