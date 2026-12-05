extends Control
## 战斗场景：进关后的表现层宿主。
##
## 职责只有三件（**战斗实体不在这里**）：
##   1. 按进关参数装配底图（`battle_scene` 表的 `background_path` / `color_tint`）；
##   2. 给关卡流程提供原子能力（卡槽 / 选卡面板 / 提示 / 结算 / 战斗段执行器），
##      再用 `BattleTimelineRunner` 跑 `BattleLevel.run_flow()`（流程写在关卡脚本里）；
##   3. 用 HUD 把阶段 / 波次 / 倒计时摆出来，退出时存续玩快照。
##
## 植物种植 / 僵尸 / 出怪系统接上后：底图之上加一块「战场层」，订阅
## `BattleFlow.wave_started` 生成僵尸、清场后调 `notify_battle_cleared()`，
## 种植时调 `_seed_bank.try_use()`；本脚本的流程驱动与 HUD 不用改。
##
## 进关链路：主菜单冒险过场 → `BattleLauncher.enter(entry)` → 本场景 `_ready()` 里 `take()`。
## 退出：ESC / 底部返回 → 进行中存续玩快照 → 回主菜单；胜利 / 失败由流程末尾的 `gain` 事件收尾。

## 回主菜单（与 `BattleLauncher.START_MENU_PATH` 同源）
const START_MENU_SCENE := "res://src/menus/start_menu/start_menu.tscn"
## 出战卡槽栏（`src/battle/card/seed_bank_ui.tscn`）
const SEED_BANK_UI_SCENE := "res://src/battle/card/seed_bank_ui.tscn"
## HUD 刷新间隔（秒）：波次倒计时每帧变，但没必要每帧重排 Label
const HUD_REFRESH_INTERVAL := 0.1
## 出错时停留多久再回主菜单（让玩家看到原因）
const ABORT_HOLD_TIME := 2.0
## 波次提示自动消失时长（秒）
const NOTICE_TIME := 2.5

## 选卡完成（流程事件 `BattleEventChooseCard` 等这个信号）
signal choose_card_confirmed

@onready var _background: TextureRect = $Background
@onready var _hud: Control = $Hud
@onready var _back_button: Button = $Hud/TopBar/BackButton
@onready var _title_label: Label = $Hud/TopBar/TitleLabel
@onready var _wave_label: Label = $Hud/TopBar/WaveLabel
@onready var _phase_label: Label = $Hud/PhaseLabel
@onready var _start_panel: PanelContainer = $Hud/StartPanel
@onready var _start_hint: Label = $Hud/StartPanel/VBox/StartHint
@onready var _start_button: Button = $Hud/StartPanel/VBox/StartButton
@onready var _result_panel: PanelContainer = $Hud/ResultPanel
@onready var _result_label: Label = $Hud/ResultPanel/VBox/ResultLabel
@onready var _result_button: Button = $Hud/ResultPanel/VBox/ResultButton

## 进关参数（`AdventureProgress.build_entry()` 的形状）
var _entry: Dictionary = {}
## 本关场景设置（地形 / 昼夜 / 底图）
var _scene_setting: BattleSceneSetting = null
## 本关定义（参数 + run_flow + 钩子）
var _level_def: BattleLevel = null
## 战斗段执行器（`battle_flow` 表里的流程实例）
var _flow: BattleFlow = null
## 出战卡槽的逻辑状态（阳光 / 冷却 / 拿起的是哪张）
var _seed_bank: SeedBank = null
## 出战卡槽栏（左上角）
var _seed_bank_ui: SeedBankWidget = null
## 流程驱动器
var _timeline: BattleTimelineRunner = null
## 是否已经开始切场景（防重复退出；流程协程据此自行退出）
var _leaving := false
## 是否已经结算过（`gain` 与驱动器兜底都调 `finish_level()`，这里保证只结算一次）
var _level_finished := false
## 选卡是否已完成（避免重复等 / 退出时重复发信号）
var _choose_card_done := false
## HUD 累计时间
var _hud_accum := 0.0
## 阶段提示剩余显示时间（0 = 常驻）
var _notice_left := 0.0
## 续玩快照（进关时读一次；`has_resume_snapshot()` 与开战事件共用）
var _resume_snapshot: Dictionary = {}
var _resume_snapshot_loaded := false


