extends Node
class_name ModLoaderClass
## 模组加载器（autoload: ModLoader）
##
## 类 Minecraft Forge 的模组入口，目前落地了五块：**模组发现 + 依赖解析 + 安装队列 + 事件总线 + 注册表**。
##
## 业务代码只认这里：取事件总线用 `ModLoader.events`，取内容用 `ModLoader.registries`，
## 查模组用 `get_mod()` / `is_loaded()`；**不允许**业务代码自己扫 `res://mods/` 或实例化模组脚本。
##
## 注册表时序：`prepare_install()` → 各模组 `on_load()` / `on_all_loaded()` 登记 →
## 全部装完 `registries.freeze_all()` → 发 `core.mods_loaded`（此后登记一律被拒）。
##
## 模组结构（一个目录一个模组）：
##   res://mods/<目录>/mod.json   ## id / name / version / entry / enabled / dependencies
##   res://mods/<目录>/main.gd    ## extends ModBase（文件名可用 entry 改）
##
## 依赖：`dependencies` 的写法见 `ModDependency`，解析与排序见 `ModDependencySolver`。
## 必需依赖缺席 / 版本不符 / 成环 → 该模组跳过（依赖它的连带跳过），名单原因走 `get_skipped_mods()`；
## 可选依赖只约束顺序，缺席不连坐。
##
## 安装顺序：依赖优先，同层按目录名升序（确定性优先）。
## 加载条：`prepare_install()` 扫一次并排好序，标题画面每帧 `install_step()` 装一个。

## 模组根目录
const MODS_ROOT := "res://mods"
## 模组清单文件名
const MANIFEST_FILE := "mod.json"
## 清单未写 entry 时的入口脚本
const DEFAULT_ENTRY := "main.gd"

## 已安装模组：id → bool（运行期关掉 / 清单里禁用 / 依赖不满足 / 安装失败的留 false，不能按 size 算个数）
var installed_mods: Dictionary = {}
## 事件总线（面向模组；核心事件也走这里发）
var events: ModEventBus
## 注册表集合（卡片 / 植物 / 僵尸 / 关卡等内容表；标识符带命名空间，见 `ModId`）
var registries: ModRegistries

## 待装队列：Array[Dictionary{dir: String, manifest: Dictionary}]（已按依赖排好序）
var _queue: Array[Dictionary] = []
## 已装模组实例：id → ModBase
var _mods: Dictionary = {}
## 本次解析出的安装顺序（模组 id；被跳过的不在内）
var _load_order: Array[String] = []
## 被跳过的模组：id → 原因（禁用 / 缺依赖 / 版本不符 / 循环依赖 / 安装失败）
var _skipped_mods: Dictionary = {}
## 依赖关系：被依赖者 id → 直接依赖它的模组 id（安装期级联跳过用）
var _dependents: Dictionary = {}
## 候选模组清单：id → mod.json（`get_dependencies()` 等查询用）
var _manifests: Dictionary = {}
## 本轮是否已经发过 `core.mods_loaded`（空载时也要发一次）
var _all_loaded_fired := false


func _init() -> void:
	events = ModEventBus.new()
	registries = ModRegistries.new()


## 扫描 `res://mods/`、解析依赖、排好待装队列，返回本次待装个数
##
## 每次调用都会重置队列与 `installed_mods`；当前只在启动时调一次。
## **不清注册表**：热重载请先 `unload_all()`（那里会清表），否则表还是冻结的，登记会被拒。
func prepare_install() -> int:
	_queue.clear()
	_mods.clear()
	installed_mods.clear()
	_load_order.clear()
	_skipped_mods.clear()
	_dependents.clear()
	_manifests.clear()
	_all_loaded_fired = false

	## 候选：清单里启用的模组；目录名升序进来，同层排序的确定性靠它
	var candidates: Array[Dictionary] = []
	var entries: Dictionary = {}
	for entry: Dictionary in _scan_mod_dirs():
		var manifest: Dictionary = entry["manifest"]
		var mod_id := String(manifest["id"])
		if _manifests.has(mod_id):
			Log.error("ModLoader：模组 id 重复「%s」，跳过 %s" % [mod_id, String(entry["dir"])])
			continue
		_manifests[mod_id] = manifest
		if not bool(manifest.get("enabled", true)):
			_mark_skipped(mod_id, "清单里 enabled = false", false)
			continue
		candidates.append({
			"id": mod_id,
			"dir": String(entry["dir"]),
			"version": String(manifest.get("version", "")),
			"deps": ModDependency.parse_list(manifest),
		})
		entries[mod_id] = entry

	var resolved := ModDependencySolver.resolve(candidates)
	_load_order.assign(resolved["order"])
	_dependents = resolved["dependents"]
	var skipped_table: Dictionary = resolved["skipped"]
	for mod_id: String in skipped_table:
		_mark_skipped(mod_id, String(skipped_table[mod_id]))
	for mod_id: String in _load_order:
		_queue.append(entries[mod_id])
	Log.info("ModLoader：扫描 %s，候选 %d 个，待装 %d 个，跳过 %d 个"
		% [MODS_ROOT, candidates.size(), _queue.size(), _skipped_mods.size()])
	return _queue.size()


