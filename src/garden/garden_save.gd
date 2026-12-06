class_name GardenSave
extends RefCounted
## 禅境花园的详细存档：`user://users/<id>/garden.json`。
##
## 与个人档的分工同 `AdventureSave`：金币 / 解锁进度在 `PlayerProfile`，
## 花园里的盆栽、工具库存、背景页、智慧树、蜗牛位置在本文件。
##
## 存档结构（键一律字符串，JSON 只能这么存）：
##   `plants`        `{"花园类型": {"格子下标": <一株植物的数据>}}`
##   `owned_areas`   `[1, 2, 3]`（阳光房恒有，不记）
##   `bought_tools`  `[工具枚举 int]`
##   `tool_nums`     `{"工具枚举": 数量}`（消耗品）
##   `tree`          `{"bought": bool, "height": int}`
##   `marigold_dates` `{"盆槽位": "YYYY-MM-DD"}`（每个槽位每天限买一次）
##   `wheelbarrow`   一株植物的数据（空字典 = 空车）
##   `stinky_pos`    `[x, y]`
##   `first_visit`   bool（戴夫送的两盆金盏花只送一次）
##   `tutorial_done` bool

const FILE_NAME := "garden.json"
const VERSION := 1

## `plants["area"]["cell"]` 的植物数据
var plants: Dictionary = {}
## 已购买的背景（1 蘑菇园 / 2 水族馆 / 3 智慧树页；0 阳光房默认有）
var owned_areas: Array[int] = []
## 买断型工具
var bought_tools: Array[int] = []
## 消耗型工具库存
var tool_nums: Dictionary = {}
var tree_bought := false
var tree_height := 0
## 每个金盏花盆槽位最近一次购买的日期
var marigold_dates: Dictionary = {}
var wheelbarrow: Dictionary = {}
var stinky_pos := Vector2(400.0, 500.0)
var first_visit := false
var tutorial_done := false

var _dir := ""
var _path := ""
var _read_only := false


static func file_path(dir: String) -> String:
	return dir.path_join(FILE_NAME) if not dir.is_empty() else ""


static func load_from_dir(dir: String) -> GardenSave:
	var save := GardenSave.new()
	save._dir = dir
	save._path = file_path(dir)
	if save._path.is_empty() or not FileAccess.file_exists(save._path):
		return save
	var file := FileAccess.open(save._path, FileAccess.READ)
	if file == null:
		Log.error("花园存档：读不到 %s（错误码 %d），按空档处理"
			% [save._path, FileAccess.get_open_error()])
		return save
	var text := file.get_as_text()
	file.close()
	var json := JSON.new()
	if json.parse(text) != OK:
		Log.error("花园存档：%s 解析失败（第 %d 行：%s），按空档处理"
			% [save._path, json.get_error_line(), json.get_error_message()])
		return save
	if not (json.data is Dictionary):
		Log.error("花园存档：%s 根节点不是对象，按空档处理" % save._path)
		return save
	save._apply(json.data as Dictionary)
	return save


func save() -> void:
	if _read_only:
		Log.error("花园存档：版本高于本程序，只读，跳过写入 %s" % _path)
		return
	if _path.is_empty():
		Log.warn("花园存档：没有当前用户目录，本次不落盘")
		return
	var file := FileAccess.open(_path, FileAccess.WRITE)
	if file == null:
		Log.error("花园存档：写不了 %s（错误码 %d）" % [_path, FileAccess.get_open_error()])
		return
	file.store_string(JSON.stringify(_to_dict(), "\t"))
	file.close()


#region 盆栽
func get_plant(area: int, cell: int) -> Dictionary:
	var area_data: Variant = plants.get(str(area), {})
	if not (area_data is Dictionary):
		return {}
	var data: Variant = (area_data as Dictionary).get(str(cell), {})
	return (data as Dictionary).duplicate() if data is Dictionary else {}


func has_plant(area: int, cell: int) -> bool:
	return not get_plant(area, cell).is_empty()


func set_plant(area: int, cell: int, data: Dictionary) -> void:
	var area_data: Dictionary = plants.get(str(area), {})
	area_data[str(cell)] = data.duplicate(true)
	plants[str(area)] = area_data


func erase_plant(area: int, cell: int) -> void:
	var area_data: Dictionary = plants.get(str(area), {})
	area_data.erase(str(cell))
	plants[str(area)] = area_data


