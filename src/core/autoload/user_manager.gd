extends Node
class_name UserManagerClass
## 用户系统（autoload: UserManager）
##
## 精简移植自原版 `Lawn/System/ProfileMgr.cpp` + `PlayerInfo.cpp`：
## 管理「用户索引 + 当前用户 + 每个用户的基础档」：
##   · 索引 `user://users.json`：只留 id / 名字 / next_id / current（建删改查列表用）；
##   · 个人档 `user://users/<id>/profile.json`：完整 `PlayerProfile`（进度 / 金币 / 解锁…）；
##   · 同目录下还有 `adventure.json`（`AdventureSave` 的明细）。
## 旧版 v1 的 users.json 把整份档写在索引里，启动时自动拆到个人档并重写索引。
##
## 与原版的差异：
##   · 原版把「用户摘要」写 `userdata/users.dat`、每个用户的详细档写 `userdata/user<id>.dat`；
##     这里索引与个人档都是 JSON，目录固定 `user://users/<id>/`，改名不搬目录。
##   · 原版启动时没有用户就弹「NEW USER」创建框（见 LawnApp::FinishCreateUserDialog 的调用链）；
##     这里不在 autoload 里静默造默认档，由主菜单判断 `get_current_profile() == null` 后
##     打开创建面板 —— 和原版「没有档案就先建一个」的流程一致。
##   · 原版最多 200 个档案、UserDialog 只在少于 8 个时显示「建立新用户」；
##     这里直接限制 8 个，避免列表 / 存档目录无限增长。
##
## 业务侧只认这里：取当前档 `get_current_profile()`，切用户 `switch_user()`，
## 加 / 改名 / 删 `add_user()` / `rename_user()` / `delete_user()`。
## 改完档里的数值后调 `save_users()` 落盘（索引 + 每份个人档一起写）。

## 用户列表或当前用户发生变化（列表重建用）
signal users_changed
## 当前用户切换 / 被改名 / 被删除后发出；空串 = 当前没有用户
signal current_user_changed(user_name: String)

const USERS_PATH := "user://users.json"
## 索引版本：v1 = 整份档写在 users.json（读时迁移）；v2 = 索引只留摘要
const USERS_VERSION := 2
## 个人档版本：读到更高版本时该文件进入只读（避免旧程序写坏新档）
const PROFILE_VERSION := 1
## 个人档文件名（放在 user://users/<id>/ 下）
const PROFILE_FILE_NAME := "profile.json"
## 每个用户一个目录：个人档与后续关卡存档 / 配置放这里
const USERS_DIR := "user://users"
## 与 UserDialog 的口径一致：最多 8 个用户（原版列表里 mNumUsers < 8 才显示「建立新用户」）
const MAX_USERS := 8
## 原版 NewUserDialog 的 mMaxChars
const MAX_NAME_LENGTH := 12
## 读到更高版本档时的统一错误文案
const READ_ONLY_ERROR := "用户存档版本过高，当前为只读模式"

## 用户列表（按创建顺序；列表显示时当前用户排第一）
var _profiles: Array[PlayerProfile] = []
var _current_name := ""
## 下一个用户 id（用户目录名用；用户改名不影响目录）
var _next_id := 1
## 索引版本过高时进入只读，禁止覆盖别人的新档
var _read_only := false
## 个人档版本过高 / 损坏的 id：这些档不写回（索引仍可写）
var _read_only_profile_ids: Dictionary = {}


func _ready() -> void:
	load_users()


#region 查询
func get_user_count() -> int:
	return _profiles.size()


func get_user_names() -> Array[String]:
	var names: Array[String] = []
	for profile: PlayerProfile in _profiles:
		names.append(profile.name)
	return names


## 全部用户档（浅拷贝数组，元素本身仍是同一个对象；只读遍历用）
func get_profiles() -> Array[PlayerProfile]:
	return _profiles.duplicate()


func get_current_user_name() -> String:
	return _current_name


## 当前用户档；没有用户时返回 null（主菜单据此弹创建面板）
func get_current_profile() -> PlayerProfile:
	var index := _find_index(_current_name)
	return _profiles[index] if index >= 0 else null


