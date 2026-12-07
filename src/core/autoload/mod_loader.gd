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
##
## 启用状态：`mod.json` 的 `enabled` 是默认值；设置面板的开关写 `user://mods.cfg`，
## 重启后 `prepare_install()` 时生效（`set_enabled()` / `get_pending_changes()`）。
## 想不重启就换一套模组走 `reload_mods()`（实验性：会清注册表与事件监听）。

## 模组根目录
const MODS_ROOT := "res://mods"
## 模组清单文件名
const MANIFEST_FILE := "mod.json"
## 清单未写 entry 时的入口脚本
const DEFAULT_ENTRY := "main.gd"
## 启用状态覆盖表（设置面板写这里；与 KeyBindings 的 `user://settings.cfg` 分开存，避免互相覆盖段）
const OVERRIDE_PATH := "user://mods.cfg"
## 覆盖表的段名：一条 `id = true/false`
const OVERRIDE_SECTION := "enabled"
## 本体内容登记脚本（走 AssetRegistry 按路径取，避免与 autoload 互引成环）
const CORE_CONTENT_SCRIPT := "res://src/core/battle/core_battle_content.gd"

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
## 用户覆盖的启用状态：id → bool（`user://mods.cfg`；`prepare_install()` 时优先于清单里的 enabled）
var _overrides: Dictionary = {}
## 本次因「被禁用」而没装的模组：id → true（判断「重启后会不会有变化」用，跳过原因里区分）
var _disabled_mods: Dictionary = {}
## 本轮是否已经发过 `core.mods_loaded`（空载时也要发一次）
var _all_loaded_fired := false
## 本体内容（战斗场景 / 战斗流程 …）是否已经登记：注册表被 `unload_all()` 清空后要重新登记
var _core_content_registered := false


func _init() -> void:
	events = ModEventBus.new()
	## 总线一建好就交给 `CoreEvents`：接下来登记本体内容时就会发 `registry.registered`
	CoreEvents.bind_bus(events)
	registries = ModRegistries.new()
	_read_overrides()
	## 本体内容在 autoload 初始化时就登记：任何入口（含直接运行主菜单 / 探针）取表都拿得到；
	## `prepare_install()` 里还会再调一次（幂等），热重载 `unload_all()` 后自动重建。
	_register_core_content()


## 每帧把 `CoreEvents.emit_deferred()` / `events.emit_deferred()` 攒下的事件发出去
func _process(_delta: float) -> void:
	if events != null:
		events.flush_deferred()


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
	_disabled_mods.clear()
	_all_loaded_fired = false
	## 本体内容必须先于模组登记：模组 on_load() 里会引用 `pvz:front_day` / `pvz:adventure`
	_register_core_content()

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
		if not _effective_enabled(mod_id, manifest):
			_disabled_mods[mod_id] = true
			_mark_skipped(mod_id, "已被禁用（mod.json 的 enabled 或设置面板的开关）", false)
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


#region 启用状态（设置面板用；改动默认重启后生效）
## 全部候选模组的 id，按 id 升序（含被禁用的与装失败的；没扫到模组时为空）
func get_mod_ids() -> Array[String]:
	var out: Array[String] = []
	out.assign(_manifests.keys())
	out.sort()
	return out


## 某个模组的清单副本（没这个 id 返回空字典）；`name` / `version` / `author` / `description` 都在这
func get_manifest(mod_id: String) -> Dictionary:
	var manifest: Variant = _manifests.get(mod_id)
	if manifest is Dictionary:
		return (manifest as Dictionary).duplicate(true)
	return {}


## 下次启动会不会装这个模组：清单的 `enabled` 与用户覆盖合并后的结果，**不代表当前已装**
func is_enabled(mod_id: String) -> bool:
	var manifest: Variant = _manifests.get(mod_id)
	if not (manifest is Dictionary):
		return false
	return _effective_enabled(mod_id, manifest)


## 改启用状态：只写 `user://mods.cfg`，**重启后生效**（不碰运行中的实例）
##
## 返回是否真的改了；不认识的 id 返回 false。想立刻生效走 `reload_mods()`（实验性，会清注册表）。
func set_enabled(mod_id: String, enabled: bool) -> bool:
	var found: Variant = _manifests.get(mod_id)
	if not (found is Dictionary):
		Log.warn("ModLoader：未知模组「%s」，无法切换启用状态" % mod_id)
		return false
	var manifest := found as Dictionary
	if _effective_enabled(mod_id, manifest) == enabled:
		return false
	## 覆盖表只存「与清单不一致」的项：改回清单默认值就把覆盖删掉，免得配置越攒越脏
	if enabled == bool(manifest.get("enabled", true)):
		_overrides.erase(mod_id)
	else:
		_overrides[mod_id] = enabled
	_save_overrides()
	Log.info("ModLoader：模组「%s」将于下次启动%s" % [mod_id, "启用" if enabled else "禁用"])
	CoreEvents.emit(CoreEvents.MOD_ENABLED_CHANGED, {"id": mod_id, "enabled": enabled, "reset": false})
	return true


