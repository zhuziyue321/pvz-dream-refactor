extends ModBase
## 调试模式模组：往设置面板挂一个「调试」页签，里面放调试开关 / 按钮
##
## 页签走 `SettingsPanel.register_page()`，内容由 `SettingsPage` 的 `add_*` 拼。
## 现在四项：
##   · 「创造模式」：打开后当前用户档的所有解锁判断一律放行
##     （三个模式 / 图鉴 / 商店 / 花园 / 选关奖杯锁 / 成就墙），用来跳进度测内容；
##     战斗里卡槽的「冷却中 / 阳光不足」也放行（`card.use_check`）—— 只免「拦」，
##     用掉时照常扣阳光、照常进冷却，不是「无冷却无消耗」；
##   · 「直接过关」按钮：把眼前这一关直接过掉 —— 战斗里点 = 本关判胜（照常掉战利品 / 颁奖），
##     不在战斗里点 = 把当前该打的那关记成已通关（0 金币）、进度推到下一关；
##   · 「杀死僵尸」按钮：战斗里点 = 场上所有活着的僵尸一起走 `Zombie.die(默认)` ——
##     不是 `queue_free()`，倒地动画 / 掉钱 / 波次里的血量统计 / 清场判定都照常；
##   · 「按名进关」通道：一个输入框（关卡注册名，即 `level` 表的 id，如
##     `pvz:adventure_01_01` / `pvz:minigame_01_bowling`，`pvz:` 前缀可省）+ 一个按钮，
##     按名字直接进那一关 —— 冒险关照当前进度算周目 / 重玩，迷你游戏照常写挑战记录。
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
## 「杀死僵尸」按钮与它下面那行状态（只显示本次结果，不随用户重刷）
var _kill_button: Button = null
var _kill_status: Label = null
## 「按名进关」的输入框 / 按钮 / 状态行（只用来判空，不随用户重刷）
var _jump_edit: LineEdit = null
var _jump_button: Button = null
var _jump_status: Label = null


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
	var row := page.add_row("创造模式")
	_creator_check = UiStyle.make_check_box("")
	_creator_check.button_pressed = _is_creator_mode()
	_creator_check.toggled.connect(_on_creator_mode_toggled)
	row.add_control(_creator_check)

	var pass_row := page.add_row("直接过关")
	_pass_button = UiStyle.make_button("过关")
	_pass_button.tooltip_text = "调试：把眼前这一关直接过掉"
	_pass_button.pressed.connect(_on_pass_pressed)
	pass_row.add_control(_pass_button)
	_pass_status = page.add_hint("")
	_refresh_pass_status()

	var kill_row := page.add_row("杀死僵尸")
	_kill_button = UiStyle.make_button("全部杀死")
	_kill_button.tooltip_text = "调试：场上活着的僵尸一起走默认倒地流程（动画 / 掉钱照常）"
	_kill_button.pressed.connect(_on_kill_pressed)
	kill_row.add_control(_kill_button)
	_kill_status = page.add_hint("战斗中点击：场上僵尸全部走默认倒地流程（动画 / 掉钱照常）。")

	var jump_row := page.add_row("按名进关")
	_jump_edit = UiStyle.make_line_edit("", "pvz:adventure_01_01")
	_jump_edit.custom_minimum_size = Vector2(210.0, 0.0)
	_jump_edit.text_submitted.connect(_on_jump_submitted)
	jump_row.add_control(_jump_edit)
	_jump_button = UiStyle.make_button("进入")
	_jump_button.tooltip_text = "调试：按关卡注册名（level 表 id）直接进关"
	_jump_button.pressed.connect(_on_jump_pressed)
	jump_row.add_control(_jump_button)
	_jump_status = page.add_hint("")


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


#region 杀死僵尸
## 点「全部杀死」：场上活着的僵尸逐只走 `die(DeathMethods.DEFAULT)`
##
## 走默认死亡方法是这条按钮的全部意义：`Entity.die()` 只挑死亡方法，收场仍是
## `Zombie._play_default_death()`（倒地 → 停尸 → 淡出 → `queue_free`），
## 顺带照常发 `zombie_died`（掉落 / 掉钱 / 本波血量统计）与清场判定；
## 直接 `queue_free()` 会把动画、掉钱、波次血量全跳过。
##
## 已经死过（倒地 / 被吞 / 烧死中）的不重复 `die()`：`is_alive()` 已经把这些挡掉。
## 不在战斗里点只改状态行，什么都不做。
func _on_kill_pressed() -> void:
	var host := _find_battle_host()
	if host == null or not host.has_method("get_battle_manager"):
		_set_kill_status("不在战斗里：没有僵尸可杀。")
		return
	var manager := host.call("get_battle_manager") as BattleManager
	if manager == null:
		_set_kill_status("战斗管理器还没建好，进关后再点。")
		Log.warn("[%s] 杀死僵尸：战斗管理器取不到" % id)
		return
	var killed := 0
	for zombie: Zombie in manager.get_zombies():
		if zombie == null or not is_instance_valid(zombie) or not zombie.is_alive():
			continue
		## 被推车碾的已经在演自己的收场（翻滚完自己 `die(CRUSH)`），别再插一脚
		if zombie.is_mowed():
			continue
		zombie.die(DeathMethods.DEFAULT)
		killed += 1
	if killed <= 0:
		_set_kill_status("场上没有存活的僵尸。")
		Log.info("[%s] 调试：杀死僵尸 —— 场上没有存活的僵尸" % id)
		return
	_set_kill_status("已让 %d 只僵尸走默认倒地流程（动画 / 掉钱 / 清场照常）。" % killed)
	Log.info("[%s] 调试：杀死场上所有僵尸（%d 只，死亡方法 = %s）"
		% [id, killed, String(DeathMethods.DEFAULT)])


