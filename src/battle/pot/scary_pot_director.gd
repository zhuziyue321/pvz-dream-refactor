class_name ScaryPotDirector
extends Node
## 砸罐子关的「罐子层」（原版 `Challenge::ScaryPotterPopulate()` / `ScaryPotterOpenPot()`）
##
## 一关分几批罐子，每批配置写在关卡脚本里（[member BattleLevel.pot_batches]）：
##
##   {"columns": [6, 7, 8],              ## 这一批罐子摆在哪几列（每列 5 行，空格才摆）
##    "hint_pots": 0,                    ## 其中几只植物罐刷成绿叶提示罐（原版 POT_LEAF）
##    "zombie_hint_pots": 0,             ## 其中几只巨人罐刷成僵尸脸（原版换 `POT_ZOMBIE`）
##    "sun_pots": 0,                     ## 几只阳光罐（每只 1~3 颗阳光）
##    "plants": {"pvz:peashooter": 5, "pvz:squash": 5},
##    "zombies": {"pvz:normal": 4, "pvz:bucket": 1}}
##
## 一批什么时候算清：**罐子全砸开 + 场上没有活僵尸**（原版 `ScaryPotterIsCompleted()`）。
## 清完之后由关卡脚本清场、放戴夫台词、再摆下一批（原版 `PuzzleNextStageClear()` 的时序）。
##
## 罐子里开出植物时**不直接种**：发 `seed_packet_dropped`，由宿主崩一张可用种子包到草坪上
## （原版 `COIN_USABLE_SEED_PACKET`，玩家自己捡、自己找格子种）。开出僵尸则原地放出来。

## 一批清完（罐子空 + 无活僵尸）
signal batch_cleared
## 开出一张可用种子包：植物 id + 棋盘坐标（罐子底边中点，宿主自己往上摆卡）
signal seed_packet_dropped(plant_id: StringName, board_position: Vector2)
## 阳光罐砸开：格子左上角 + 要几颗阳光（原版 `SCARYPOT_SUN` 的 `AddCoin(..., COIN_SUN)`）
signal sun_pot_dropped(board_position: Vector2, count: int)

## 罐子行号从 0 到 `get_row_count()-1`
var _manager: BattleManager = null
var _host: Node = null
## 批次配置（深拷贝，关卡脚本之后改字段不影响本关）
var _batches: Array = []
## 场上还立着的罐子
var _pots: Array[ScaryPot] = []
## 这一批现在能不能砸（开场前 / 换批对话期间关掉）
var _active := false
## 这一批已经清完（`wait_batch_cleared()` 之前就清完时靠它直接返回）
var _cleared := false
## 同一时刻只抡一把锤子（原版 `mChallengeState == CHALLENGE_STATE_MALLET`）
var _hammer_busy := false


func setup(manager: BattleManager, host: Node, batches: Array) -> bool:
	if manager == null or host == null:
		Log.error("砸罐子：管理器或宿主为空，罐子层没有装上")
		return false
	_manager = manager
	_host = host
	_batches = batches.duplicate(true)
	## 僵尸死 / 离场都要重判「这一批清完没有」；管理器没有 `zombie_removed`，
	## 死亡那一拍 + 宿主每帧的 `is_batch_cleared()` 轮询足够（推车把僵尸推走也走 `died`）
	_manager.zombie_died.connect(_on_zombie_gone)
	## 小丑僵尸炸开要带着 3×3 的罐子一起开（原版 `Challenge::ScaryPotterJackExplode()`）；
	## 事件是全局总线，出场时记得退订（`_exit_tree`）
	if ModLoader.events != null:
		ModLoader.events.subscribe(CoreEvents.BATTLE_JACKBOX_EXPLODED, _on_jackbox_exploded)
	return true


func _exit_tree() -> void:
	if ModLoader.events != null:
		ModLoader.events.unsubscribe(CoreEvents.BATTLE_JACKBOX_EXPLODED, _on_jackbox_exploded)
	if _manager != null and is_instance_valid(_manager) and _manager.zombie_died.is_connected(_on_zombie_gone):
		_manager.zombie_died.disconnect(_on_zombie_gone)


