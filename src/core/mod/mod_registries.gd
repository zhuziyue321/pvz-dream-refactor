extends RefCounted
class_name ModRegistries
## 注册表集合（`ModLoader.registries`）：按名字取表、统一冻结 / 清空
##
## 表名同样是 `命名空间:路径`：`&"card"` 会补成 `pvz:card`。
## 核心与模组共用这一份集合：
##   扩核心表   → `get_or_create(&"card")`（已经存在就复用）
##   开自己的表 → `get_or_create(StringName(id) + ":quest")`
##
## 生命周期由 `ModLoader` 管，业务代码只管取用：
##   模组 on_load / on_all_loaded   → 登记内容
##   全部模组装完                   → `freeze_all()`（登记窗口关闭）
##   `ModLoader.unload_all()`       → `clear()`（表与内容一起丢，热重载从头来）

## 表名 key(StringName) → ModRegistry
var _tables: Dictionary = {}
## 创建顺序（`get_keys()` 按它返回）
var _order: Array[StringName] = []


#region 取表
## 取一张表，没有就建；表名非法返回 null
func get_or_create(registry_name: Variant) -> ModRegistry:
	var reg_id := ModId.parse(registry_name)
	if reg_id == null:
		Log.error("ModRegistries：表名非法，取表失败：%s" % String(registry_name))
		return null
	var key := reg_id.key()
	var table: ModRegistry = _tables.get(key)
	if table != null:
		return table
	table = ModRegistry.new(reg_id)
	_tables[key] = table
	_order.append(key)
	return table


## 只取不建；这张表还没人创建过时返回 null
func get_registry(registry_name: Variant) -> ModRegistry:
	var reg_id := ModId.parse(registry_name)
	if reg_id == null:
		return null
	return _tables.get(reg_id.key()) as ModRegistry


## 只取不建；没建过当错误记日志（核心读路径用，能早点发现「忘了注册」）
func require_registry(registry_name: Variant) -> ModRegistry:
	var table := get_registry(registry_name)
	if table == null:
		Log.error("ModRegistries：注册表「%s」不存在（没有任何一方 get_or_create 过）"
			% String(registry_name))
	return table


func has_registry(registry_name: Variant) -> bool:
	return get_registry(registry_name) != null


## 已创建的表名（创建顺序，副本）
func get_keys() -> Array[StringName]:
	var keys: Array[StringName] = []
	keys.assign(_order)
	return keys


func size() -> int:
	return _tables.size()
#endregion


#region 登记
## 一步登记：取表（没有就建）→ 登记一条内容
##
## `id` 省略命名空间时按核心命名空间补全；模组里更推荐 `ModBase.register()`，
## 那个会自动挂上模组自己的命名空间。
func register(registry_name: Variant, id: Variant, value: Variant) -> bool:
	var table := get_or_create(registry_name)
	if table == null:
		return false
	return table.register(id, value)
#endregion


#region 冻结 / 清空
## 关闭全部表的登记窗口（`ModLoader` 在 `core.mods_loaded` 之前调用一次）
func freeze_all() -> void:
	for key: StringName in _order:
		var table: ModRegistry = _tables.get(key)
		if table != null:
			table.freeze()


## 重新打开登记窗口（只给模组热重载用）
func unfreeze_all() -> void:
	for key: StringName in _order:
		var table: ModRegistry = _tables.get(key)
		if table != null:
			table.unfreeze()


## 丢掉全部表（`ModLoader.unload_all()` 调；表的下次取用要重新 `get_or_create`）
func clear() -> void:
	_tables.clear()
	_order.clear()


## 全部表的内容总条数（日志 / 调试面板用）
func get_total_entries() -> int:
	var total := 0
	for key: StringName in _order:
		var table: ModRegistry = _tables.get(key)
		if table != null:
			total += table.size()
	return total


func get_stats() -> Dictionary:
	return {
		"tables": _tables.size(),
		"entries": get_total_entries(),
		"keys": get_keys(),
	}
#endregion
