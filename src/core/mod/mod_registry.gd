extends RefCounted
class_name ModRegistry
## 一张注册表：一种游戏对象（卡片 / 植物 / 僵尸 / 关卡 …）的「标识符 → 内容」
##
## 不要自己 `new`，从 `ModLoader.registries` 取：
##   ModLoader.registries.register(&"card", &"pvz:sunflower", {...})
##   var card: Variant = ModLoader.registries.get_registry(&"card").get_entry(&"pvz:sunflower")
##
## 约定：
##   · key 一律 `命名空间:路径`（见 `ModId`）；省略命名空间时按核心命名空间补全。
##   · 同一 key 只能登记一次：重复登记是**错误**，先来的留下、后来的被拒（不静默覆盖）。
##   · 全部模组装完后由 `ModLoader` 统一 `freeze()`；冻结后登记一律拒绝 ——
##     读的一方因此可以假设「内容集合在游戏进行中不变」，不必每帧判空。
##   · 遍历顺序 = 登记顺序：加载条、图鉴、选关列表要的是稳定顺序，不是哈希顺序。

## 表名（同样带命名空间，如 `pvz:card`）
var name: ModId = null

## key(StringName) → 内容
var _entries: Dictionary = {}
## key → 登记方命名空间（诊断 / 按模组切分用）
var _origins: Dictionary = {}
## 登记顺序（`get_ids()` 按它返回）
var _order: Array[StringName] = []
var _frozen := false


func _init(registry_name: ModId) -> void:
	name = registry_name


#region 登记
## 登记一条内容；`id` 可给 ModId 或字符串
##
## 返回 false 的三种情况都记 error：标识符非法 / 表已冻结 / 重复登记。
func register(id: Variant, value: Variant) -> bool:
	var entry_id := ModId.resolve(id)
	if entry_id == null:
		_reject(id, "标识符非法")
		Log.error("ModRegistry(%s)：标识符非法，登记失败：%s" % [get_name_key(), String(id)])
		return false
	var key := entry_id.key()
	if _frozen:
		_reject(key, "表已冻结")
		Log.error("ModRegistry(%s)：已冻结，拒绝登记 %s（冻结在 core.mods_loaded 之前完成）"
			% [get_name_key(), String(key)])
		return false
	if _entries.has(key):
		_reject(key, "重复登记")
		Log.error("ModRegistry(%s)：%s 已由「%s」登记，重复登记被拒"
			% [get_name_key(), String(key), String(_origins.get(key, ""))])
		return false
	if value == null:
		_reject(key, "内容为 null")
		Log.error("ModRegistry(%s)：%s 的内容为 null，登记被拒" % [get_name_key(), String(key)])
		return false
	_entries[key] = value
	_origins[key] = entry_id.namespace_name
	_order.append(key)
	CoreEvents.emit(CoreEvents.REGISTRY_REGISTERED, {
		"table": get_name_key(),
		"id": key,
		"namespace": entry_id.namespace_name,
	})
	return true


## 广播「登记被拒」（模组靠它知道自己写错了哪条 id / 是不是晚了）
func _reject(id: Variant, reason: String) -> void:
	CoreEvents.emit(CoreEvents.REGISTRY_REJECTED, {
		"table": get_name_key(),
		"id": String(id),
		"reason": reason,
	})


## 撤销一条内容（只在未冻结时可用；模组热重载以外不要调）
func unregister(id: Variant) -> bool:
	var entry_id := ModId.resolve(id)
	if entry_id == null:
		return false
	if _frozen:
		Log.error("ModRegistry(%s)：已冻结，拒绝撤销 %s" % [get_name_key(), String(entry_id.key())])
		return false
	var key := entry_id.key()
	if not _entries.has(key):
		return false
	_entries.erase(key)
	_origins.erase(key)
	_order.erase(key)
	CoreEvents.emit(CoreEvents.REGISTRY_UNREGISTERED, {"table": get_name_key(), "id": key})
	return true
#endregion


#region 查询
## 取内容；没登记返回 null（**不记日志**，属于正常查询）
func get_entry(id: Variant) -> Variant:
	var entry_id := ModId.resolve(id)
	if entry_id == null:
		return null
	return _entries.get(entry_id.key())


## 取内容；没登记当错误记日志（配置表 / 存档引用了不存在的 id 时用）
func require_entry(id: Variant) -> Variant:
	var entry: Variant = get_entry(id)
	if entry == null:
		Log.error("ModRegistry(%s)：没有登记 %s" % [get_name_key(), String(id)])
	return entry


func has(id: Variant) -> bool:
	var entry_id := ModId.resolve(id)
	return entry_id != null and _entries.has(entry_id.key())


## 某个命名空间登记的全部内容（副本；调试面板 / 模组自检用）
func get_entries_of(namespace_value: String) -> Dictionary:
	var out := {}
	for key: StringName in _order:
		if String(_origins.get(key, "")) == namespace_value:
			out[key] = _entries[key]
	return out


## 登记顺序的 key 列表（副本）
func get_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	ids.assign(_order)
	return ids


## key → 内容的副本（遍历 / 序列化用）
func get_entries() -> Dictionary:
	return _entries.duplicate()


func get_name_key() -> StringName:
	return name.key() if name != null else &""


func size() -> int:
	return _entries.size()


func is_empty() -> bool:
	return _entries.is_empty()
#endregion


#region 冻结
## 冻结：此后拒绝一切登记 / 撤销（`ModLoader` 在全部模组装完后调用）
func freeze() -> void:
	if _frozen:
		return
	_frozen = true
	Log.info("ModRegistry(%s)：已冻结，共 %d 条" % [get_name_key(), _entries.size()])
	CoreEvents.emit(CoreEvents.REGISTRY_FROZEN, {
		"table": get_name_key(),
		"entries": _entries.size(),
	})


## 解冻：只给模组热重载用（正常流程走 `ModLoader.unload_all()` 清表）
func unfreeze() -> void:
	_frozen = false


func is_frozen() -> bool:
	return _frozen


## 清空内容并解冻（等同于这张表刚被创建）
func clear() -> void:
	_entries.clear()
	_origins.clear()
	_order.clear()
	_frozen = false
#endregion


func get_stats() -> Dictionary:
	return {
		"name": String(get_name_key()),
		"entries": _entries.size(),
		"frozen": _frozen,
	}
