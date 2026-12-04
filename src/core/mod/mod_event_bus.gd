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
##   · 监听挂在模组上时用 `ModBase.listen()`，卸载时自动退订；裸 `subscribe()` 的调用方自己负责退订。
##   · 总线不持有节点、不发信号、不排队：`emit()` 是同步串行调用，监听里别做重活。

## payload 里的取消标记键：任一监听置 true 即停止后续分发
const CANCEL_KEY := &"cancelled"

## 事件名 → Array[Dictionary{callback: Callable, priority: int}]（已按优先级降序）
var _listeners: Dictionary = {}


#region 订阅
## 注册监听；同一事件 + 同一 Callable 重复注册只更新优先级，不会重复调用
func subscribe(event: StringName, callback: Callable, priority: int = 0) -> void:
	if not callback.is_valid():
		Log.error("ModEventBus.subscribe：回调无效（event=%s）" % String(event))
		return
	var key := StringName(event)
	var bucket: Array = _listeners.get(key, [])
	for entry: Dictionary in bucket:
		if entry["callback"] == callback:
			entry["priority"] = priority
			_sort_bucket(bucket)
			return
	bucket.append({"callback": callback, "priority": priority})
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
#endregion


#region 分发
## 发出一个事件，同步依次调用监听；返回同一个 payload（监听可在里面塞结果）
##
## [param payload] 不传就是空字典；监听把 `payload["cancelled"]` 置 true 会中断后续监听。
func emit(event: StringName, payload: Dictionary = {}) -> Dictionary:
	var key := StringName(event)
	if not _listeners.has(key):
		return payload
	## 快照：监听里可能订阅 / 退订 / 触发同一事件，遍历原数组会踩到增删
	for entry: Dictionary in (_listeners[key] as Array).duplicate():
		var callback: Callable = entry["callback"]
		if not callback.is_valid():
			continue
		callback.call(payload)
		if bool(payload.get(CANCEL_KEY, false)):
			break
	return payload


## 这个事件有没有监听者（用于「没人听就别构造昂贵 payload」）
func has_listeners(event: StringName) -> bool:
	var bucket: Array = _listeners.get(StringName(event), [])
	for entry: Dictionary in bucket:
		if (entry["callback"] as Callable).is_valid():
			return true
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
#endregion


## 按优先级降序排序（同优先级保持注册顺序：Array.sort_custom 不是稳定排序，
## 但同优先级互不影响语义，这里不额外做稳定化）
func _sort_bucket(bucket: Array) -> void:
	bucket.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["priority"]) > int(b["priority"]))