## 本次运行与配置不一致的模组：id → 重启后是否启用（空字典 = 开关都已生效）
func get_pending_changes() -> Dictionary:
	var out: Dictionary = {}
	for mod_id: String in _manifests:
		var want := _effective_enabled(mod_id, _manifests[mod_id])
		if want and _disabled_mods.has(mod_id):
			out[mod_id] = true
		elif not want and _mods.has(mod_id):
			out[mod_id] = false
	return out


## 清掉全部启用覆盖（恢复成各模组清单里的 enabled），同样重启后生效
func reset_enabled_overrides() -> void:
	if _overrides.is_empty():
		return
	_overrides.clear()
	_save_overrides()
	Log.info("ModLoader：启用状态覆盖已清空，恢复按各模组清单执行")
	CoreEvents.emit(CoreEvents.MOD_ENABLED_CHANGED, {"id": "", "enabled": true, "reset": true})


## 热重载（实验性）：卸全部 → 重新扫描 → 一次装完，返回本次装上的个数
##
## 走的是 `unload_all()` 的语义：**事件监听与注册表都被清空**，已经构建好的场景若抓着
## 旧内容引用（卡片 / 植物表里的数据）会失效。界面默认只做「重启后生效」，这个口子留给
## 无界面流程或以后补上「原地重建」后再接按钮。
func reload_mods() -> int:
	unload_all()
	prepare_install()
	install_all()
	var count := 0
	for mod_id: String in installed_mods:
		if bool(installed_mods[mod_id]):
			count += 1
	return count
#endregion


## 卸掉全部模组并清空事件监听（主要给「回主菜单后热重载模组」预留）
func unload_all() -> void:
	for mod: ModBase in _mods.values():
		CoreEvents.emit(CoreEvents.MOD_UNLOADING, {"id": mod.id})
		mod._release()
		CoreEvents.emit(CoreEvents.MOD_UNLOADED, {"id": mod.id})
	_mods.clear()
	_queue.clear()
	installed_mods.clear()
	_load_order.clear()
	_skipped_mods.clear()
	_dependents.clear()
	_manifests.clear()
	_disabled_mods.clear()
	_all_loaded_fired = false
	events.clear()
	registries.clear()
	## 注册表被清空，本体内容也要跟着重建（否则热重载后 `battle_scene` 等核心表是空的）
	_core_content_registered = false
	_register_core_content()
	Log.info("ModLoader：已卸载全部模组，事件监听与注册表一并清空")


#region 本体内容
## 登记本体内容（战斗场景 / 战斗流程 …）；已登记过就跳过，返回是否本次真的登记了
##
## 走 `AssetRegistry` 按路径取脚本再 `call` 静态方法，而不是 `class_name` 引用：
## 本类是 autoload，直接引用 `CoreBattleContent` 会与它的历史依赖形成脚本环。
func _register_core_content() -> bool:
	if _core_content_registered:
		return false
	var script := AssetRegistry.get_resource(CORE_CONTENT_SCRIPT) as Script
	if script == null:
		Log.error("ModLoader：本体内容脚本取不到（%s），核心内容不会出现在注册表里"
			% CORE_CONTENT_SCRIPT)
		return false
	script.call("register_all", registries)
	_core_content_registered = true
	return true
#endregion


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
	CoreEvents.emit(CoreEvents.MOD_LOADED, {"id": mod_id, "name": instance.display_name, "mod": instance})


## 通知所有模组「全部装完」、冻结注册表、再广播核心事件（空载也广播一次，监听方不用判空）
##
## 冻结必须在 `on_all_loaded()` 之后、`core.mods_loaded` 之前：
## 前者是最后一个合法登记窗口，后者的监听方要能安全地只读内容表。
func _fire_all_loaded() -> void:
	_all_loaded_fired = true
	for mod: ModBase in _mods.values():
		mod.on_all_loaded()
	registries.freeze_all()
	CoreEvents.emit(CoreEvents.CORE_MODS_LOADED, {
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
	CoreEvents.emit(CoreEvents.MOD_SKIPPED, {"id": mod_id, "reason": reason})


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


#region 启用覆盖存档
## 清单 enabled 与用户覆盖合并后的结果（覆盖优先；覆盖表只存与清单不一致的项）
func _effective_enabled(mod_id: String, manifest: Dictionary) -> bool:
	if _overrides.has(mod_id):
		return bool(_overrides[mod_id])
	return bool(manifest.get("enabled", true))


func _save_overrides() -> void:
	var cfg := ConfigFile.new()
	for mod_id: String in _overrides:
		cfg.set_value(OVERRIDE_SECTION, mod_id, bool(_overrides[mod_id]))
	var err := cfg.save(OVERRIDE_PATH)
	if err != OK:
		Log.warn("ModLoader：写入 %s 失败（err=%d）" % [OVERRIDE_PATH, err])


func _read_overrides() -> void:
	_overrides.clear()
	var cfg := ConfigFile.new()
	if cfg.load(OVERRIDE_PATH) != OK:
		return
	## 文件在但没有这一段（第一次写别的段 / 手改过）也算没配置，别让 get_section_keys 报错
	if not cfg.has_section(OVERRIDE_SECTION):
		return
	for key: String in cfg.get_section_keys(OVERRIDE_SECTION):
		_overrides[key] = bool(cfg.get_value(OVERRIDE_SECTION, key))
#endregion
