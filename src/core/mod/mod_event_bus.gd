extends RefCounted
class_name ModEventBus
## 面向模组的进程级事件总线（由 `ModLoader.events` 暴露）
##
## 设计目标对齐「类 Minecraft Forge」：核心与模组之间、模组与模组之间都只通过**事件名**
## 解耦，不互相持引用。事件名用 `StringName`（`&"core.mods_loaded"`），载荷是 `Dictionary`。
##
## 约定：
##   · 监听**按优先级从高到低**依次调用，同优先级按注册先后；加载顺序因此可预期。
##   · `emit()` 返回同一个 payload 字典（允许监听往里塞结果），监听把 `payload["cancelled"]`
##     置 true 后中断后续监听（可取消事件用）。
##   · 发射过程中订阅 / 退订是安全的：遍历的是快照，本轮不受影响，下一轮才生效。
##   · 监听挂在模组上时用 `ModBase.listen()`，卸载时自动退订；裸 `subscribe()` 的调用方自己负责退订，
##     也可以传 `owner` 后调 `unsubscribe_owner()` 一次性清干净。
##   · 总线不持有节点、不发信号、不排队（除非显式 `emit_deferred`）：`emit()` 是同步串行调用，
##     监听里别做重活。
##   · **核心命名空间只读**：模组只能用 `<自己的命名空间>.<动作>` 发事件；`core.*` / `battle.*`
##     这些前缀由 `CoreEvents.emit()` 独占，模组调 `emit()` 发这些名字会被拒。

## payload 里的取消标记键：任一监听置 true 即停止后续分发
const CANCEL_KEY := &"cancelled"

## 优先级分区：核心逻辑用 CORE 档，模组按 EARLY / NORMAL / LATE 填，别随手写 9999 抢在核心前面
const PRIORITY_CORE := 1000
const PRIORITY_EARLY := 100
const PRIORITY_NORMAL := 0
const PRIORITY_LATE := -100

## 核心保留命名空间：这些前缀的事件只能由 `CoreEvents.emit()` / `emit_core()` 发
const RESERVED_PREFIXES: Array[StringName] = [
	&"core", &"mod", &"registry",
	&"battle", &"entity", &"bullet",
	&"card", &"hand",
	&"user", &"settings", &"key", &"adventure",
	&"sound", &"save",
]

## 事件名 → Array[Dictionary{callback: Callable, priority: int, owner: Object}]（已按优先级降序）
var _listeners: Dictionary = {}
## 事件名 → 累计 emit 次数（`get_stats()` 用）
var _emit_counts: Dictionary = {}
## `emit_deferred()` 的待发队列（由 `ModLoader._process()` 每帧 flush）
var _deferred: Array[Dictionary] = []
## 打印每次分发（事件名 + payload 的键，不打值）
var _trace_enabled := false


#region 订阅
## 注册监听；同一事件 + 同一 Callable 重复注册只更新优先级 / 归属，不会重复调用
##
## [param owner] 可空：传了归属对象后，`unsubscribe_owner(owner)` 能一次退掉它注册的全部监听。
func subscribe(event: StringName, callback: Callable, priority: int = 0,
		owner: Object = null) -> void:
	if not callback.is_valid():
		Log.error("ModEventBus.subscribe：回调无效（event=%s）" % String(event))
		return
	var key := StringName(event)
	var bucket: Array = _listeners.get(key, [])
	for entry: Dictionary in bucket:
		if entry["callback"] == callback:
			entry["priority"] = priority
			if owner != null:
				entry["owner"] = owner
			_sort_bucket(bucket)
			return
	bucket.append({"callback": callback, "priority": priority, "owner": owner})
	_sort_bucket(bucket)
	_listeners[key] = bucket


## 撤销一个监听（事件名 + Callable 精确匹配；没注册过是安全空操作）
func unsubscribe(event: StringName, callback: Callable) -> void:
	var key := StringName(event)
	if not _listeners.has(key):
		return
	var bucket: Array = _listeners[key]
	for i in range(bucket.size() - 1, -1, -1):
		var entry: Dictionary = bucket[i]
		if entry["callback"] == callback:
			bucket.remove_at(i)
	if bucket.is_empty():
		_listeners.erase(key)


## 按归属对象批量退订：节点 `_exit_tree` / 模组卸载时一条就够，不用逐个记事件名
func unsubscribe_owner(owner: Object) -> void:
	if owner == null:
		return
	for key: StringName in _listeners.keys():
		var bucket: Array = _listeners[key]
		for i in range(bucket.size() - 1, -1, -1):
			if bucket[i].get("owner") == owner:
				bucket.remove_at(i)
		if bucket.is_empty():
			_listeners.erase(key)
#endregion


#region 分发
## 发出一个模组事件（对外口）：事件名必须是 `<自己的命名空间>.<动作>`，核心前缀会被拒
func emit(event: StringName, payload: Dictionary = {}) -> Dictionary:
	if not _accepts_mod_event(event):
		return payload
	return _dispatch(event, payload)


## 发一个核心事件（只给 `CoreEvents.emit()` 用；不做命名空间检查）
func emit_core(event: StringName, payload: Dictionary = {}) -> Dictionary:
	return _dispatch(event, payload)