## 装一个模组（加载条一帧调一次）；返回是否已全部装完
func install_step() -> bool:
	if not _queue.is_empty():
		_install_one(_queue.pop_front())
	if _queue.is_empty() and not _all_loaded_fired:
		_fire_all_loaded()
	return _queue.is_empty()


## 一次性装完全部（无头 / 探针跳过加载条动画时用；正常启动走 prepare_install + install_step）
func install_all() -> void:
	while not _queue.is_empty():
		_install_one(_queue.pop_front())
	if not _all_loaded_fired:
		_fire_all_loaded()


## 取已安装的模组实例（没装 / 被跳过 / 装失败返回 null）
func get_mod(mod_id: String) -> ModBase:
	return _mods.get(mod_id) as ModBase


## 是否装上了：清单启用、依赖满足、入口脚本有效、`on_load()` 已跑完
##
## 和 `get_mod() != null` 等价，语义更直白：模组互相判断「我需要的那家在不在」用这个。
func is_loaded(mod_id: String) -> bool:
	return _mods.has(mod_id)


## 本次解析出的安装顺序（模组 id；被跳过的不在内）
func get_load_order() -> Array[String]:
	var out: Array[String] = []
	out.assign(_load_order)
	return out


## 被跳过的模组：id → 原因（禁用 / 缺依赖 / 版本不符 / 循环依赖 / 安装失败）
func get_skipped_mods() -> Dictionary:
	return _skipped_mods.duplicate()


## 某个模组被跳过的原因；装上了或根本不认识这个 id 返回空串
func get_skip_reason(mod_id: String) -> String:
	return String(_skipped_mods.get(mod_id, ""))


## 清单里声明的必需依赖 id（不保证装上了，要看结果用 `is_loaded()`）
func get_dependencies(mod_id: String) -> Array[String]:
	var out: Array[String] = []
	var manifest: Dictionary = _manifests.get(mod_id, {})
	if manifest.is_empty():
		return out
	for dep: ModDependency in ModDependency.parse_list(manifest):
		if not dep.optional:
			out.append(dep.mod_id)
	return out


## 直接依赖 `mod_id` 的模组 id（含因依赖缺失被跳过的）
func get_dependents(mod_id: String) -> Array[String]:
	var out: Array[String] = []
	out.assign(_dependents.get(mod_id, []))
	return out


## 卸掉全部模组并清空事件监听（主要给「回主菜单后热重载模组」预留）
func unload_all() -> void:
	for mod: ModBase in _mods.values():
		mod._release()
	_mods.clear()
	_queue.clear()
	installed_mods.clear()
	_load_order.clear()
	_skipped_mods.clear()
	_dependents.clear()
	_manifests.clear()
	_all_loaded_fired = false
	events.clear()
	registries.clear()
	Log.info("ModLoader：已卸载全部模组，事件监听与注册表一并清空")


#region 发现
## 扫 `mods/` 子目录并读清单：有效的按目录名升序返回，没有 `mod.json` 的目录跳过
func _scan_mod_dirs() -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	var dir := DirAccess.open(MODS_ROOT)
	if dir == null:
		return found
	for sub: String in dir.get_directories():
		var mod_dir := MODS_ROOT + "/" + sub
		var manifest := _read_manifest(mod_dir)
		if manifest.is_empty():
			Log.warn("ModLoader：%s 下没有有效的 %s，跳过" % [mod_dir, MANIFEST_FILE])
			continue
		found.append({"dir": mod_dir, "manifest": manifest})
	found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return String(a["dir"]) < String(b["dir"]))
	return found