## 按名字取用户档（不区分大小写，与原版 `StringLessNoCase` 的 ProfileMap 一致）
func get_profile(user_name: String) -> PlayerProfile:
	var index := _find_index(user_name)
	return _profiles[index] if index >= 0 else null


## 档内字段被原地改写（如调试页的创造模式开关）后调它：复用 `current_user_changed`
## 让主菜单等界面按新档重刷。当前用户不变，只是通知「数据变了」。
func notify_profile_changed() -> void:
	current_user_changed.emit(_current_name)
	CoreEvents.emit(CoreEvents.USER_PROFILE_CHANGED, {"name": _current_name})


## 当前用户的存档目录；没有用户时返回空串。后续关卡存档写这里，不要直接拼用户名
## （用户名只用于显示，目录名用 id，改名不会挪目录）。
func get_current_user_dir() -> String:
	var profile := get_current_profile()
	return get_user_dir(profile) if profile != null else ""


func get_user_dir(profile: PlayerProfile) -> String:
	return "%s/%d" % [USERS_DIR, profile.id]


## 去掉首尾空白、把换行 / 制表符折成空格、合并连续空格（原版 `NewUserDialog::GetName`）
func normalize_name(raw_name: String) -> String:
	var text := raw_name.strip_edges()
	text = text.replace("\r", " ").replace("\n", " ").replace("\t", " ")
	while text.contains("  "):
		text = text.replace("  ", " ")
	return text
#endregion


#region 增删改 / 切换
## 新建用户；成功返回空串，失败返回给界面显示的中文原因
func add_user(raw_name: String) -> String:
	if _read_only:
		return READ_ONLY_ERROR
	var user_name := normalize_name(raw_name)
	if user_name.is_empty():
		return "用户名不能为空"
	if user_name.length() > MAX_NAME_LENGTH:
		return "用户名最多 %d 个字符" % MAX_NAME_LENGTH
	if _profiles.size() >= MAX_USERS:
		return "最多只能创建 %d 个用户" % MAX_USERS
	if _find_index(user_name) >= 0:
		return "该用户名已存在"

	var profile := PlayerProfile.new()
	profile.id = _next_id
	_next_id += 1
	profile.name = user_name
	_profiles.append(profile)
	_ensure_user_dir(profile)

	## 没有任何用户时，新建的这个直接成为当前用户（首次启动建档后主菜单就能读到名字）
	var became_current := _current_name.is_empty()
	if became_current:
		_current_name = user_name
	save_users()
	users_changed.emit()
	CoreEvents.emit(CoreEvents.USER_CREATED, {"name": user_name, "id": profile.id})
	CoreEvents.emit(CoreEvents.USER_LIST_CHANGED, {})
	if became_current:
		current_user_changed.emit(_current_name)
		CoreEvents.emit(CoreEvents.USER_SWITCHED, {"name": _current_name, "previous": ""})
	Log.info("用户系统：新建用户「%s」（id=%d）" % [user_name, profile.id])
	return ""


## 重命名用户；成功返回空串，失败返回原因
func rename_user(old_name: String, new_name: String) -> String:
	if _read_only:
		return READ_ONLY_ERROR
	var old_key := normalize_name(old_name)
	var new_key := normalize_name(new_name)
	if new_key.is_empty():
		return "新用户名不能为空"
	if new_key.length() > MAX_NAME_LENGTH:
		return "新用户名最多 %d 个字符" % MAX_NAME_LENGTH

	var index := _find_index(old_key)
	if index < 0:
		return "原用户不存在"
	if old_key == new_key:
		return "新用户名不能与原用户名相同"
	var duplicate := _find_index(new_key)
	if duplicate >= 0 and duplicate != index:
		return "新用户名已存在"

	var profile := _profiles[index]
	var was_current := profile.name == _current_name
	profile.name = new_key
	if was_current:
		_current_name = new_key
	save_users()
	users_changed.emit()
	CoreEvents.emit(CoreEvents.USER_RENAMED, {"old_name": old_key, "new_name": new_key})
	CoreEvents.emit(CoreEvents.USER_LIST_CHANGED, {})
	if was_current:
		current_user_changed.emit(_current_name)
		CoreEvents.emit(CoreEvents.USER_SWITCHED, {"name": new_key, "previous": old_key})
	Log.info("用户系统：用户「%s」改名为「%s」" % [old_key, new_key])
	return ""


