extends ModBase
## 调试模式模组：往设置面板挂一个「调试」页签，里面放调试开关 / 按钮
##
## 页签走 `SettingsPanel.register_page()`，内容由 `SettingsPage` 的 `add_*` 拼。
## 现在两项：
##   · 「创造模式」：打开后当前用户档的所有解锁判断一律放行
##     （三个模式 / 图鉴 / 商店 / 花园 / 选关奖杯锁 / 成就墙），用来跳进度测内容；
##     战斗里卡槽的「冷却中 / 阳光不足」也放行（`card.use_check`）—— 只免「拦」，
##     用掉时照常扣阳光、照常进冷却，不是「无冷却无消耗」；
##   · 「直接过关」按钮：把眼前这一关直接过掉 —— 战斗里点 = 本关判胜（照常掉战利品 / 颁奖），
##     不在战斗里点 = 把当前该打的那关记成已通关（0 金币）、进度推到下一关。
##
## 状态落在个人档里（`PlayerProfile.creator_mode` → `user://users/<id>/profile.json`），所以：
##   · 关掉开关就回到真实进度，不动 `level / 记录 / 成就` 这些存档字段；
##   · 每个用户各开各的；没有当前用户时无处保存，勾选框会弹回原位。
##
## 面板在标题画面就建好了，那时可能还没有用户，所以勾选框 / 进度行在切换用户后要重新同步。

## 页签 key，带模组命名空间：面板按它去重，卸载也用同一个
const PAGE_KEY := &"debug_mode:settings"

## 创造模式勾选框（切换用户后要同步显示，所以自己留着引用）
var _creator_check: CheckBox = null
## 「直接过关」按钮与它下面那行状态（切用户 / 过关后要重刷，所以自己留着引用）
var _pass_button: Button = null
var _pass_status: Label = null


func on_load() -> void:
	if not SettingsPanel.register_page(PAGE_KEY, "调试", _build_page):
		Log.warn("[%s] 设置页「调试」注册失败" % id)
	## 页签内容只建一次，档换了（切用户）得自己把控件拉回新档的值
	UserManager.current_user_changed.connect(_on_current_user_changed)
	## 战斗打完 / 本模组按钮推进进度都会发这条，状态行跟着刷
	listen(CoreEvents.ADVENTURE_LEVEL_COMPLETED, _on_level_completed)
	## 卡槽判「冷却 / 阳光」不放行时问一句：创造模式里一律放行
	listen(CoreEvents.CARD_USE_CHECK, _on_card_use_check)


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

	page.add_hint("直接过关（调试用）：战斗里点 = 本关直接判胜（战利品 / 淡出 / 颁奖照常）；"
		+ "不在战斗里点 = 把当前该打的那关记成已通关（0 金币）、进度推到下一关。"
		+ "周目 / 解锁 / 通关记录都按正常通关写。")
	var pass_row := page.add_row("直接过关")
	_pass_button = UiStyle.make_button("过关")
	_pass_button.tooltip_text = "调试：把眼前这一关直接过掉"
	_pass_button.pressed.connect(_on_pass_pressed)
	pass_row.add_control(_pass_button)
	_pass_status = page.add_hint("")
	_refresh_pass_status()


#region 创造模式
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


## 卡槽判「冷却中 / 阳光不足」拦下来时问一句：创造模式里放行
##
## 放行的只是「拦」：`SeedBank.try_use()` 里阳光照扣（可能透支成负数）、冷却照走，
## 所以这不是「无冷却无消耗」—— 卡面不压暗只是不再拦人，账上的费与计时一分没少。
func _on_card_use_check(payload: Dictionary) -> void:
	if _is_creator_mode():
		payload["ignored"] = true
#endregion


#region 直接过关
## 点按钮：战斗里就把本关判胜，否则直接推进存档进度
##
## 两条路都按「真的通关」写档：战斗里走 `gain → finish_level()`，
## 不在战斗里走 `AdventureProgress.complete_level()`，不走第二条结算。
func _on_pass_pressed() -> void:
	var host := _find_battle_host()
	if host != null:
		_pass_battle(host)
		return
	_pass_profile_level()
	_refresh_pass_status()