func _ready() -> void:
	_back_button.pressed.connect(_return_to_menu)
	_start_button.pressed.connect(_on_start_pressed)
	_result_button.pressed.connect(_return_to_menu)
	_start_panel.hide()
	_result_panel.hide()
	_phase_label.hide()

	_entry = BattleLauncher.take()
	if not _setup_level():
		return
	_create_seed_bank()
	if not _create_flow():
		return
	_refresh_hud()
	set_process(true)
	_run_level_flow()


func _process(delta: float) -> void:
	if _flow == null or _leaving:
		return
	_hud_accum += delta
	if _hud_accum >= HUD_REFRESH_INTERVAL:
		_hud_accum = 0.0
		_refresh_hud()
	if _notice_left > 0.0:
		_notice_left -= delta
		if _notice_left <= 0.0 and _flow.phase == BattleFlow.Phase.BATTLE:
			_phase_label.hide()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		accept_event()
		_return_to_menu()


#region 进关装配
## 校验进关参数并装配底图；失败时提示并回主菜单
func _setup_level() -> bool:
	if _entry.is_empty():
		_abort("没有进关参数\n请从主菜单的冒险木牌进入")
		return false
	_scene_setting = BattleScenes.find(ModLoader.registries, _entry["scene_id"])
	if _scene_setting == null:
		_abort("场景没有登记：%s" % String(_entry["scene_id"]))
		return false
	_level_def = BattleLevels.create(ModLoader.registries, _entry["level"])
	if _level_def == null:
		_abort("第 %d 关的定义取不到" % int(_entry["level"]))
		return false
	_apply_background()
	_title_label.text = _build_title()
	return true


## 底图：直接铺满视口、按原图比例居中（`background1.jpg` 是原版宽屏素材 1400x600，
## 在 1066x600 视口里上下各留一条暗边；格子坐标仍按原版 800x600 设计值计）
func _apply_background() -> void:
	var texture := AssetRegistry.get_texture(_scene_setting.background_path)
	if texture == null:
		Log.error("战斗场景：底图取不到（%s）" % _scene_setting.background_path)
		return
	_background.texture = texture
	_background.self_modulate = _scene_setting.color_tint


## 建出战卡槽：本关卡组（解锁进度 / 关卡固定卡组）+ 初始阳光 + 左上角卡槽栏
##
## 卡槽只做「显示 / 拿起 / 冷却」，种植由草坪层接（届时调 `SeedBank.try_use()`）。
func _create_seed_bank() -> void:
	var cards := _level_def.get_starting_cards(ModLoader.registries)
	if cards.is_empty():
		Log.error("战斗场景：本关没有可用卡片，卡槽不显示")
		return
	_seed_bank = SeedBank.new()
	if not _seed_bank.setup(cards, _level_def.starting_sun):
		_seed_bank = null
		return
	var instance := AssetRegistry.instantiate(SEED_BANK_UI_SCENE)
	_seed_bank_ui = instance as SeedBankWidget
	if _seed_bank_ui == null:
		Log.error("战斗场景：卡槽栏场景实例化失败（%s）" % SEED_BANK_UI_SCENE)
		if instance != null:
			instance.free()
		return
	_hud.add_child(_seed_bank_ui)
	_seed_bank_ui.setup(_seed_bank)
	_seed_bank_ui.packet_selected.connect(_on_packet_selected)
	_seed_bank_ui.packet_deselected.connect(_on_packet_deselected)
	_seed_bank_ui.packet_rejected.connect(_on_packet_rejected)
	# 原版卡槽钉在屏幕左上角，不随底图 letterbox 走
	_seed_bank_ui.position = Vector2.ZERO
	Log.info("战斗场景：卡槽就绪（%d 张卡 / 初始阳光 %d）"
		% [cards.size(), _seed_bank.sun])


## 造战斗段执行器并套参数；开打 / 恢复快照由流程事件决定，这里只准备实例
func _create_flow() -> bool:
	_flow = BattleFlows.create(ModLoader.registries, _entry["flow_id"])
	if _flow == null:
		_abort("战斗流程取不到：%s" % String(_entry["flow_id"]))
		return false
	_level_def.configure_flow(_flow, _scene_setting, int(_entry.get("round", 1)))
	_flow.phase_changed.connect(_on_phase_changed)
	_flow.wave_started.connect(_on_wave_started)
	_flow.all_waves_spawned.connect(_on_all_waves_spawned)
	_level_def.on_flow_started(_flow)
	return true