## 读一个模组目录的清单；失败返回空字典（调用方据此跳过该目录）
func _read_manifest(mod_dir: String) -> Dictionary:
	var path := mod_dir + "/" + MANIFEST_FILE
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		Log.error("ModLoader：模组清单打不开（%s，err=%d）" % [path, FileAccess.get_open_error()])
		return {}
	var text := file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		Log.error("ModLoader：模组清单不是合法 JSON 对象（%s）" % path)
		return {}
	var manifest: Dictionary = parsed
	if String(manifest.get("id", "")).is_empty():
		manifest["id"] = mod_dir.get_file()
	return manifest
#endregion


#region 安装
## 实例化并跑一个模组的 on_load；失败只记日志，不让加载条卡死
func _install_one(entry: Dictionary) -> void:
	var mod_dir: String = entry["dir"]
	var manifest: Dictionary = entry["manifest"]
	var mod_id := String(manifest["id"])
	var script_path := mod_dir + "/" + String(manifest.get("entry", DEFAULT_ENTRY))
	var script := AssetRegistry.get_resource(script_path) as Script
	if script == null:
		_fail_install(mod_id, "入口脚本取不到：%s" % script_path)
		return
	var instance := script.new() as ModBase
	if instance == null:
		_fail_install(mod_id, "入口脚本不是 ModBase 子类：%s" % script_path)
		return
	instance.setup(manifest, mod_dir, events, registries)
	_mods[mod_id] = instance
	installed_mods[mod_id] = true
	instance.on_load()
	Log.info("ModLoader：模组「%s」（%s v%s）安装完成" % [mod_id, instance.display_name, instance.version])
	events.emit(&"mod.loaded", {"id": mod_id, "name": instance.display_name, "mod": instance})


## 通知所有模组「全部装完」、冻结注册表、再广播核心事件（空载也广播一次，监听方不用判空）
##
## 冻结必须在 `on_all_loaded()` 之后、`core.mods_loaded` 之前：
## 前者是最后一个合法登记窗口，后者的监听方要能安全地只读内容表。
func _fire_all_loaded() -> void:
	_all_loaded_fired = true
	for mod: ModBase in _mods.values():
		mod.on_all_loaded()
	registries.freeze_all()
	events.emit(&"core.mods_loaded", {
		"count": _mods.size(),
		"order": get_load_order(),
		"skipped": get_skipped_mods(),
	})
	Log.info("ModLoader：全部模组加载完成（%d 个，跳过 %d 个，%d 张注册表 / %d 条内容已冻结）"
		% [_mods.size(), _skipped_mods.size(), registries.size(), registries.get_total_entries()])


## 安装期失败：留档原因，并把还在队列里的下游一起摘掉（依赖装不上，装它也没有意义）
func _fail_install(mod_id: String, reason: String) -> void:
	_mark_skipped(mod_id, reason)
	_drop_pending_dependents(mod_id)


## 记一个跳过：不装、原因留档、广播 `mod.skipped`
##
## [param severe] 硬失败（缺依赖 / 脚本坏）传 true 走 error，清单里主动禁用传 false 走 info。
func _mark_skipped(mod_id: String, reason: String, severe: bool = true) -> void:
	if _skipped_mods.has(mod_id):
		return
	_skipped_mods[mod_id] = reason
	installed_mods[mod_id] = false
	if severe:
		Log.error("ModLoader：模组「%s」被跳过：%s" % [mod_id, reason])
	else:
		Log.info("ModLoader：模组「%s」被跳过：%s" % [mod_id, reason])
	events.emit(&"mod.skipped", {"id": mod_id, "reason": reason})


## 从待装队列里摘掉「直接或间接依赖 failed_id」的模组，并记下跳过原因
func _drop_pending_dependents(failed_id: String) -> void:
	## 值 = 直接拖累它的上游 id（写进原因，方便顺链排查）
	var dead: Dictionary = {failed_id: ""}
	var changed := true
	while changed:
		changed = false
		for provider: String in dead.keys():
			var dependents: Array = _dependents.get(provider, [])
			for dependent: String in dependents:
				if dead.has(dependent):
					continue
				dead[dependent] = provider
				changed = true
	dead.erase(failed_id)
	if dead.is_empty():
		return
	for i in range(_queue.size() - 1, -1, -1):
		var pending_id := String(_queue[i]["manifest"]["id"])
		if not dead.has(pending_id):
			continue
		_queue.remove_at(i)
		_mark_skipped(pending_id, "依赖「%s」未能安装" % String(dead[pending_id]))
#endregion
