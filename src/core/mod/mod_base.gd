extends RefCounted
class_name ModBase
## 所有模组的基类：入口脚本写 `extends ModBase`，由 `ModLoader` 按 `mod.json` 的 entry 实例化
##
## 生命周期（都由 `ModLoader` 调用，模组不要自己调）：
##   setup()          → 填 id / 名称 / 版本 / 目录 / 事件总线
##   on_load()        → 加载条推进到本模组那一步时（装在这里：注册监听、注册资源）
##   on_all_loaded()  → 本次待装模组全部装完（依赖别的模组时用这里，别用 on_load 互相等）
##   on_unload()      → `ModLoader.unload_all()`；随后总线会自动退掉 `listen()` 注册的监听
##
## 取资源仍走 `AssetRegistry`，日志仍走 `Log.*`（项目红线），不要写裸 `load()`。

## 模组 id（取自 `mod.json`，缺省用目录名）
var id: String = ""
## 显示名（缺省同 id）
var display_name: String = ""
## 版本号（字符串，不做语义化比较）
var version: String = ""
## 模组目录（`res://mods/<目录>`，拼自己的素材路径用）
var mod_dir: String = ""
## 事件总线（= `ModLoader.events`，模组之间共用同一条）
var events: ModEventBus = null
## 模组私有数据区：同模组内跨回调共享状态，别的模组不应读写
var data: Dictionary = {}

## 本模组通过 `listen()` 注册的监听（卸载时按这张表退订）
var _subscriptions: Array[Dictionary] = []


## 由 `ModLoader` 在实例化后立即调用
func setup(manifest: Dictionary, dir: String, bus: ModEventBus) -> void:
	id = String(manifest.get("id", dir.get_file()))
	display_name = String(manifest.get("name", id))
	version = String(manifest.get("version", "0.0.0"))
	mod_dir = dir
	events = bus


## 安装：总线已就绪，可订阅事件 / 向 AssetRegistry 注册资源
func on_load() -> void:
	pass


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
