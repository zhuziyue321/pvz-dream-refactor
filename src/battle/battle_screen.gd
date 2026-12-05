extends Control
## 战斗场景：进关后的表现层宿主。
##
## 职责只有三件（**战斗实体不在这里**）：
##   1. 按进关参数装配底图（`battle_scene` 表的 `background_path` / `color_tint`）；
##   2. 造一份 `BattleFlow`，把 `BattleLevel.configure_flow()` 的参数套进去，每帧推进；
##   3. 用 HUD 把阶段 / 波次 / 倒计时摆出来，退出时存续玩快照。
##
## 植物 / 僵尸 / 卡片 / 出怪系统接上后：底图之上加一块「战场层」，订阅
## `BattleFlow.wave_started` 生成僵尸、清场后调 `notify_battle_cleared()`，
## 本脚本的阶段机与 HUD 不用改。
##
## 进关链路：主菜单冒险过场 → `BattleLauncher.enter(entry)` → 本场景 `_ready()` 里 `take()`。
## 退出：ESC / 左上返回 → 进行中存续玩快照 → 回主菜单；胜利 / 失败由流程信号结算。

## 回主菜单（与 `BattleLauncher.START_MENU_PATH` 同源）
const START_MENU_SCENE := "res://src/menus/start_menu/start_menu.tscn"
## HUD 刷新间隔（秒）：波次倒计时每帧变，但没必要每帧重排 Label
const HUD_REFRESH_INTERVAL := 0.1
## 出错时停留多久再回主菜单（让玩家看到原因）
const ABORT_HOLD_TIME := 2.0
## 波次提示自动消失时长（秒）
const NOTICE_TIME := 2.5

@onready var _background: TextureRect = $Background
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
## 本关定义（脚本给的流程参数与钩子）
var _level_def: BattleLevel = null
## 战斗流程实例
var _flow: BattleFlow = null
## 是否已经开始切场景（防重复退出）
var _leaving := false
## HUD 累计时间
var _hud_accum := 0.0
## 阶段提示剩余显示时间（0 = 常驻）
var _notice_left := 0.0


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
	if not _start_flow():
		return
	_refresh_hud()
	set_process(true)


func _process(delta: float) -> void:
	if _flow == null or _leaving:
		return
	_flow.advance(delta)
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


## 底图：直接铺满视口、按原图比例居中（原版 800x600 底图在 1066 宽下左右各留 133 的暗边，
## 等有 16:9 扩图或相机层再满幅；格子坐标一律按原版 800x600 计）
func _apply_background() -> void:
	var texture := AssetRegistry.get_texture(_scene_setting.background_path)
	if texture == null:
		Log.error("战斗场景：底图取不到（%s）" % _scene_setting.background_path)
		return
	_background.texture = texture
	_background.self_modulate = _scene_setting.color_tint


## 造流程并套参数；有续玩快照就恢复，否则从入场开始
func _start_flow() -> bool:
	_flow = BattleFlows.create(ModLoader.registries, _entry["flow_id"])
	if _flow == null:
		_abort("战斗流程取不到：%s" % String(_entry["flow_id"]))
		return false
	_level_def.configure_flow(_flow, _scene_setting, int(_entry.get("round", 1)))
	_flow.phase_changed.connect(_on_phase_changed)
	_flow.wave_started.connect(_on_wave_started)
	_flow.all_waves_spawned.connect(_on_all_waves_spawned)
	_flow.finished.connect(_on_flow_finished)
	_level_def.on_flow_started(_flow)

	var resumed := false
	var snapshot := AdventureProgress.load_battle_snapshot(int(_entry["level"]))
	if not snapshot.is_empty():
		resumed = _flow.restore(snapshot)
		if resumed:
			Log.info("战斗场景：从续玩快照恢复（第 %d 关 / 波 %d / 阶段 %d）"
				% [int(_entry["level"]), _flow.wave, int(_flow.phase)])
	if not resumed:
		_flow.begin()
	return true
#endregion


#region 流程回调
func _on_phase_changed(phase: int, _previous: int) -> void:
	match phase:
		BattleFlow.Phase.INTRO:
			_show_notice("准备中……")
		BattleFlow.Phase.CHOOSE_CARDS:
			_show_start_panel()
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


func _on_flow_finished(won: bool) -> void:
	_phase_label.hide()
	if won:
		_level_def.on_level_won(_flow)
		var result := AdventureProgress.complete_level(int(_entry["level"]), 0)
		if bool(result.get("ok", false)):
			_show_result(_build_win_text(result))
		else:
			_show_result("通关结算失败\n详见日志")
	else:
		_level_def.on_level_lost(_flow)
		AdventureProgress.clear_battle_snapshot()
		_show_result("僵尸吃掉了你的脑子……")


func _on_start_pressed() -> void:
	if _flow == null:
		return
	_start_panel.hide()
	_flow.choose_cards_done()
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


## 没有卡片系统：入场结束先停在这里，让玩家点「开始战斗」（模拟原版选卡完成）
func _show_start_panel() -> void:
	_start_hint.text = "卡片系统尚未实现\n点下方按钮直接进入战斗"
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
	if _flow != null and _flow.is_running():
		if AdventureProgress.save_battle_snapshot(_flow):
			Log.info("战斗场景：已保存续玩快照（第 %d 关 / 波 %d / 阶段 %d）"
				% [int(_entry["level"]), _flow.wave, int(_flow.phase)])
	BattleLauncher.leave_to_start_menu()


## 进关参数 / 资源有问题：提示一下再回主菜单，不留死在战斗场景里
func _abort(message: String) -> void:
	Log.error("战斗场景：%s" % message.replace("\n", " "))
	_leaving = true
	_phase_label.text = message
	_phase_label.show()
	_back_button.disabled = true
	set_process(false)
	await get_tree().create_timer(ABORT_HOLD_TIME).timeout
	GlobalUtils.change_scene(START_MENU_SCENE)
#endregion
