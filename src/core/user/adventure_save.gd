class_name AdventureSave
extends RefCounted
## 冒险模式的详细存档：`user://users/<id>/adventure.json`。
##
## 分工（**不要双份状态**）：
##   · 「下一关 / 金币 / 周目 / 模式解锁」的权威在 `PlayerProfile`（`user://users.json`），
##     因为多用户列表本来就要读写它，主菜单也直接读它；
##   · 本文件只放 `users.json` 不该背的大块明细：每关通关记录、已解锁的奖励 id、
##     以及关卡内续玩快照（`battle`）。
## 关卡号 → 进关参数 / 通关推进的规则不在本类，见 `AdventureProgress`。
##
## 与原版的对照：
##   · 原版 `PlayerInfo` 把所有东西塞进 `user<id>.dat`，每关续玩另存 `SaveGame` 文件；
##     这里按「摘要进 users.json、明细进用户目录」拆成两个文件（架构文档 §5 的口径）。
##   · 原版记录里有 `Round`（这关是第几周目通的），二周目的「进度清零」靠比较它算出来，
##     不删记录 —— 这里保留同一口径（`is_cleared()` 的 `round` 参数）。
##
## 读法：`AdventureSave.load_from_dir(UserManager.get_current_user_dir())`；
## 写回：改完字段调 `save()`（不做自动落盘，调用方决定时机）。

## 文件名（放在用户目录下，不跟 users.json 混）
const FILE_NAME := "adventure.json"
## 文件格式版本：读到更高版本时进入只读（拒绝覆盖别人的新档）
const VERSION := 1

## 每关通关记录：`"1" -> {"cleared": true, "round": 1, "coins": 25}`（键是关卡序号字符串）
var records: Dictionary = {}
## 冒险奖励已解锁的条目 id（如植物 / 道具的注册表 id；目前没有奖励表，先留空数组）
var unlocked_items: Array[String] = []
## 关卡内续玩快照（`BattleFlow.to_dict()` 的形状 + 各自系统的状态；空 = 没有存档）
var battle: Dictionary = {}

## 存档所在目录（`user://users/<id>`）；空 = 没有当前用户
var _dir: String = ""
## 存档文件完整路径
var _path: String = ""
## 读到更高版本时为 true：只读、不覆盖
var _read_only := false


#region 读写
## 存档文件路径：`<dir>/adventure.json`；dir 为空返回空串
static func file_path(dir: String) -> String:
	if dir.is_empty():
		return ""
	return dir.path_join(FILE_NAME)


## 从用户目录读档；目录为空 / 文件不存在时返回一份空档（不记 error，第一次进关是正常路径）
static func load_from_dir(dir: String) -> AdventureSave:
	var save := AdventureSave.new()
	save._dir = dir
	save._path = file_path(dir)
	if save._path.is_empty():
		Log.warn("冒险存档：没有当前用户目录，本次按空档处理（写回会被跳过）")
		return save
	if not FileAccess.file_exists(save._path):
		return save
	var file := FileAccess.open(save._path, FileAccess.READ)
	if file == null:
		Log.error("冒险存档：读不到 %s（错误码 %d），本次按空档处理"
			% [save._path, FileAccess.get_open_error()])
		return save
	var text := file.get_as_text()
	file.close()
	var json := JSON.new()
	if json.parse(text) != OK:
		Log.error("冒险存档：%s 解析失败（第 %d 行：%s），本次按空档处理"
			% [save._path, json.get_error_line(), json.get_error_message()])
		return save
	if not (json.data is Dictionary):
		Log.error("冒险存档：%s 根节点不是对象，本次按空档处理" % save._path)
		return save
	save._apply_dict(json.data as Dictionary)
	return save


## 把当前内存状态写回文件；没有用户目录 / 只读 / 写失败都只记日志
func save() -> void:
	if _read_only:
		Log.error("冒险存档：存档版本高于本程序，处于只读模式，跳过写入 %s" % _path)
		return
	if _path.is_empty():
		Log.warn("冒险存档：没有可写的路径（没有当前用户），本次不落盘")
		return
	var file := FileAccess.open(_path, FileAccess.WRITE)
	if file == null:
		Log.error("冒险存档：写不了 %s（错误码 %d）" % [_path, FileAccess.get_open_error()])
		return
	file.store_string(JSON.stringify(_to_dict(), "\t"))
	file.close()