## 换一份罐子配置（无尽关每轮按 `BattleLevel.get_pot_stage()` 重设）
func set_batches(batches: Array) -> void:
	_batches = batches.duplicate(true)


#region 摆罐
## 摆第 [param index] 批罐子：挑空格 → 抽内容 → 建罐子（原版 `ScaryPotterPopulate()`）
##
## 同一格不会叠两只；已经有植物的格子跳过（上一批留下的植物在清场后才会消失）。
## 返回真实摆出来的数量。
func spawn_batch(index: int) -> int:
	if _manager == null or index < 0 or index >= _batches.size():
		Log.warn("砸罐子：批次 %d 不存在，摆罐被跳过" % index)
		return 0
	var config: Dictionary = _batches[index]
	var columns: Array = config.get("columns", [])
	if columns.is_empty():
		Log.warn("砸罐子：批次 %d 没写 columns，摆罐被跳过" % index)
		return 0
	## 可摆的格子：列 × 全部行，跳过已有植物 / 已有罐子的格
	var cells: Array[Vector2i] = []
	for column: Variant in columns:
		var col := int(column)
		for lane in _manager.get_row_count():
			if not _is_cell_free(lane, col):
				continue
			cells.append(Vector2i(col, lane))
	## 内容池：植物 + 僵尸，按数量展开
	var contents: Array[Dictionary] = []
	var plants: Dictionary = config.get("plants", {})
	for plant_id: Variant in plants:
		for _i in int(plants[plant_id]):
			contents.append({"kind": &"plant", "id": StringName(plant_id)})
	var zombies: Dictionary = config.get("zombies", {})
	for zombie_id: Variant in zombies:
		for _i in int(zombies[zombie_id]):
			contents.append({"kind": &"zombie", "id": StringName(zombie_id)})
	var sun_pots := int(config.get("sun_pots", 0))
	for _i in sun_pots:
		contents.append({"kind": &"sun"})
	if contents.is_empty():
		Log.warn("砸罐子：批次 %d 没写内容，摆罐被跳过" % index)
		return 0
	if contents.size() > cells.size():
		Log.warn("砸罐子：批次 %d 内容 %d 个 > 空格 %d 个，多余的罐子没地方摆"
			% [index, contents.size(), cells.size()])
	cells.shuffle()
	contents.shuffle()
	var count := mini(cells.size(), contents.size())
	var created := 0
	for i in count:
		var cell := cells[i]
		var content := contents[i]
		if _create_pot(content, cell.y, cell.x):
			created += 1
	_apply_hint_look(created, int(config.get("hint_pots", 0)))
	_apply_zombie_hint(int(config.get("zombie_hint_pots", 0)))
	_active = true
	_cleared = false
	_hammer_busy = false
	Log.info("砸罐子：第 %d 批摆出 %d 只罐子（列 %s / 提示罐 %d / 僵尸脸 %d / 阳光罐 %d）"
		% [index + 1, created, str(columns), int(config.get("hint_pots", 0)),
			int(config.get("zombie_hint_pots", 0)), sun_pots])
	return created


## 把其中 [param hint_count] 只**植物罐**刷成绿叶（原版只对 `SCARYPOT_SEED` 换 `POT_LEAF`）
func _apply_hint_look(_total: int, hint_count: int) -> void:
	if hint_count <= 0:
		return
	var candidates: Array[ScaryPot] = []
	for pot: ScaryPot in _pots:
		if pot.kind == &"plant" and pot.look == ScaryPot.LOOK_BROWN:
			candidates.append(pot)
	candidates.shuffle()
	var hinted := mini(hint_count, candidates.size())
	for i in hinted:
		candidates[i].set_look(ScaryPot.LOOK_LEAF)
	if hinted < hint_count:
		Log.warn("砸罐子：提示罐要 %d 只，植物罐只够 %d 只" % [hint_count, hinted])


