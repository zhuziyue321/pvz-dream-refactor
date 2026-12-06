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
##
## 另外在战斗里挂一个「直接过关」按钮：开打后出现在屏幕右下角，点一下把战斗段直接判胜，
## 后面照常掉战利品 → 淡出 → 颁奖屏，用来快速跳到后面的关卡测内容。

## 页签 key，带模组命名空间：面板按它去重，卸载也用同一个
const PAGE_KEY := &"debug_mode:settings"

## 「直接过关」按钮的文案
const PASS_BUTTON_TEXT := "直接过关"
## 按钮离屏幕右下角的留白（底边多让一点，别压住右下角的波次进度条）
const PASS_BUTTON_MARGIN := Vector2(16.0, 44.0)
## 按钮的层号（挂在战斗场景的 `UILayer` 里）：压住手持物 4092 / 战利品 4093，
## 让给暂停菜单与结算面板的 4096
const PASS_BUTTON_Z_INDEX := 4094

## 创造模式勾选框（切换用户后要同步显示，所以自己留着引用）
var _creator_check: CheckBox = null
## 战斗里的「直接过关」按钮（只在开打后存在；场景切走后随场景一起销毁，这一格失效）
var _pass_button: Button = null


func on_load() -> void:
	if not SettingsPanel.register_page(PAGE_KEY, "调试", _build_page):
		Log.warn("[%s] 设置页「调试」注册失败" % id)
	## 页签内容只建一次，档换了（切用户）得自己把勾选框拉回新档的值
	UserManager.current_user_changed.connect(_on_current_user_changed)
	## 战斗开打才挂「直接过关」按钮（过场 / 选卡期间没有战斗段可判胜）
	listen(CoreEvents.BATTLE_STARTED, _on_battle_started)
	listen(CoreEvents.BATTLE_FINISHED, _on_battle_finished)
	## 切场景时旧场景连同按钮一起释放，这里先松手，免得下一场拿到失效引用
	listen(CoreEvents.CORE_SCENE_CHANGING, _on_scene_changing)


func on_unload() -> void:
	if UserManager.current_user_changed.is_connected(_on_current_user_changed):
		UserManager.current_user_changed.disconnect(_on_current_user_changed)
	SettingsPanel.unregister_page(PAGE_KEY)
	_remove_pass_button()


## 面板调用它拼设置项（此时 `SettingsPanel` / `UserManager` 都已就绪）
func _build_page(page: SettingsPage) -> void:
	page.add_hint("创造模式（调试用）：所有解锁判断直接放行 —— 三个模式、图鉴 / 商店 / 花园入口、"
		+ "选关界面的奖杯锁、成就墙。只改判断不改存档，关掉即回到真实进度。")
	page.add_hint("改动写进当前用户的存档；主菜单立刻重刷，选关 / 成就界面重进一次才更新。")
	page.add_hint("战斗里另有一个「直接过关」按钮：开打后出现在屏幕右下角，点一下把本关直接判胜，"
		+ "战利品 / 颁奖屏照常走（用来跳关测内容）。")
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


#region 直接过关按钮
## 开打那一拍把按钮挂到战斗场景的 `UILayer`（屏幕坐标，右下角）
func _on_battle_started(_payload: Dictionary) -> void:
	var host := _find_battle_host()
	if host == null:
		Log.warn("[%s] 战斗已开始，但当前场景不是战斗场景，「直接过关」按钮跳过" % id)
		return
	if _pass_button != null and is_instance_valid(_pass_button):
		_pass_button.visible = true
		return
	var layer := host.get_node_or_null(^"UILayer") as CanvasLayer
	if layer == null:
		Log.warn("[%s] 战斗场景里没有 UILayer，「直接过关」按钮挂不上" % id)
		return
	var button := UiStyle.make_button(PASS_BUTTON_TEXT)
	button.tooltip_text = "调试：把本关直接判胜（战利品 / 颁奖屏照常）"
	button.focus_mode = Control.FOCUS_NONE
	button.z_index = PASS_BUTTON_Z_INDEX
	layer.add_child(button)
	_place_pass_button(button)
	button.pressed.connect(_on_pass_pressed)
	_pass_button = button
	Log.info("[%s] 「直接过关」按钮已挂到战斗场景（右下角）" % id)


## 贴视口右下角：锚点全在右下，偏移按按钮自身最小尺寸往回让留白
##
## 不写死像素 —— 视口在 4:3 ~ 16:9 之间变宽，按钮始终贴在右下角。
func _place_pass_button(button: Button) -> void:
	var min_size := button.get_combined_minimum_size()
	button.anchor_left = 1.0
	button.anchor_top = 1.0
	button.anchor_right = 1.0
	button.anchor_bottom = 1.0
	button.offset_left = -min_size.x - PASS_BUTTON_MARGIN.x
	button.offset_top = -min_size.y - PASS_BUTTON_MARGIN.y
	button.offset_right = -PASS_BUTTON_MARGIN.x
	button.offset_bottom = -PASS_BUTTON_MARGIN.y


## 点按钮：把「最后一波已发完」补齐再走正常清场判胜（`BattleFlow.notify_battle_cleared()`），
## 后面掉战利品 / 淡出 / 颁奖 / 写进度全按真实胜利那条链路走。
##
## 只认战斗段（`BATTLE`）：过场 / 选卡期间流程协程正卡在 `show_zombie()` / `choose_card()` 上，
## 强行改阶段也跳不过那几步，所以按钮只在开打后出现，这里也只处理这一种情况。
func _on_pass_pressed() -> void:
	var host := _find_battle_host()
	if host == null:
		Log.warn("[%s] 「直接过关」：当前不在战斗场景" % id)
		return
	var flow: BattleFlow = host.get_battle_flow()
	if flow == null:
		Log.warn("[%s] 「直接过关」：战斗段取不到" % id)
		return
	if flow.phase != BattleFlow.Phase.BATTLE:
		Log.warn("[%s] 「直接过关」：战斗段不在进行中（phase=%d），忽略" % [id, int(flow.phase)])
		return
	flow.all_waves_are_spawned = true
	flow.notify_battle_cleared()
	Log.info("[%s] 调试：直接过关（第 %d 关 / 第 %d 波 / 共 %d 波）"
		% [id, flow.level, flow.wave, flow.wave_count])


## 分出胜负就把按钮藏掉：接下来是战利品 / 颁奖屏，再点也没意义
func _on_battle_finished(_payload: Dictionary) -> void:
	if _pass_button != null and is_instance_valid(_pass_button):
		_pass_button.visible = false


## 切场景：按钮随旧场景释放，这里只松引用
func _on_scene_changing(_payload: Dictionary) -> void:
	_pass_button = null


## 卸载模组时把按钮摘掉（战斗中途热重载的情况）
func _remove_pass_button() -> void:
	if _pass_button != null and is_instance_valid(_pass_button):
		_pass_button.queue_free()
	_pass_button = null


## 当前场景是不是战斗场景（模组是 `RefCounted`，没有 `get_tree()`，走主循环取）
##
## 用方法探测而不是类名：模组不绑具体脚本，战斗场景换实现也还能用。
func _find_battle_host() -> Node:
	var loop := Engine.get_main_loop() as SceneTree
	if loop == null:
		return null
	var scene := loop.current_scene
	if scene == null or not is_instance_valid(scene):
		return null
	if not scene.has_method("get_battle_flow") or not scene.has_method("finish_level"):
		return null
	return scene
#endregion
