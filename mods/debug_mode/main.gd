extends ModBase
## 调试模式模组：往设置面板挂一个「调试」页签，里面放调试开关
##
## 页签走 `SettingsPanel.register_page()`，内容由 `SettingsPage` 的 `add_*` 拼。
## 目前只有一个「创造模式」：打开后当前用户档的所有解锁判断一律放行
## （三个模式 / 图鉴 / 商店 / 花园 / 选关奖杯锁 / 成就墙），用来跳进度测内容。
##
## 状态落在个人档里（`PlayerProfile.creator_mode` → `user://users/<id>/profile.json`），所以：
##   · 关掉开关就回到真实进度，不动 `level / 记录 / 成就` 这些存档字段；
##   · 每个用户各开各的；没有当前用户时无处保存，勾选框会弹回原位。
##
## 面板在标题画面就建好了，那时可能还没有用户，所以勾选框在切换用户后要重新同步。

## 页签 key，带模组命名空间：面板按它去重，卸载也用同一个
const PAGE_KEY := &"debug_mode:settings"

## 创造模式勾选框（切换用户后要同步显示，所以自己留着引用）
var _creator_check: CheckBox = null


func on_load() -> void:
	if not SettingsPanel.register_page(PAGE_KEY, "调试", _build_page):
		Log.warn("[%s] 设置页「调试」注册失败" % id)
	## 页签内容只建一次，档换了（切用户）得自己把勾选框拉回新档的值
	UserManager.current_user_changed.connect(_on_current_user_changed)


func on_unload() -> void:
	if UserManager.current_user_changed.is_connected(_on_current_user_changed):
		UserManager.current_user_changed.disconnect(_on_current_user_changed)
	SettingsPanel.unregister_page(PAGE_KEY)


## 面板调用它拼设置项（此时 `SettingsPanel` / `UserManager` 都已就绪）
func _build_page(page: SettingsPage) -> void:
	page.add_hint("创造模式（调试用）：所有解锁判断直接放行 —— 三个模式、图鉴 / 商店 / 花园入口、"
		+ "选关界面的奖杯锁、成就墙。只改判断不改存档，关掉即回到真实进度。")
	page.add_hint("改动写进当前用户的存档；主菜单立刻重刷，选关 / 成就界面重进一次才更新。")
	var row := page.add_row("创造模式")
	_creator_check = UiStyle.make_check_box("")
	_creator_check.button_pressed = _is_creator_mode()
	_creator_check.toggled.connect(_on_creator_mode_toggled)
	row.add_control(_creator_check)


## 当前档是否已开创造模式（没有用户档 = 没开）
func _is_creator_mode() -> bool:
	var profile := UserManager.get_current_profile()
	return profile != null and profile.creator_mode


func _on_creator_mode_toggled(pressed: bool) -> void:
	var profile := UserManager.get_current_profile()
	if profile == null:
		Log.warn("[%s] 当前没有用户档，创造模式无处保存" % id)
		_sync_check()
		return
	profile.creator_mode = pressed
	UserManager.save_users()
	## 通知界面按新档重刷（主菜单监听 `current_user_changed`）
	UserManager.notify_profile_changed()
	Log.info("[%s] 创造模式 = %s" % [id, "开" if pressed else "关"])


func _on_current_user_changed(_user_name: String) -> void:
	_sync_check()


## 勾选框回到当前档的值（`set_pressed_no_signal`：不回写存档、不递归触发回调）
func _sync_check() -> void:
	if _creator_check == null or not is_instance_valid(_creator_check):
		return
	_creator_check.set_pressed_no_signal(_is_creator_mode())
