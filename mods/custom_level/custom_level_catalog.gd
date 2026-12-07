extends RefCounted
## 自制关卡的「目录扫描 + 关卡识别 + 通关记录」—— 只做数据，不碰界面
##
## 与 Dream `mods_builtin/custom_level/custom_choose_level.gd` 的扫描口径同构
## （本工程的关卡同样只有一种形态：`extends BattleLevel` 的 `.gd` 脚本）：
##
##   1）关卡包（推荐）：`custom_level/<关卡名>/` —— 一个子目录 = 一个关卡，目录名就是关卡 id；
##      目录里的关卡脚本当关卡，其余文件全是它的依赖（只 load 进缓存，不进选关列表）。
##   2）散装文件：`custom_level/xxx.gd` —— 文件名 basename 就是关卡 id。
##
## 扫两类目录：
##   · 玩家目录 `user://custom_level`（编辑器里跑与导出后跑同址，玩家往这里丢关卡）；
##   · **每个已装载模组**自己目录下的 `levels/`（本模组自带的示例关卡也在这里）。
## 同 id 时玩家目录优先（先扫先得），模组目录之间按 `ModLoader.get_load_order()` 的顺序。
##
## 关卡 id 会进 `level` 注册表（`custom_level:<id>`），所以必须满足 `ModId` 的路径规则
## （小写、只允许 `a-z0-9_./-`）：目录名里的中文 / 大写 / 空格统一净化成 `_`。
##
## 本文件不放 `class_name`：它由 `main.gd` / `custom_choose_level.gd` 各自 `preload()`，
## 与 Dream「模组内文件互相 preload」同款写法，避免模组内容占用全局类名。

## 玩家自制关卡目录（`user://` 下；第一次扫不到会顺手建一个）
const PLAYER_DIR := "user://custom_level"
## 模组自带关卡目录名（`<模组目录>/levels/`）
const MOD_LEVEL_DIR := "levels"
## 关卡脚本后缀（关卡只有这一种形态）
const SCRIPT_EXT := ["gd"]
## 依赖文件后缀：只加载、不进选关列表
const DEP_EXT := ["gd", "tres", "res", "scn"]
## 关卡包里的入口脚本名约定：优先取它，其次取目录里唯一的 `.gd`
const ENTRY_SCRIPT_NAMES := ["level", "main"]
## 关卡 id 允许的字符（`ModId` 的路径规则）
const ID_CHARS := "abcdefghijklmnopqrstuvwxyz0123456789_.-/"
## 通关记录（本模组私有；不进个人档，删掉即回到「全部未通关」）
const RECORD_PATH := "user://custom_level_state.json"


#region 目录
## 玩家目录的**磁盘路径**（帮助文案里给人看；扫描仍用 `user://` 路径）
static func get_player_dir_display() -> String:
	return ProjectSettings.globalize_path("user://").trim_suffix("/") + "/custom_level"


## 所有已装载模组的自带关卡目录（`<模组目录>/levels/`；目录不存在的跳过）
##
## 只扫**已装载**的模组：`main.gd` 在 `on_all_loaded()` 里调用时全部模组都装完了，
## 选关页在 `_ready()` 里调用时也一样（注册表已冻结，没装载的模组本来也进不来）。
static func get_mod_level_dirs() -> Array[String]:
	var dirs: Array[String] = []
	var seen: Dictionary = {}
	for mod_id: String in ModLoader.get_load_order():
		var mod := ModLoader.get_mod(mod_id)
		if mod == null or mod.mod_dir.is_empty():
			continue
		var dir := mod.mod_dir + "/" + MOD_LEVEL_DIR
		if seen.has(dir) or not _dir_exists(dir):
			continue
		seen[dir] = true
		dirs.append(dir)
	return dirs


static func _dir_exists(path: String) -> bool:
	return DirAccess.open(path) != null
#endregion


#region 扫描
## 扫全部关卡目录，返回 `[{id, source, name, level}]`（同 id 先出现的赢）
##
## `id` 是净化后的关卡 id（注册表里拼成 `custom_level:<id>`）；
## `source` 是关卡脚本路径；`name` 是脚本自己写的 `display_name`（空则退回 id）；
## `level` 是这个脚本 `new()` 出来的 `BattleLevel` 实例（只给列表显示用，别拿去进关）。
static func scan() -> Array[Dictionary]:
	var levels: Array[Dictionary] = []
	var seen_ids: Dictionary = {}
	for entry: Dictionary in _scan_root(PLAYER_DIR, true):
		_add_level(levels, seen_ids, entry)
	for dir: String in get_mod_level_dirs():
		for entry: Dictionary in _scan_root(dir):
			_add_level(levels, seen_ids, entry)
	return levels


## 同 id 先出现的赢（玩家目录 → 各模组目录的顺序就是优先级）
static func _add_level(levels: Array[Dictionary], seen_ids: Dictionary, entry: Dictionary) -> void:
	var level_id := String(entry.get("id", ""))
	if level_id.is_empty() or seen_ids.has(level_id):
		return
	seen_ids[level_id] = true
	levels.append(entry)