## 某背景第一个空格；没有空位返回 -1
func find_empty_cell(area: int) -> int:
	for i in GardenDefs.get_cell_count(area):
		if not has_plant(area, i):
			return i
	return -1


## 往某背景塞一株新幼苗，返回格子下标（没有空位 / 背景未拥有返回 -1）
func add_plant(area: int, species: StringName) -> int:
	if not GardenDefs.area_is_owned(self, area):
		return -1
	var cell := find_empty_cell(area)
	if cell < 0:
		return -1
	set_plant(area, cell, make_new_plant(species))
	return cell


## 新建一株植物的初始数据（原版 `InitializePottedPlant`：3~5 次浇水长一阶）
static func make_new_plant(species: StringName) -> Dictionary:
	var aquatic := GardenDefs.is_aquatic(species)
	return {
		"species": String(species),
		"stage": GardenDefs.Stage.SPROUT,
		"times_fed": 0,
		"feedings_per_grow": randi_range(3, 5),
		"daily_need": GardenDefs.Need.NONE,
		"last_watered": 0,
		"last_fulfilled": 0,
		"last_fertilized": 0,
		"last_chocolate": 0,
		"launch_counter": randf_range(5.0, 20.0),
		"condition": 0 if aquatic else 2,
		"direction": [-1, 1].pick_random(),
	}


func has_empty_greenhouse() -> bool:
	return find_empty_cell(GardenDefs.Area.GREENHOUSE) >= 0


func get_wheelbarrow() -> Dictionary:
	return wheelbarrow.duplicate()


func set_wheelbarrow(data: Dictionary) -> void:
	wheelbarrow = data.duplicate(true)


## 今天该盆槽位是否已买过金盏花幼苗
func marigold_bought_today(slot: int) -> bool:
	return str(marigold_dates.get(str(slot), "")) == _today()


func mark_marigold_bought(slot: int) -> void:
	marigold_dates[str(slot)] = _today()
#endregion


#region 工具
func is_tool_bought(tool: int) -> bool:
	return bought_tools.has(tool)


func buy_tool(tool: int) -> bool:
	if is_tool_bought(tool):
		return false
	bought_tools.append(tool)
	return true


func get_tool_num(tool: int) -> int:
	return int(tool_nums.get(str(tool), 0))


func add_tool_num(tool: int, amount: int) -> bool:
	var current := get_tool_num(tool)
	var limit := GardenDefs.TREE_FOOD_MAX_OWN if tool == GardenDefs.Tool.TREE_FOOD else GardenDefs.TOOL_MAX_OWN
	if current >= limit:
		return false
	tool_nums[str(tool)] = mini(current + amount, limit)
	return true


func use_tool_num(tool: int) -> bool:
	var current := get_tool_num(tool)
	if current <= 0:
		return false
	tool_nums[str(tool)] = current - 1
	return true


func has_tool_ever(tool: int) -> bool:
	return get_tool_num(tool) > 0 or is_tool_bought(tool)
#endregion


#region 时间
## 本地日期（跨自然日判定 / 金盏花每日限购）
static func today_key() -> String:
	return Time.get_date_string_from_system()


## 现在（unix 秒）
static func now() -> int:
	return int(Time.get_unix_time_from_system())


func _today() -> String:
	return today_key()
#endregion


#region 序列化
func _to_dict() -> Dictionary:
	return {
		"version": VERSION,
		"plants": plants.duplicate(true),
		"owned_areas": owned_areas.duplicate(),
		"bought_tools": bought_tools.duplicate(),
		"tool_nums": tool_nums.duplicate(),
		"tree": {"bought": tree_bought, "height": tree_height},
		"marigold_dates": marigold_dates.duplicate(),
		"wheelbarrow": wheelbarrow.duplicate(true),
		"stinky_pos": [stinky_pos.x, stinky_pos.y],
		"first_visit": first_visit,
		"tutorial_done": tutorial_done,
	}