## 删除用户；成功返回空串，失败返回原因。
## 删的是当前用户时自动切到列表里的第一个；删光后当前用户为空（界面负责再弹创建）。
func delete_user(user_name: String) -> String:
	if _read_only:
		return READ_ONLY_ERROR
	var index := _find_index(normalize_name(user_name))
	if index < 0:
		return "用户不存在"

	var profile := _profiles[index]
	var deleted_name := profile.name
	var was_current := deleted_name == _current_name
	_delete_user_dir(profile)
	_read_only_profile_ids.erase(profile.id)
	_profiles.remove_at(index)
	if was_current:
		_current_name = _profiles[0].name if not _profiles.is_empty() else ""
	save_users()
	users_changed.emit()
	CoreEvents.emit(CoreEvents.USER_DELETED, {"name": deleted_name})
	CoreEvents.emit(CoreEvents.USER_LIST_CHANGED, {})
	if was_current:
		current_user_changed.emit(_current_name)
		CoreEvents.emit(CoreEvents.USER_SWITCHED, {"name": _current_name, "previous": deleted_name})
	Log.info("用户系统：已删除用户「%s」" % deleted_name)
	return ""


## 切换当前用户；成功返回空串，失败返回原因。
## 存档由调用方在切换前自己保存（当前只有用户档本身，`save_users()` 已经在内部处理）。
func switch_user(user_name: String) -> String:
	if _read_only:
		return READ_ONLY_ERROR
	var index := _find_index(normalize_name(user_name))
	if index < 0:
		return "用户不存在"

	var canonical := _profiles[index].name
	if canonical == _current_name:
		return ""
	var previous := _current_name
	_current_name = canonical
	save_users()
	current_user_changed.emit(_current_name)
	CoreEvents.emit(CoreEvents.USER_SWITCHED, {"name": canonical, "previous": previous})
	Log.info("用户系统：切换到「%s」" % _current_name)
	return ""
#endregion