## 战斗里：补「最后一波已发完」再走正常清场判胜（掉战利品 → 淡出 → 颁奖 → 写进度）
##
## 只在战斗段（`BATTLE`）可用：过场 / 选卡期间流程协程正卡在 `show_zombie()` /
## `choose_card()` 上，光改阶段也跳不过那几步，这时的点击直接提示等开打。
func _pass_battle(host: Node) -> void:
	var flow: BattleFlow = host.get_battle_flow()
	if flow == null:
		Log.warn("[%s] 直接过关：战斗段取不到" % id)
		return
	if flow.phase != BattleFlow.Phase.BATTLE:
		Log.warn("[%s] 直接过关：战斗还没开打（phase=%d），忽略" % [id, int(flow.phase)])
		_set_pass_status("战斗还没开打（过场 / 选卡中）：等「准备…安放…植物」之后再点。")
		return
	flow.all_waves_are_spawned = true
	flow.notify_battle_cleared()
	_set_pass_status("已把本关判胜：战利品 / 淡出 / 颁奖照常走，结束时会写回存档。")
	Log.info("[%s] 调试：本关直接判胜（第 %d 关 / 第 %d 波 / 共 %d 波）"
		% [id, flow.level, flow.wave, flow.wave_count])


## 不在战斗里：把当前该打的那关记成通关（0 金币），进度推到下一关
func _pass_profile_level() -> void:
	var profile := UserManager.get_current_profile()
	if profile == null:
		Log.warn("[%s] 直接过关：当前没有用户档，进度无处写" % id)
		_set_pass_status("没有当前用户：先在主菜单选 / 新建一个用户。")
		return
	var level := profile.level
	var result := AdventureProgress.complete_level(level, 0)
	if not bool(result.get("ok", false)):
		_set_pass_status("第 %d 关的结算被拒（详见日志）。" % level)
		return
	## 主菜单 / 木牌按新档重刷（和创造模式开关同一条通知）
	UserManager.notify_profile_changed()
	Log.info("[%s] 调试：第 %d 关直接记为通关（下一关 %d）"
		% [id, level, int(result.get("next_level", 0))])


## 状态行：当前该打的关 → 点一次之后到哪（没有用户就说清楚）
func _refresh_pass_status() -> void:
	var profile := UserManager.get_current_profile()
	if profile == null:
		_set_pass_status("当前进度：没有用户档（先在主菜单选 / 新建一个用户）。")
		return
	var next := profile.level + 1
	var note := ""
	if next > PlayerProfile.MAX_LEVEL:
		next = 1
		note = "（下一周目）"
	_set_pass_status("当前进度：%s（第 %d 关）→ 过关后 %s%s"
		% [_level_text(profile.level), profile.level, _level_text(next), note])


func _set_pass_status(text: String) -> void:
	if _pass_status != null and is_instance_valid(_pass_status):
		_pass_status.text = text


## 关卡序号 → 「大关-小关」文案（1 → 1-1，50 → 5-10）
func _level_text(level: int) -> String:
	var clamped := clampi(level, 1, PlayerProfile.MAX_LEVEL)
	var stage := floori(float(clamped - 1) / float(PlayerProfile.LEVELS_PER_AREA)) + 1
	var sub := (clamped - 1) % PlayerProfile.LEVELS_PER_AREA + 1
	return "%d-%d" % [stage, sub]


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


func _on_current_user_changed(_user_name: String) -> void:
	_sync_check()
	_refresh_pass_status()


## 战斗打完 / 按钮推进了进度：状态行按新档重刷
func _on_level_completed(_payload: Dictionary) -> void:
	_refresh_pass_status()


## 勾选框回到当前档的值（`set_pressed_no_signal`：不回写存档、不递归触发回调）
func _sync_check() -> void:
	if _creator_check == null or not is_instance_valid(_creator_check):
		return
	_creator_check.set_pressed_no_signal(_is_creator_mode())