## 跑关卡流程（后台协程；`run_flow()` 自己 await 每一步，不阻塞 _ready）
func _run_level_flow() -> void:
	_timeline = BattleTimelineRunner.new()
	await _timeline.run(_level_def, self)
#endregion


#region 流程事件用的宿主能力（`BattleLevel` 与 `timeline/` 只认这几个方法）
## 当前战斗段执行器
func get_battle_flow() -> BattleFlow:
	return _flow


## 流程是否已被取消（退出关卡 / 切场景）；事件与关卡脚本在每个 await 后都该问一次
func is_flow_cancelled() -> bool:
	return _leaving


## 有没有这一关的续玩快照（读到缓存，不消费）
func has_resume_snapshot() -> bool:
	_ensure_resume_snapshot()
	return not _resume_snapshot.is_empty()


## 取续玩快照（开战事件用；同一份缓存，避免重复读盘）
func take_resume_snapshot() -> Dictionary:
	_ensure_resume_snapshot()
	return _resume_snapshot


## 展示僵尸：战斗实体未落地，先给提示（接实体后在这里生成预览僵尸 + 拉相机）
func show_zombie_preview(_zombie_ids: Array[StringName]) -> void:
	_show_notice("准备中……")


## 选卡：显示面板并等玩家点「开始战斗」；退出关卡时由 `_return_to_menu()` 放行
func begin_choose_card() -> void:
	if _choose_card_done or _leaving:
		return
	_show_start_panel()
	await choose_card_confirmed
	_choose_card_done = true
	_start_panel.hide()


## 本关是否已经失败（结算事件据此跳过胜利收尾）
func is_level_failed() -> bool:
	return _flow != null and _flow.phase == BattleFlow.Phase.LOSE


## 收尾：通关推进 / 失败清快照 / 弹结算面板（流程的 `gain` 与驱动器都会调，幂等）
func finish_level() -> void:
	if _level_finished or _flow == null:
		return
	_level_finished = true
	_start_panel.hide()
	_phase_label.hide()
	if _flow.phase == BattleFlow.Phase.WIN:
		_level_def.on_level_won(_flow)
		var result := AdventureProgress.complete_level(int(_entry.get("level", 0)), 0)
		if bool(result.get("ok", false)):
			_show_result(_build_win_text(result))
		else:
			_show_result("通关结算失败\n详见日志")
	else:
		_level_def.on_level_lost(_flow)
		AdventureProgress.clear_battle_snapshot()
		_show_result("僵尸吃掉了你的脑子……")


func _ensure_resume_snapshot() -> void:
	if _resume_snapshot_loaded:
		return
	_resume_snapshot_loaded = true
	_resume_snapshot = AdventureProgress.load_battle_snapshot(int(_entry.get("level", 0)))
#endregion


#region 流程回调
func _on_phase_changed(phase: int, _previous: int) -> void:
	match phase:
		BattleFlow.Phase.BATTLE:
			_start_panel.hide()
			_show_notice("第一波僵尸即将到来", NOTICE_TIME)
		BattleFlow.Phase.WIN, BattleFlow.Phase.LOSE:
			_start_panel.hide()
			_phase_label.hide()


func _on_wave_started(wave: int, total: int, is_flag: bool) -> void:
	if is_flag:
		_show_notice("一大波僵尸正在接近！", NOTICE_TIME)
	else:
		_show_notice("第 %d 波 / 共 %d 波" % [wave, total], NOTICE_TIME)


## 最后一波已经发完：目前没有僵尸实体，清场信号不会来，先给个说明
func _on_all_waves_spawned() -> void:
	_show_notice("最后一波已出现\n（战斗实体尚未实现，按 ESC 返回）", 0.0)


## 拿起一张卡：左上角卡槽已高亮；种植系统接入前只给提示，再点一次放下
func _on_packet_selected(index: int, card: CardDef) -> void:
	if card == null:
		return
	_show_notice(("已拿起：%s（%d 阳光）\n再点一次放下 · 种植系统尚未接入"
		% [card.display_name, card.sun_cost]), 0.0)