#region 落盘
## 读 `user://users.json`：索引只给 id / 名字，完整档从各自的 `profile.json` 读。
## 旧版 v1（整份档在索引里）启动时拆到个人档并重写成 v2 索引；
## 文件不存在 / 损坏 / 版本过高都按「没有用户」处理，不静默覆盖。
func load_users() -> void:
	_profiles.clear()
	_current_name = ""
	_next_id = 1
	_read_only = false
	_read_only_profile_ids.clear()

	if not FileAccess.file_exists(USERS_PATH):
		return
	var file := FileAccess.open(USERS_PATH, FileAccess.READ)
	if file == null:
		Log.error("用户系统：读不到 %s（错误码 %d），本次按没有用户处理"
			% [USERS_PATH, FileAccess.get_open_error()])
		return
	var text := file.get_as_text()
	file.close()

	var json := JSON.new()
	var err := json.parse(text)
	if err != OK:
		Log.error("用户系统：%s 解析失败（第 %d 行：%s），本次按没有用户处理"
			% [USERS_PATH, json.get_error_line(), json.get_error_message()])
		return
	if not (json.data is Dictionary):
		Log.error("用户系统：%s 根节点不是对象，本次按没有用户处理" % USERS_PATH)
		return

	var data: Dictionary = json.data
	var version := int(data.get("version", 0))
	if version > USERS_VERSION:
		_read_only = true
		Log.error("用户系统：%s 版本 %d 高于本程序支持的 %d，进入只读模式（拒绝覆盖）"
			% [USERS_PATH, version, USERS_VERSION])
		return
	var legacy := version < USERS_VERSION
	if legacy:
		Log.info("用户系统：%s 是旧版（v%d），启动时拆分到各用户目录" % [USERS_PATH, version])

	var saved_next_id := maxi(int(data.get("next_id", 1)), 1)
	var max_id := 0
	var used_ids: Dictionary = {}
	var saved_users: Variant = data.get("users", [])
	if saved_users is Array:
		for entry: Variant in saved_users:
			if not (entry is Dictionary):
				continue
			var entry_dict: Dictionary = entry as Dictionary
			var indexed := PlayerProfile.new()
			if legacy:
				## 旧档整份字段都在索引里，先拿它当个人档的初值
				indexed = PlayerProfile.from_dict(entry_dict)
			else:
				indexed.id = maxi(int(entry_dict.get("id", 0)), 0)
				indexed.name = str(entry_dict.get("name", ""))
			if indexed.name.is_empty():
				Log.warn("用户系统：%s 里有一条空用户名，已跳过" % USERS_PATH)
				continue
			if _find_index(indexed.name) >= 0:
				Log.warn("用户系统：用户名「%s」重复，已跳过" % indexed.name)
				continue
			if indexed.id <= 0:
				indexed.id = saved_next_id
			if used_ids.has(indexed.id):
				var reassigned := maxi(saved_next_id, max_id + 1)
				Log.warn("用户系统：用户「%s」的 id %d 重复，改用 %d"
					% [indexed.name, indexed.id, reassigned])
				indexed.id = reassigned
			used_ids[indexed.id] = true
			_ensure_user_dir(indexed)

			var profile := indexed
			if legacy and not FileAccess.file_exists(_profile_path(indexed)):
				## 迁移：整份旧档写进个人档；已有个人档时以它为准（上次迁移中断过）
				if _write_profile(indexed):
					Log.info("用户系统：迁移用户「%s」→ %s" % [indexed.name, _profile_path(indexed)])
			else:
				profile = _load_profile(indexed)
			_profiles.append(profile)
			max_id = maxi(max_id, indexed.id)
	_next_id = maxi(saved_next_id, max_id + 1)

	var saved_current := str(data.get("current", ""))
	var current_index := _find_index(saved_current)
	var needs_rewrite := legacy
	if current_index >= 0:
		_current_name = _profiles[current_index].name
	elif not _profiles.is_empty():
		_current_name = _profiles[0].name
		Log.warn("用户系统：当前用户「%s」不存在，改用「%s」" % [saved_current, _current_name])
		needs_rewrite = true
	else:
		_current_name = ""
	Log.info("用户系统：已加载 %d 个用户（当前：%s）"
		% [_profiles.size(), _current_name if not _current_name.is_empty() else "无"])
	if needs_rewrite:
		save_users()


## 把每份个人档与用户索引写回磁盘：先写个人档，避免索引指向还没有内容的目录。
func save_users() -> void:
	if _read_only:
		Log.error("用户系统：存档版本高于本程序，处于只读模式，跳过写入 %s" % USERS_PATH)
		return
	CoreEvents.emit(CoreEvents.SAVE_BEFORE_WRITE, {"target": &"users", "path": USERS_PATH})
	for profile: PlayerProfile in _profiles:
		_write_profile(profile)
	var users: Array[Dictionary] = []
	for profile: PlayerProfile in _profiles:
		users.append({"id": profile.id, "name": profile.name})
	var data := {
		"version": USERS_VERSION,
		"current": _current_name,
		"next_id": _next_id,
		"users": users,
	}
	var file := FileAccess.open(USERS_PATH, FileAccess.WRITE)
	if file == null:
		Log.error("用户系统：写不了 %s（错误码 %d）" % [USERS_PATH, FileAccess.get_open_error()])
		CoreEvents.emit(CoreEvents.SAVE_AFTER_WRITE,
			{"target": &"users", "path": USERS_PATH, "ok": false})
		return
	file.store_string(JSON.stringify(data, "\t"))
	file.close()
	CoreEvents.emit(CoreEvents.SAVE_AFTER_WRITE,
		{"target": &"users", "path": USERS_PATH, "ok": true})