#endregion


#region 查询
## 某一关是否在某周目通关过（原版口径：记录里的 Round >= 当前周目才算）
func is_cleared(level: int, round: int = 1) -> bool:
	var record := get_record(level)
	if record.is_empty() or not bool(record.get("cleared", false)):
		return false
	return int(record.get("round", 1)) >= round


## 某周目已通关的最大关卡序号（0 = 一关都没通）
func get_max_cleared_level(round: int = 1) -> int:
	var max_level := 0
	for key: Variant in records.keys():
		var level := int(str(key))
		if level <= max_level:
			continue
		if is_cleared(level, round):
			max_level = level
	return max_level


## 某周目已通关的关卡序号（升序）
func get_cleared_levels(round: int = 1) -> Array[int]:
	var levels: Array[int] = []
	for key: Variant in records.keys():
		var level := int(str(key))
		if level > 0 and is_cleared(level, round):
			levels.append(level)
	levels.sort()
	return levels


## 一关的记录副本；没有记录返回空字典
func get_record(level: int) -> Dictionary:
	var value: Variant = records.get(str(level))
	if value is Dictionary:
		return (value as Dictionary).duplicate()
	return {}


## 这个奖励 id 是否已解锁
func has_unlocked_item(item_id: String) -> bool:
	return unlocked_items.has(item_id)
#endregion


#region 写入
## 记一关通关（同一关重玩只更新周目 / 金币，不重复计数）
func mark_cleared(level: int, round: int, coins: int) -> void:
	if level <= 0:
		Log.warn("冒险存档：关卡序号非法（%d），通关记录被忽略" % level)
		return
	records[str(level)] = {
		"cleared": true,
		"round": maxi(round, 1),
		"coins": maxi(coins, 0),
	}


## 解锁一个奖励条目（幂等）；返回是否本次新解锁
func unlock_item(item_id: String) -> bool:
	if item_id.is_empty() or unlocked_items.has(item_id):
		return false
	unlocked_items.append(item_id)
	return true


## 写一份关卡内续玩快照（`{}` = 清空）
func set_battle_snapshot(state: Dictionary) -> void:
	battle = state.duplicate(true)


## 读关卡内续玩快照（副本；没有返回空字典）
func get_battle_snapshot() -> Dictionary:
	return battle.duplicate(true)


## 清掉续玩快照（通关 / 主动放弃时）
func clear_battle_snapshot() -> void:
	battle.clear()
#endregion


#region 序列化
func _to_dict() -> Dictionary:
	return {
		"version": VERSION,
		"records": records.duplicate(true),
		"unlocked_items": unlocked_items.duplicate(),
		"battle": battle.duplicate(true),
	}


func _apply_dict(data: Dictionary) -> void:
	var version := int(data.get("version", 0))
	if version > VERSION:
		_read_only = true
		Log.error("冒险存档：%s 版本 %d 高于本程序支持的 %d，进入只读模式（拒绝覆盖）"
			% [_path, version, VERSION])
		return
	records = _read_records(data.get("records", {}))
	unlocked_items = _read_string_array(data.get("unlocked_items", []))
	var saved_battle: Variant = data.get("battle", {})
	battle = (saved_battle as Dictionary).duplicate(true) if saved_battle is Dictionary else {}


## 记录表清洗：键必须能转正整数，值必须带 `cleared` 语义；脏数据直接丢
static func _read_records(raw: Variant) -> Dictionary:
	var result: Dictionary = {}
	if not (raw is Dictionary):
		return result
	for key: Variant in (raw as Dictionary).keys():
		var level := int(str(key))
		if level <= 0:
			continue
		var value: Variant = (raw as Dictionary)[key]
		if not (value is Dictionary):
			continue
		var entry: Dictionary = value
		if not bool(entry.get("cleared", false)):
			continue
		result[str(level)] = {
			"cleared": true,
			"round": maxi(int(entry.get("round", 1)), 1),
			"coins": maxi(int(entry.get("coins", 0)), 0),
		}
	return result


## 字符串数组清洗（非字符串项按 `str()` 收，空串丢掉）
static func _read_string_array(raw: Variant) -> Array[String]:
	var result: Array[String] = []
	if not (raw is Array):
		return result
	for item: Variant in (raw as Array):
		var text := str(item)
		if not text.is_empty() and not result.has(text):
			result.append(text)
	return result
#endregion
