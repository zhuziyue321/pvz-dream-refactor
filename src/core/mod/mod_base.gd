extends RefCounted
class_name ModBase
## 所有模组的基类：入口脚本写 `extends ModBase`，由 `ModLoader` 按 `mod.json` 的 entry 实例化
##
## 生命周期（都由 `ModLoader` 调用，模组不要自己调）：
##   setup()          → 填 id / 名称 / 版本 / 目录 / 事件总线 / 注册表 / 依赖清单
##   on_load()        → 加载条推进到本模组那一步时（装在这里：注册监听、注册资源、登记内容）
##   on_all_loaded()  → 本次待装模组全部装完（可选依赖要观望时用这里，必需依赖用 on_load 就够）
##   on_unload()      → `ModLoader.unload_all()`；随后总线会自动退掉 `listen()` 注册的监听
##
## 依赖写在 `mod.json` 的 `dependencies`（写法见 `ModDependency`）：必需依赖由 `ModLoader`
## 保证**在本模组之前装好**，所以 `on_load()` 里就能 `ModLoader.get_mod()` 取到；
## 可选依赖只保证「在就排前面」，缺席别当错误。
##
## 取资源仍走 `AssetRegistry`，日志仍走 `Log.*`（项目红线），不要写裸 `load()`。
##
## 内容一律进注册表，标识符带命名空间（见 `ModId`）。模组里用 `register()`：
##   register(&"card", "demo_pea", {...})   ## → example_mod:demo_pea
## 命名空间自动取 `namespace_name`（= 模组 id），不要手写前缀，也不要往核心命名空间里塞东西。

## 模组 id（取自 `mod.json`，缺省用目录名）
var id: String = ""
## 显示名（缺省同 id）
var display_name: String = ""
## 版本号（字符串，不做语义化比较）
var version: String = ""
## 模组目录（`res://mods/<目录>`，拼自己的素材路径用）
var mod_dir: String = ""
## 注册表命名空间（由 id 派生；`register()` 用它前缀，跨模组数据互通就靠它）
##
## 字段名不叫 `namespace`：`namespace` 是 GDScript 保留字。
var namespace_name: StringName = &""
## 事件总线（= `ModLoader.events`，模组之间共用同一条）
var events: ModEventBus = null
## 注册表集合（= `ModLoader.registries`，只读核心表可以，别往别人的命名空间里登记）
var registries: ModRegistries = null
## 必需依赖 id（装载时已保证它们排在本模组之前；满足不了的话本模组根本不会被装）
var dependencies: Array[String] = []
## 可选依赖 id（有就排在前面，没有也不影响安装）
var optional_dependencies: Array[String] = []
## 模组私有数据区：同模组内跨回调共享状态，别的模组不应读写
var data: Dictionary = {}
## 设置项构建器（可空）：设置面板「模组」页选中本模组时，在右侧详情里调它拼设置项
##
## 不要自己建界面：构建器收到 `SettingsPage`，用它的 `add_toggle/add_slider/add_option/add_text`
## 拼行即可——面板负责摆位、滚动与重建，模组只负责「有哪些设置项、改了写哪」。
var settings_builder: Callable = Callable()

## 本模组通过 `listen()` 注册的监听（卸载时按这张表退订）
var _subscriptions: Array[Dictionary] = []


## 由 `ModLoader` 在实例化后立即调用
func setup(manifest: Dictionary, dir: String, bus: ModEventBus, regs: ModRegistries) -> void:
	id = String(manifest.get("id", dir.get_file()))
	display_name = String(manifest.get("name", id))
	version = String(manifest.get("version", "0.0.0"))
	mod_dir = dir
	events = bus
	registries = regs
	namespace_name = _derive_namespace(id)

	dependencies.clear()
	optional_dependencies.clear()
	for dep: ModDependency in ModDependency.parse_list(manifest):
		if dep.optional:
			optional_dependencies.append(dep.mod_id)
		else:
			dependencies.append(dep.mod_id)


## 安装：总线与注册表已就绪，可订阅事件 / 向 AssetRegistry 注册资源 / 登记内容
func on_load() -> void:
	pass