## 把其中 [param hint_count] 只**巨人罐**刷成僵尸脸（原版 `ScaryPotterChangePotType(POT_ZOMBIE)`）
##
## 只有无尽关第 3 轮起刷；原版也是只挑 `ZOMBIE_GARGANTUAR` 的罐子换外观。
func _apply_zombie_hint(hint_count: int) -> void:
	if hint_count <= 0:
		return
	var candidates: Array[ScaryPot] = []
	for pot: ScaryPot in _pots:
		if pot.kind == &"zombie" and pot.zombie_id == &"pvz:gargantuar" \
				and pot.look == ScaryPot.LOOK_BROWN:
			candidates.append(pot)
	candidates.shuffle()
	var hinted := mini(hint_count, candidates.size())
	for i in hinted:
		candidates[i].set_look(ScaryPot.LOOK_ZOMBIE)
	if hinted < hint_count:
		Log.warn("砸罐子：僵尸脸罐要 %d 只，巨人罐只够 %d 只" % [hint_count, hinted])


func _is_cell_free(lane: int, col: int) -> bool:
	if _manager.get_plant_at(lane, col) != null:
		return false
	return pot_at_cell(lane, col) == null


func _create_pot(content: Dictionary, lane: int, col: int) -> bool:
	var kind := StringName(content.get("kind", &"plant"))
	var pot := ScaryPot.new()
	pot.setup(kind,
		StringName(content.get("id", &"")) if kind == &"plant" else &"",
		StringName(content.get("id", &"")) if kind == &"zombie" else &"",
		ScaryPot.LOOK_BROWN, lane, col)
	if kind == &"sun":
		## 原版 `ScaryPotterPlacePot()`：`mSunCount = Rand(3) + 1`
		pot.sun_count = randi_range(1, 3)
	var map := _manager.get_map()
	if map == null:
		pot.free()
		return false
	## 罐子底边中点 = 格子底边中点（原版 `PlantCell` 里 `(size.x/2, size.y)`）
	pot.position = map.get_plant_anchor(col, lane) \
		+ Vector2(map.cell_width * 0.5, map.cell_height)
	_manager.get_battlefield().add_child(pot)
	pot.opened.connect(_on_pot_opened)
	_pots.append(pot)
	return true
#endregion


#region 砸罐
## 棋盘坐标上一只没开的罐子（没有返回 null）
func pot_at(board_position: Vector2) -> ScaryPot:
	for index in range(_pots.size() - 1, -1, -1):
		var pot := _pots[index]
		if pot == null or not is_instance_valid(pot) or pot.is_open:
			continue
		if pot.get_board_rect().has_point(board_position):
			return pot
	return null


## 某一格上的罐子（铲子 / 提示框用）
func pot_at_cell(lane: int, col: int) -> ScaryPot:
	for pot: ScaryPot in _pots:
		if pot == null or not is_instance_valid(pot):
			continue
		if pot.lane == lane and pot.col == col:
			return pot
	return null


## 点一下棋盘：点到罐子就抡锤（返回 true 表示这一下被罐子吃掉）
func try_break_at(board_position: Vector2) -> bool:
	if not _active:
		return false
	var pot := pot_at(board_position)
	if pot == null:
		return false
	return break_pot(pot)


## 砸某一格上的罐子（铲子走这条）
func break_at_cell(lane: int, col: int) -> bool:
	if not _active:
		return false
	var pot := pot_at_cell(lane, col)
	if pot == null:
		return false
	return break_pot(pot)


## 抡锤砸一只罐子（同一时刻只允许一把锤子）
##
## 不 await：罐子自己用 Tween 排开罐时序，砸开后 `_on_pot_opened()` 里复位锤子状态。
func break_pot(pot: ScaryPot) -> bool:
	if pot == null or not is_instance_valid(pot) or pot.is_open:
		return false
	if _hammer_busy:
		return true
	_hammer_busy = true
	pot.open()
	return true