func _apply(data: Dictionary) -> void:
	var version := int(data.get("version", 0))
	if version > VERSION:
		_read_only = true
		Log.error("花园存档：版本 %d 高于本程序支持的 %d，进入只读" % [version, VERSION])
		return
	plants = _read_plants(data.get("plants", {}))
	owned_areas = _read_int_array(data.get("owned_areas", []))
	bought_tools = _read_int_array(data.get("bought_tools", []))
	tool_nums = _read_tool_nums(data.get("tool_nums", {}))
	var tree: Variant = data.get("tree", {})
	if tree is Dictionary:
		tree_bought = bool((tree as Dictionary).get("bought", false))
		tree_height = maxi(int((tree as Dictionary).get("height", 0)), 0)
	marigold_dates = _read_string_dict(data.get("marigold_dates", {}))
	var wheel: Variant = data.get("wheelbarrow", {})
	wheelbarrow = (wheel as Dictionary).duplicate(true) if wheel is Dictionary else {}
	var pos: Variant = data.get("stinky_pos", [])
	if pos is Array and (pos as Array).size() >= 2:
		stinky_pos = Vector2(float(pos[0]), float(pos[1]))
	first_visit = bool(data.get("first_visit", false))
	tutorial_done = bool(data.get("tutorial_done", false))
	_normalize_plants()


## 读档后把 JSON 的 float / 旧字段归一化；坏数据直接丢，不让它把界面搞崩
func _normalize_plants() -> void:
	var clean: Dictionary = {}
	for area_key: Variant in plants.keys():
		var area := int(str(area_key))
		if area < 0 or area >= GardenDefs.AREA_CELL_COUNTS.size():
			continue
		var area_data: Variant = plants[area_key]
		if not (area_data is Dictionary):
			continue
		var clean_area: Dictionary = {}
		for cell_key: Variant in (area_data as Dictionary).keys():
			var cell := int(str(cell_key))
			if cell < 0 or cell >= GardenDefs.get_cell_count(area):
				continue
			var raw: Variant = (area_data as Dictionary)[cell_key]
			if not (raw is Dictionary):
				continue
			var entry := _normalize_one(raw as Dictionary)
			if not entry.is_empty():
				clean_area[str(cell)] = entry
		clean[str(area)] = clean_area
	plants = clean


func _normalize_one(raw: Dictionary) -> Dictionary:
	var species := StringName(str(raw.get("species", raw.get("curr_plant_species", ""))))
	if species == &"":
		return {}
	var data := {
		"species": String(species),
		"stage": clampi(int(raw.get("stage", raw.get("curr_growth_stage", 0))), 0, GardenDefs.Stage.FULL),
		"times_fed": maxi(int(raw.get("times_fed", raw.get("curr_water_time", 0))), 0),
		"feedings_per_grow": clampi(int(raw.get("feedings_per_grow", 5)), 3, 5),
		"daily_need": clampi(int(raw.get("daily_need", 0)), 0, GardenDefs.Need.PHONOGRAPH),
		"last_watered": maxi(int(raw.get("last_watered", 0)), 0),
		"last_fulfilled": maxi(int(raw.get("last_fulfilled", 0)), 0),
		"last_fertilized": maxi(int(raw.get("last_fertilized", 0)), 0),
		"last_chocolate": maxi(int(raw.get("last_chocolate", 0)), 0),
		"launch_counter": maxf(float(raw.get("launch_counter", 0.0)), 0.0),
		"condition": 0 if GardenDefs.is_aquatic(species) else 2,
		"direction": -1 if int(raw.get("direction", 1)) < 0 else 1,
	}
	return data


static func _read_plants(raw: Variant) -> Dictionary:
	return (raw as Dictionary).duplicate(true) if raw is Dictionary else {}


static func _read_int_array(raw: Variant) -> Array[int]:
	var out: Array[int] = []
	if not (raw is Array):
		return out
	for item: Variant in (raw as Array):
		var value := int(item)
		if not out.has(value):
			out.append(value)
	return out


static func _read_tool_nums(raw: Variant) -> Dictionary:
	var out: Dictionary = {}
	if not (raw is Dictionary):
		return out
	for key: Variant in (raw as Dictionary).keys():
		out[str(int(key))] = maxi(int((raw as Dictionary)[key]), 0)
	return out


static func _read_string_dict(raw: Variant) -> Dictionary:
	var out: Dictionary = {}
	if not (raw is Dictionary):
		return out
	for key: Variant in (raw as Dictionary).keys():
		out[str(key)] = str((raw as Dictionary)[key])
	return out
#endregion