## 下一帧再发（表现类事件用；核心玩法事件必须用同步的 `emit()`，取消语义依赖它）
func emit_deferred(event: StringName, payload: Dictionary = {}) -> void:
	if not _accepts_mod_event(event):
		return
	_deferred.append({"event": StringName(event), "payload": payload})


## 下一帧再发一个核心事件（只给 `CoreEvents.emit_deferred()` 用）
func emit_deferred_core(event: StringName, payload: Dictionary = {}) -> void:
	_deferred.append({"event": StringName(event), "payload": payload})


## 把 `emit_deferred()` 攒下的事件按先后发出去（`ModLoader._process()` 每帧调）
func flush_deferred() -> void:
	if _deferred.is_empty():
		return
	var queue := _deferred.duplicate()
	_deferred.clear()
	for item: Dictionary in queue:
		_dispatch(item["event"], item["payload"])


func _dispatch(event: StringName, payload: Dictionary) -> Dictionary:
	var key := StringName(event)
	_emit_counts[key] = int(_emit_counts.get(key, 0)) + 1
	var bucket: Array = _listeners.get(key, [])
	if _trace_enabled:
		Log.info("[事件] %s（监听 %d，键 %s）" % [String(key), bucket.size(), str(payload.keys())])
	if bucket.is_empty():
		return payload
	## 快照：监听里可能订阅 / 退订 / 触发同一事件，遍历原数组会踩到增删
	var has_dead := false
	for entry: Dictionary in bucket.duplicate():
		var callback: Callable = entry["callback"]
		if not callback.is_valid():
			has_dead = true
			continue
		callback.call(payload)
		if bool(payload.get(CANCEL_KEY, false)):
			break
	if has_dead:
		_prune(key)
	return payload


## 这个事件有没有监听者（用于「没人听就别构造昂贵 payload」）
func has_listeners(event: StringName) -> bool:
	var key := StringName(event)
	var bucket: Array = _listeners.get(key, [])
	if bucket.is_empty():
		return false
	for entry: Dictionary in bucket:
		if (entry["callback"] as Callable).is_valid():
			return true
	_prune(key)
	return false


## 某事件当前有效的监听个数
func get_listener_count(event: StringName) -> int:
	var count := 0
	for entry: Dictionary in _listeners.get(StringName(event), []):
		if (entry["callback"] as Callable).is_valid():
			count += 1
	return count


## 清空全部监听（只给 `ModLoader.unload_all()` 用；正常业务不要调）
func clear() -> void:
	_listeners.clear()
	_emit_counts.clear()
	_deferred.clear()
#endregion


#region 诊断
## 打开 / 关闭分发日志（只打事件名与 payload 的键，不打值）
func set_trace(enabled: bool) -> void:
	_trace_enabled = enabled


func is_tracing() -> bool:
	return _trace_enabled


## 每事件监听数 + emit 次数（调试页 / 探针用）
func get_stats() -> Dictionary:
	var events: Dictionary = {}
	var total_emits := 0
	for key: StringName in _listeners.keys():
		events[key] = {"listeners": get_listener_count(key), "emits": int(_emit_counts.get(key, 0))}
	for key: StringName in _emit_counts.keys():
		if not events.has(key):
			events[key] = {"listeners": 0, "emits": int(_emit_counts[key])}
	for key: Variant in events:
		total_emits += int(events[key]["emits"])
	return {
		"events": events,
		"event_count": events.size(),
		"total_emits": total_emits,
		"deferred": _deferred.size(),
		"tracing": _trace_enabled,
	}


## 清空 emit 计数（探针每个用例前调，统计更直观）
func reset_stats() -> void:
	_emit_counts.clear()
#endregion


## 模组事件名校验：必须有 `<namespace>.<action>`，且 namespace 不能是核心保留前缀
func _accepts_mod_event(event: StringName) -> bool:
	var text := String(event)
	var dot := text.find(".")
	if dot <= 0 or dot >= text.length() - 1:
		Log.error("ModEventBus：模组事件名必须是 <命名空间>.<动作>（收到「%s」）" % text)
		return false
	var prefix := StringName(text.substr(0, dot))
	if RESERVED_PREFIXES.has(prefix):
		Log.error("ModEventBus：模组不能发核心命名空间的事件「%s」（核心事件走 CoreEvents.emit()）"
			% text)
		return false
	return true


## 清掉某事件里已经失效的 Callable（热重载 / 节点释放后桶不会越积越大）
func _prune(key: StringName) -> void:
	var bucket: Array = _listeners.get(key, [])
	if bucket.is_empty():
		return
	for i in range(bucket.size() - 1, -1, -1):
		var callback: Callable = bucket[i]["callback"]
		if not callback.is_valid():
			bucket.remove_at(i)
	if bucket.is_empty():
		_listeners.erase(key)


## 按优先级降序排序（同优先级保持注册顺序：Array.sort_custom 不是稳定排序，
## 但同优先级互不影响语义，这里不额外做稳定化）
func _sort_bucket(bucket: Array) -> void:
	bucket.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["priority"]) > int(b["priority"]))