## 扫一个关卡目录：先散装文件、后关卡包（各自按名字排序，顺序确定）
##
## [param auto_create] 目录不存在时是否顺手建一个（只对玩家目录开，让玩家知道往哪放）
static func _scan_root(root: String, auto_create := false) -> Array[Dictionary]:
	var dir := DirAccess.open(root)
	if dir == null and auto_create:
		if DirAccess.make_dir_recursive_absolute(root) == OK:
			dir = DirAccess.open(root)
	if dir == null:
		return []

	var loose_files: Array[String] = []
	var package_dirs: Array[String] = []
	for entry_name: String in dir.get_directories():
		if not entry_name.begins_with("."):
			package_dirs.append(entry_name)
	for entry_name: String in dir.get_files():
		if not entry_name.begins_with("."):
			loose_files.append(entry_name)
	loose_files.sort()
	package_dirs.sort()

	var levels: Array[Dictionary] = []
	## 散装文件：是关卡就收，其余当依赖先加载
	var loose_deps: Array[String] = []
	for file_name: String in loose_files:
		var file_path := root + "/" + file_name
		if SCRIPT_EXT.has(file_name.get_extension().to_lower()):
			var one := load_level_file(file_path, file_name.get_basename())
			if not one.is_empty():
				levels.append(one)
				continue
		loose_deps.append(file_path)
	load_dependencies(loose_deps)

	## 关卡包：一个子目录 = 一个关卡
	for dir_name: String in package_dirs:
		var one := load_level_package(root + "/" + dir_name, dir_name)
		if not one.is_empty():
			levels.append(one)
	return levels


## 一个关卡包目录 = 一个关卡：目录里挑出关卡脚本，其余文件当依赖
static func load_level_package(dir_path: String, dir_name: String) -> Dictionary:
	var files := list_files(dir_path)
	var level_path := pick_level_script(files)
	if level_path.is_empty():
		return {}
	load_dependencies(files, level_path)
	return load_level_file(level_path, dir_name)


## 从一堆文件里挑出关卡脚本：先按约定名（level.gd / main.gd），再取唯一的 `.gd`
static func pick_level_script(files: Array[String]) -> String:
	var candidates: Array[String] = []
	for f: String in files:
		if not SCRIPT_EXT.has(f.get_extension().to_lower()):
			continue
		if is_level_script(f):
			candidates.append(f)
	if candidates.is_empty():
		return ""
	for f: String in candidates:
		if ENTRY_SCRIPT_NAMES.has(f.get_file().get_basename().to_lower()):
			return f
	return candidates[0]


## 加载单个关卡文件；不是关卡 / 加载失败返回空字典
static func load_level_file(full_path: String, level_id: String) -> Dictionary:
	var loaded: Variant = ResourceLoader.load(full_path)
	if loaded is GDScript:
		loaded = (loaded as GDScript).new()
	var level := loaded as BattleLevel
	if level == null:
		return {}
	var name_text := level.display_name.strip_edges()
	if name_text.is_empty():
		name_text = level_id
	return {
		"id": sanitize_id(level_id),
		"source": full_path,
		"name": name_text,
		"level": level,
	}


## 这个 `.gd` 是不是一个关卡（继承链上是 `BattleLevel`）
static func is_level_script(full_path: String) -> bool:
	var loaded: Variant = ResourceLoader.load(full_path)
	if loaded is GDScript:
		loaded = (loaded as GDScript).new()
	return loaded is BattleLevel


## 依赖文件先于关卡脚本进缓存（相对 preload 由脚本自己解析，这里只保证 .tres / .scn 已就绪）
static func load_dependencies(files: Array[String], except_path: String = "") -> void:
	for f: String in files:
		if f == except_path:
			continue
		if not DEP_EXT.has(f.get_extension().to_lower()):
			continue
		if ResourceLoader.exists(f):
			ResourceLoader.load(f)


## 目录里的直接子文件（不含子目录、不含点开头的隐藏文件）
static func list_files(dir_path: String) -> Array[String]:
	var files: Array[String] = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return files
	for entry_name: String in dir.get_files():
		if not entry_name.begins_with("."):
			files.append(dir_path + "/" + entry_name)
	files.sort()
	return files


## 目录名 / 文件名 → 合法关卡 id（小写；非法字符换 `_`；超长截断）
static func sanitize_id(raw: String) -> String:
	var out := ""
	for i in raw.length():
		var ch := raw[i].to_lower()
		out += ch if ID_CHARS.contains(ch) else "_"
	if out.is_empty():
		out = "level"
	return out.substr(0, ModId.MAX_PATH_LENGTH)
#endregion


#region 通关记录
## 全部通关次数：`{关卡 id: 次数}`（文件缺失 / 坏掉都当没有记录）
static func load_records() -> Dictionary:
	var out: Dictionary = {}
	if not FileAccess.file_exists(RECORD_PATH):
		return out
	var file := FileAccess.open(RECORD_PATH, FileAccess.READ)
	if file == null:
		return out
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not (parsed is Dictionary):
		Log.warn("[custom_level] 通关记录不是合法 JSON，按空记录处理：%s" % RECORD_PATH)
		return out
	var cleared: Variant = (parsed as Dictionary).get("cleared", {})
	if cleared is Dictionary:
		for key: Variant in cleared:
			out[String(key)] = int(cleared[key])
	return out


## 某一关通关过几次（0 = 没通关）
static func get_clears(level_id: Variant) -> int:
	return int(load_records().get(String(level_id), 0))


## 记一次通关，返回记完后的次数
static func add_clear(level_id: Variant) -> int:
	var key := String(level_id)
	if key.is_empty():
		return 0
	var records := load_records()
	var count := int(records.get(key, 0)) + 1
	records[key] = count
	var file := FileAccess.open(RECORD_PATH, FileAccess.WRITE)
	if file == null:
		Log.warn("[custom_level] 通关记录写入失败：%s" % RECORD_PATH)
		return count
	file.store_string(JSON.stringify({"cleared": records}, "\t"))
	file.close()
	return count
#endregion
