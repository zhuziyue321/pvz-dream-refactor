class_name IzombieDirector
extends Node
## 我是僵尸（I, Zombie）解谜关的场上导演：摆植物纸板盘 / 放 5 颗脑子 / 判一轮是否吃完。
##
## 只做「场上有什么」，不做流程等待与胜负切换：`battle_screen.run_izombie_battle()` 负责
## 开打、等脑吃完、普通关判胜 / 无尽关换轮。这样导演可以在无尽里反复 `start_round()`。
##
## 植物盘条目（`BattleLevel.izombie_layout` / `get_izombie_layout()`）：
##   · 定点：`{"plant": &"pvz:sunflower", "col": 3, "row": 2}`；
##   · 随机：`{"plant": &"pvz:peashooter", "count": 6, "row": 3}`（`row` 省略 = 任意行）；
##   · `"right_only": true`：坚果 / 火炬树桩之类只落最右 3 列（原版 `IZombiePlacePlants()`）。
##
## 原版每关植物总数刚好铺满 `植物列 × 5` 格；这里多退少补：少了用豌豆补，多了丢弃并告警。

const DEFAULT_FILLER := &"pvz:peashooter"
## 坚果 / 火炬树桩的活动范围（原版 `IZombiePlacePlants()` 的 `aColumns - 3` 起）
const RIGHT_ONLY_COLUMNS := 3

var _manager: BattleManager = null
var _host: Node = null
var _level: BattleLevel = null
var _rng := RandomNumberGenerator.new()


func setup(manager: BattleManager, host: Node, level: BattleLevel) -> bool:
	if manager == null or host == null or level == null:
		Log.error("我是僵尸导演：管理器 / 宿主 / 关卡为空，导演不可用")
		return false
	_manager = manager
	_host = host
	_level = level
	_rng.randomize()
	return true


## 开一轮：清场 → 摆植物盘 → 五行各放一颗脑子
func start_round(stage: int = 0) -> bool:
	if _manager == null or _level == null:
		return false
	_manager.clear_izombie_field()
	var layout := _level.get_izombie_layout(stage)
	_place_layout(layout)
	for lane in _manager.get_row_count():
		_manager.spawn_brain(lane)
	var plants := _manager.get_plants().size()
	var brains := _manager.get_brain_count()
	Log.info("我是僵尸：第 %d 轮开局（植物 %d 株 / 脑子 %d 颗）" % [stage + 1, plants, brains])
	return brains > 0


## 这一轮是否吃完（脑子全没了）
func is_round_cleared() -> bool:
	return _manager == null or _manager.get_brain_count() <= 0


#region 摆植物盘
func _place_layout(layout: Array[Dictionary]) -> void:
	var columns := _manager.get_izombie_plant_columns()
	var rows := _manager.get_row_count()
	var occupied: Dictionary = {}
	## 先落定点，保证关卡作者写死的关键格一定在
	for entry: Dictionary in layout:
		if not entry.has("col") or not entry.has("row"):
			continue
		var plant_id := StringName(entry.get("plant", &""))
		var col := int(entry.get("col", -1))
		var row := int(entry.get("row", -1))
		if not _is_valid_cell(plant_id, col, row, columns, rows):
			continue
		_manager.spawn_plant_at(plant_id, row, col)
		occupied[Vector2i(col, row)] = true
	## 再落随机条目；`count` 个空格，尽量铺满
	for entry: Dictionary in layout:
		if entry.has("col") and entry.has("row"):
			continue
		var plant_id := StringName(entry.get("plant", &""))
		var count := int(entry.get("count", 1))
		var row := int(entry.get("row", -1))
		var right_only := bool(entry.get("right_only", false))
		for index in count:
			var cell := _pick_free_cell(occupied, columns, rows, row, right_only)
			if cell.x < 0:
				Log.warn("我是僵尸：植物盘放不下 %s（第 %d 株），条目被丢弃" % [String(plant_id), index + 1])
				break
			_manager.spawn_plant_at(plant_id, cell.y, cell.x)
			occupied[cell] = true
	## 多退少补：原版每关刚好铺满植物列 × 5 格
	var total := columns * rows
	if occupied.size() < total:
		Log.warn("我是僵尸：植物盘只有 %d/%d 格，空位用 %s 补齐"
			% [occupied.size(), total, String(DEFAULT_FILLER)])
		for row in rows:
			for col in columns:
				var cell := Vector2i(col, row)
				if occupied.has(cell):
					continue
				_manager.spawn_plant_at(DEFAULT_FILLER, row, col)
				occupied[cell] = true


func _is_valid_cell(plant_id: StringName, col: int, row: int, columns: int, rows: int) -> bool:
	if plant_id == &"" or col < 0 or col >= columns or row < 0 or row >= rows:
		return false
	return _manager.get_plant_at(row, col) == null


func _pick_free_cell(occupied: Dictionary, columns: int, rows: int,
		row: int, right_only: bool) -> Vector2i:
	var candidates: Array[Vector2i] = []
	var start_col := maxi(columns - RIGHT_ONLY_COLUMNS, 0) if right_only else 0
	var row_start := row if row >= 0 else 0
	var row_end := row + 1 if row >= 0 else rows
	for lane in range(row_start, mini(row_end, rows)):
		for col in range(start_col, columns):
			var cell := Vector2i(col, lane)
			if occupied.has(cell):
				continue
			if _manager.get_plant_at(lane, col) != null:
				continue
			candidates.append(cell)
	if candidates.is_empty():
		return Vector2i(-1, -1)
	return candidates[_rng.randi_range(0, candidates.size() - 1)]
#endregion