func _on_packet_deselected() -> void:
	_phase_label.hide()
	_notice_left = 0.0


## 点了现在不能用的卡：冷却中 / 阳光不足
func _on_packet_rejected(_index: int, reason: String) -> void:
	_show_notice(reason, NOTICE_TIME)


func _on_start_pressed() -> void:
	if _choose_card_done or _leaving:
		return
	_start_panel.hide()
	choose_card_confirmed.emit()
#endregion


#region HUD
func _refresh_hud() -> void:
	if _flow == null:
		return
	_wave_label.text = "波次 %d / %d" % [_flow.wave, _flow.wave_count]
	if _flow.phase == BattleFlow.Phase.BATTLE and not _flow.all_waves_are_spawned:
		_wave_label.text += "    下一波 %d 秒" % int(ceil(_flow.get_countdown()))
	_title_label.text = _build_title()


func _build_title() -> String:
	var scene_name := _scene_setting.display_name if _scene_setting != null else String(_entry.get("scene_id", ""))
	var text := "%s · %s" % [String(_entry.get("display_name", "关卡")), scene_name]
	var round_index := int(_entry.get("round", 1))
	if round_index > 1:
		text += " · 第 %d 周目" % round_index
	return text


## 常驻（seconds = 0）或限时显示一条阶段提示
func _show_notice(text: String, seconds: float = 0.0) -> void:
	_phase_label.text = text
	_phase_label.show()
	_notice_left = seconds


## 选卡：没有选卡界面（见 `docs/模块/卡槽.md` 的裁剪），卡槽已按解锁进度填好
func _show_start_panel() -> void:
	if _seed_bank != null:
		_start_hint.text = ("本关卡组已就绪（%d 张卡 / 初始阳光 %d）\n点下方按钮进入战斗"
			% [_seed_bank.get_count(), _seed_bank.sun])
	else:
		_start_hint.text = "本关没有可用卡片\n点下方按钮直接进入战斗"
	_start_panel.show()
	_start_button.grab_focus()


func _show_result(text: String) -> void:
	_result_label.text = text
	_result_panel.show()
	_result_button.grab_focus()


func _build_win_text(result: Dictionary) -> String:
	var lines: Array[String] = ["关卡完成！"]
	var next_level := int(result.get("next_level", 0))
	if bool(result.get("finished_round", false)):
		lines.append("通关冒险模式，进入下一周目（%d-1）" % next_level)
	else:
		lines.append("下一关：%d-%d" % [floori(float(next_level - 1) / 10.0) + 1,
			(next_level - 1) % 10 + 1])
	var unlocked: Array = result.get("unlocked", [])
	for item: Variant in unlocked:
		lines.append("解锁：%s" % _unlock_display_name(String(item)))
	return "\n".join(lines)


func _unlock_display_name(item_id: String) -> String:
	match item_id:
		"minigames":
			return "迷你游戏"
		"puzzle":
			return "解谜模式"
		"survival_mode":
			return "生存模式"
		_:
			return item_id
#endregion


#region 退出
## 回主菜单：战斗还在进行就存一份续玩快照（原版「退出关卡」的存档点）
func _return_to_menu() -> void:
	if _leaving:
		return
	_leaving = true
	## 流程可能还挂在选卡事件上：先放行，让协程醒来自行退出（否则会永远等下去）
	if not _choose_card_done:
		choose_card_confirmed.emit()
	if _timeline != null:
		_timeline.stop()
	if _flow != null and _flow.is_running():
		if AdventureProgress.save_battle_snapshot(_flow):
			Log.info("战斗场景：已保存续玩快照（第 %d 关 / 波 %d / 阶段 %d）"
				% [int(_entry["level"]), _flow.wave, int(_flow.phase)])
	BattleLauncher.leave_to_start_menu()


## 进关参数 / 资源有问题：提示一下再回主菜单，不留死在战斗场景里
func _abort(message: String) -> void:
	Log.error("战斗场景：%s" % message.replace("\n", " "))
	_leaving = true
	if _timeline != null:
		_timeline.stop()
	_phase_label.text = message
	_phase_label.show()
	_back_button.disabled = true
	set_process(false)
	await get_tree().create_timer(ABORT_HOLD_TIME).timeout
	GlobalUtils.change_scene(START_MENU_SCENE)
#endregion