func _on_pot_opened(pot: ScaryPot) -> void:
	_hammer_busy = false
	_pots.erase(pot)
	if not _active:
		return
	match pot.kind:
		&"plant":
			seed_packet_dropped.emit(pot.plant_id, pot.position)
		&"zombie":
			_spawn_pot_zombie(pot)
		&"sun":
			_spawn_pot_suns(pot)
		_:
			Log.warn("砸罐子：罐子内容是 %s，既不是植物也不是僵尸" % String(pot.kind))
	_check_cleared()


## 阳光罐：冒出 1~3 颗阳光（原版 `ScaryPotterOpenPot()` 的 `SCARYPOT_SUN` 分支）
##
## 原版落点是格子左上角，第 i 颗往右偏 15；宿主给太阳根节点（60x60 的中心）再补偏移。
func _spawn_pot_suns(pot: ScaryPot) -> void:
	var map := _manager.get_map()
	var at := pot.position
	if map != null:
		at = pot.position + Vector2(-map.cell_width * 0.5, -map.cell_height)
	sun_pot_dropped.emit(at, maxi(pot.sun_count, 1))


## 罐子里开出僵尸：放在罐子那一格（原版 `ScaryPotterOpenZombiePot()` 用格子左边当 x）
func _spawn_pot_zombie(pot: ScaryPot) -> void:
	if _manager == null:
		return
	var map := _manager.get_map()
	var at := pot.position
	if map != null:
		at = Vector2(pot.position.x - map.cell_width * 0.5, pot.position.y)
	var zombie := _manager.spawn_summoned_zombie(pot.zombie_id, pot.lane, at)
	if zombie == null:
		Log.warn("砸罐子：僵尸 %s 放不出来" % String(pot.zombie_id))
#endregion


#region 清场 / 批次
## 本批是否已清（罐子空 + 无活僵尸）
func is_batch_cleared() -> bool:
	if not _cleared:
		_check_cleared()
	return _cleared


## 清场（原版 `Challenge::PuzzleNextStageClear()`）：罐子、植物、残余僵尸一起收掉
##
## 下一批的戴夫台词排在清场之后、摆新罐之前（原版也是先清再让戴夫开口）。
func clear_field() -> void:
	_active = false
	_cleared = false
	_hammer_busy = false
	for pot: ScaryPot in _pots.duplicate():
		if pot != null and is_instance_valid(pot):
			pot.queue_free()
	_pots.clear()
	if _manager != null:
		_manager.clear_pot_field()


## 场上还立着几只罐子（HUD / 探针用）
func get_pot_count() -> int:
	var count := 0
	for pot: ScaryPot in _pots:
		if pot != null and is_instance_valid(pot) and not pot.is_open:
			count += 1
	return count


func _on_zombie_gone(_zombie: Zombie = null) -> void:
	_check_cleared()


## 小丑僵尸炸开：炸点 3×3 内的罐子一起砸开（原版 `Challenge::ScaryPotterJackExplode()`）
##
## 连锁也走这一条：炸开的罐子里再冒出小丑 → 再炸 → 再把周围的罐子掀开。
## 这里不走锤子（`break_pot()` 有「同一时刻只允许一把锤子」），直接 `open()`。
func _on_jackbox_exploded(payload: Dictionary) -> void:
	if not _active or _manager == null:
		return
	var map := _manager.get_map()
	if map == null:
		return
	var cell := map.get_cell_at(payload.get("position", Vector2.ZERO))
	if cell.x < 0:
		return
	for pot: ScaryPot in _pots.duplicate():
		if pot == null or not is_instance_valid(pot) or pot.is_open:
			continue
		if absi(pot.col - cell.x) <= 1 and absi(pot.lane - cell.y) <= 1:
			pot.open()
	Log.info("砸罐子：小丑炸开 (%d,%d) 周围的罐子" % [cell.y, cell.x])


func _check_cleared() -> void:
	if _cleared or not _active or _manager == null:
		return
	if get_pot_count() > 0:
		return
	if _manager.get_living_zombie_count() > 0:
		return
	_cleared = true
	_active = false
	batch_cleared.emit()
#endregion