func _set_kill_status(text: String) -> void:
	if _kill_status != null and is_instance_valid(_kill_status):
		_kill_status.text = text
#endregion


#region 按名进关
## 点「进入」/ 在输入框里回车：注册名 → 进关参数 → `BattleLauncher`
##
## 只认 `level` 表里登记过的名字（`BattleLevels.find_definition`）：
##   · 冒险关（`adventure_level > 0`）走 `AdventureProgress.build_entry()`，
##     周目 / 重玩 / 波数 / 首波与主菜单进关完全同一份口径；
##   · 迷你游戏必须已经在挑战表里挂了号（`ChallengeProgress.IMPLEMENTED_LEVELS`）——
##     没挂号的关打赢了也无处写记录，这里直接拒掉，别让它进到一半结算不了。
## 名字对不上 / 缺用户只改状态行，不切场景。
func _on_jump_pressed() -> void:
	if _jump_edit == null or not is_instance_valid(_jump_edit):
		return
	var text := _jump_edit.text.strip_edges()
	if text.is_empty():
		_set_jump_status("先填一个关卡注册名，如 pvz:adventure_01_01。")
		return
	var level_id := _normalize_level_id(text)
	if UserManager.get_current_profile() == null:
		_set_jump_status("没有当前用户：先在主菜单选 / 新建一个用户。")
		return
	var entry := _build_jump_entry(level_id)
	if entry.is_empty():
		return
	## 先过一遍参数校验：战斗里跳关要先拆掉旧战斗，参数不对就别拆
	if not BattleLauncher.prepare(entry):
		_set_jump_status("「%s」的进关参数校验没过，详见日志。" % String(level_id))
		return
	_stop_battle_if_any()
	## 面板是常驻层，不关就会盖在新进的那一关上
	SettingsPanel.close()
	_set_jump_status("正在进入「%s」（%s）…"
		% [String(entry.get("display_name", "")), String(level_id)])
	if not BattleLauncher.enter(entry):
		_set_jump_status("「%s」进关失败，详见日志。" % String(level_id))


func _on_jump_submitted(_text: String) -> void:
	_on_jump_pressed()


## 输入 → `level` 表 key：去空白，缺命名空间的补 `pvz:`
## （`adventure_01_01` → `pvz:adventure_01_01`；带冒号的原样用，模组命名空间也照此写）
func _normalize_level_id(text: String) -> StringName:
	var key := text.strip_edges()
	if key.is_empty() or key.contains(":"):
		return StringName(key)
	return StringName("%s:%s" % [BattleLevels.ID_NAMESPACE, key])


## 注册名 → 进关参数；没登记 / 没接挑战表都返回空（状态行已写原因）
func _build_jump_entry(level_id: StringName) -> Dictionary:
	var definition := BattleLevels.find_definition(ModLoader.registries, level_id)
	if definition.is_empty():
		_set_jump_status("「%s」不在 level 表里（已登记 %d 个，完整名单见日志）。"
			% [String(level_id), BattleLevels.get_registered_ids(ModLoader.registries).size()])
		_log_registered_levels()
		return {}
	var adventure_level := int(definition.get("adventure_level", 0))
	if adventure_level > 0:
		var adventure_entry := AdventureProgress.build_entry(adventure_level)
		if adventure_entry.is_empty():
			_set_jump_status("「%s」的冒险进关参数拼不出来，详见日志。" % String(level_id))
		return adventure_entry
	var challenge_index := _find_challenge_index(level_id)
	if challenge_index < 0:
		_set_jump_status("「%s」还没接挑战表（选关界面也进不去），调试不放行。"
			% String(level_id))
		return {}
	var challenge_entry := ChallengeProgress.build_entry(challenge_index, level_id)
	if challenge_entry.is_empty():
		_set_jump_status("「%s」的挑战进关参数拼不出来，详见日志。" % String(level_id))
	return challenge_entry


## 关卡 id → 挑战表下标（没挂到 `ChallengeProgress.IMPLEMENTED_LEVELS` 的返回 -1）
func _find_challenge_index(level_id: StringName) -> int:
	for index: Variant in ChallengeProgress.IMPLEMENTED_LEVELS:
		if StringName(ChallengeProgress.IMPLEMENTED_LEVELS[index]) == level_id:
			return int(index)
	return -1


## 在战斗里跳关：先走战斗自己的收尾（停流程 / 停管理器 / 解除暂停 / 发退出事件），
## 免得上一场的暂停状态和流程带进新关。场景切换本身仍由 `BattleLauncher` 发起。
func _stop_battle_if_any() -> void:
	var host := _find_battle_host()
	if host == null or not host.has_method("_stop_battle"):
		return
	if not bool(host.call("_stop_battle")):
		Log.warn("[%s] 按名进关：上一场战斗已在收尾，直接交给场景切换" % id)


## 名单只在名字对不上时打一次，方便照着抄一个能用的 id
func _log_registered_levels() -> void:
	var names := PackedStringArray()
	for level_id: StringName in BattleLevels.get_registered_ids(ModLoader.registries):
		names.append(String(level_id))
	Log.info("[%s] 已登记关卡（%d）：%s" % [id, names.size(), "、".join(names)])


func _set_jump_status(text: String) -> void:
	if _jump_status != null and is_instance_valid(_jump_status):
		_jump_status.text = text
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