## 读 `user://users/<id>/profile.json`；缺文件 / 损坏 / 版本过高时退回索引里的初值，
## 损坏与高版本的文件标记为只读，不让 `save_users()` 覆盖它。
func _load_profile(indexed: PlayerProfile) -> PlayerProfile:
	var path := _profile_path(indexed)
	if not FileAccess.file_exists(path):
		Log.warn("用户系统：个人档 %s 不存在，按索引重建（进度走默认值）" % path)
		return indexed
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		Log.error("用户系统：读不到个人档 %s（错误码 %d），该文件只读"
			% [path, FileAccess.get_open_error()])
		_read_only_profile_ids[indexed.id] = true
		return indexed
	var text := file.get_as_text()
	file.close()
	var json := JSON.new()
	if json.parse(text) != OK:
		Log.error("用户系统：个人档 %s 解析失败（第 %d 行：%s），该文件只读"
			% [path, json.get_error_line(), json.get_error_message()])
		_read_only_profile_ids[indexed.id] = true
		return indexed
	if not (json.data is Dictionary):
		Log.error("用户系统：个人档 %s 根节点不是对象，该文件只读" % path)
		_read_only_profile_ids[indexed.id] = true
		return indexed
	var data: Dictionary = json.data
	var version := int(data.get("version", 0))
	if version > PROFILE_VERSION:
		_read_only_profile_ids[indexed.id] = true
		Log.error("用户系统：个人档 %s 版本 %d 高于本程序支持的 %d，该文件只读"
			% [path, version, PROFILE_VERSION])
		return indexed
	var profile := PlayerProfile.from_dict(data)
	## 名字 / id 的权威在索引：改名不会漏写个人档，手改个人档也不会造成索引重名
	profile.id = indexed.id
	profile.name = indexed.name
	return profile


## 写一份个人档；只读档跳过，避免高版本 / 损坏的文件被旧程序覆盖。
func _write_profile(profile: PlayerProfile) -> bool:
	if _read_only_profile_ids.has(profile.id):
		return false
	var path := _profile_path(profile)
	_ensure_user_dir(profile)
	var data := {"version": PROFILE_VERSION}
	data.merge(profile.to_dict())
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		Log.error("用户系统：写不了个人档 %s（错误码 %d）" % [path, FileAccess.get_open_error()])
		return false
	file.store_string(JSON.stringify(data, "\t"))
	file.close()
	return true
#endregion


#region 内部工具
## 不区分大小写地找用户名下标；找不到返回 -1
func _find_index(user_name: String) -> int:
	if user_name.is_empty():
		return -1
	var key := user_name.to_lower()
	for i in _profiles.size():
		if _profiles[i].name.to_lower() == key:
			return i
	return -1


## 个人档完整路径：`<dir>/profile.json`
func _profile_path(profile: PlayerProfile) -> String:
	return get_user_dir(profile).path_join(PROFILE_FILE_NAME)


## 新建用户时建存档目录（`user://users/<id>/`），后续存档直接往里写
func _ensure_user_dir(profile: PlayerProfile) -> void:
	var path := get_user_dir(profile)
	if DirAccess.dir_exists_absolute(path):
		return
	var err := DirAccess.make_dir_recursive_absolute(path)
	if err != OK:
		Log.error("用户系统：创建用户目录失败 %s（错误码 %d）" % [path, err])


## 删用户时连存档目录一起删（原版 `PlayerInfo::DeleteUserFiles` 的等价物）
func _delete_user_dir(profile: PlayerProfile) -> void:
	var path := get_user_dir(profile)
	if DirAccess.dir_exists_absolute(path):
		_delete_dir_recursive(path)


func _delete_dir_recursive(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		Log.warn("用户系统：打不开要删除的目录 %s" % path)
		return
	for file_name: String in dir.get_files():
		var err := DirAccess.remove_absolute(path.path_join(file_name))
		if err != OK:
			Log.warn("用户系统：删除文件失败 %s（错误码 %d）" % [path.path_join(file_name), err])
	for sub_name: String in dir.get_directories():
		_delete_dir_recursive(path.path_join(sub_name))
	var err := DirAccess.remove_absolute(path)
	if err != OK:
		Log.warn("用户系统：删除目录失败 %s（错误码 %d）" % [path, err])
#endregion