## 对外联动接口（可选）：子类覆盖它，把「别的模组要用的句柄」交出去
##
## 取用方：`ModLoader.get_mod("command").get_mod_api()`（没装 / 没启用 = null）。
## 默认不提供任何接口；返回的对象归模组自己管，卸载时由模组自行失效。
func get_mod_api() -> Variant:
	return null


## 交出设置项构建器（在 `on_load()` 里调，参数形如 `_build_settings`）；不交就是没有设置
##
## 设置项显示在设置面板「模组」页的右侧详情里（选中本模组时），不另开页签。
func set_settings_builder(builder: Callable) -> void:
	settings_builder = builder


## 有没有可展示的设置项（面板据此决定要不要画「设置」一段）
func has_settings() -> bool:
	return settings_builder.is_valid()


## 由设置面板调用：把设置项拼进给定页面
##
## 参数实际类型是 `SettingsPage`，这里故意不收窄：`core/` 不反向依赖 `ui/` 的控件类型。
func build_settings(page: Node) -> void:
	if settings_builder.is_valid():
		settings_builder.call(page)


## 往注册表登记一条内容，`path` 自动挂在本模组命名空间下（`demo_pea` → `example_mod:demo_pea`）
##
## 失败（表已冻结 / 重复登记 / 名字非法）只记日志并返回 false，调用方不必硬判。
func register(registry_name: StringName, path: String, value: Variant) -> bool:
	if registries == null:
		Log.error("ModBase.register：注册表未注入（模组 %s）" % id)
		return false
	if namespace_name == &"":
		Log.error("ModBase.register：模组「%s」没有可用命名空间，先修 mod.json 的 id" % id)
		return false
	return registries.register(registry_name, String(namespace_name) + ModId.SEPARATOR + path, value)


## 取一张注册表（只读；核心表可以直接读，别往里写别人的命名空间）
func get_registry(registry_name: StringName) -> ModRegistry:
	if registries == null:
		Log.error("ModBase.get_registry：注册表未注入（模组 %s）" % id)
		return null
	return registries.get_registry(registry_name)


## 命名空间由模组 id 派生：合法就原样，不合法净化后告警（一个模组只该有一个命名空间）
func _derive_namespace(mod_id: String) -> StringName:
	if ModId.is_valid_namespace(mod_id):
		return StringName(mod_id)
	var sanitized := ModId.sanitize_namespace(mod_id)
	if sanitized.is_empty():
		Log.error("ModBase：模组 id「%s」无法派生命名空间，注册表登记会失败" % mod_id)
		return &""
	Log.warn("ModBase：模组 id「%s」不是合法命名空间，注册表命名空间改为「%s」" % [mod_id, sanitized])
	return StringName(sanitized)


## 本次待装的模组全部装完（此时所有模组的 on_load 都已执行过）
func on_all_loaded() -> void:
	pass


## 卸载：只写业务清理；监听退订由 `_release()` 统一处理
func on_unload() -> void:
	pass


## 订阅事件并记住归属，`on_unload` 后自动退订（推荐模组用这个而不是直连总线）
func listen(event: StringName, callback: Callable, priority: int = 0) -> void:
	if events == null:
		Log.error("ModBase.listen：事件总线未注入（模组 %s）" % id)
		return
	events.subscribe(event, callback, priority)
	_subscriptions.append({"event": StringName(event), "callback": callback})


## 退订一个由 `listen()` 注册的监听
func unlisten(event: StringName, callback: Callable) -> void:
	if events == null:
		return
	events.unsubscribe(event, callback)
	for i in range(_subscriptions.size() - 1, -1, -1):
		var entry: Dictionary = _subscriptions[i]
		if entry["event"] == StringName(event) and entry["callback"] == callback:
			_subscriptions.remove_at(i)


## 由 `ModLoader` 调用：先跑模组自己的 on_unload，再统一退订
func _release() -> void:
	on_unload()
	if events != null:
		for entry: Dictionary in _subscriptions:
			events.unsubscribe(entry["event"], entry["callback"])
	_subscriptions.clear()
