class_name BattleEventStartBattle
extends BattleTimelineEvent
## 开战：把 `battle_flow` 表里的战斗段跑起来，直到分出胜负。
##
## 与 Dream `LevelTimelineEventStartBattle` 的分工一致：
##   · 本事件只负责「把这一段打完」；
##   · 波数 / 首波 / 出怪节奏归 `BattleFlow`（由关卡参数灌进去）；
##   · 胜负只落状态，不结算 —— 结算由流程末尾的 `gain` 事件做。
##
## 三个参数是关卡脚本 `start_battle()` 的**可选覆盖**（不传就用 `_init()` 的字段）：
## 开打前一刻才应用，`BattleFlow` 会重新 `setup()`、出怪计划重生成，所以预览过场用的
## 仍是 `_init()` 那一份、战斗段用覆盖后的这一份。

## 首周目波数；-1 = 用 `BattleLevel.wave_count`
var wave_count := -1
## 本关允许出怪；空 = 用 `BattleLevel.allowed_zombies`
var allowed_zombies: Array[StringName] = []


func run(host: Node) -> void:
	if not host.has_method("get_battle_flow"):
		Log.error("战斗流程事件：宿主没有 get_battle_flow()，开战步骤被跳过")
		return
	if host.has_method("is_flow_cancelled") and bool(host.is_flow_cancelled()):
		return
	var flow: BattleFlow = host.get_battle_flow()
	if flow == null:
		Log.error("战斗流程事件：宿主没有可用的 BattleFlow，开战步骤被跳过")
		return

	## 覆盖在开打前一刻应用（重新配流程 / 重生成出怪计划），Late 到 `start_battle()` 之后就不生效了
	if (wave_count > 0 or not allowed_zombies.is_empty()) \
			and host.has_method("apply_battle_overrides"):
		host.apply_battle_overrides(wave_count, allowed_zombies)

	flow.start_battle()

	## 僵王战：本关不自然出怪，boss 由开战这一刻登场（原版 `boss_spawn_wave = 0`）
	if host.has_method("spawn_final_boss"):
		host.spawn_final_boss()

	## 生存：一关多阶，每阶清完先等宿主演「更多僵尸即将到来 + 重选卡」，再进下一阶。
	## 这一步夹在同一个循环里，所以草坪 / 阳光 / 小推车的状态天然不断（不重进场景）。
	var survival := flow as BattleFlowSurvival
	var in_interlude := false

	## 每帧推进一步；倒计时归流程，事件只负责「什么时候算打完」
	while flow.is_running():
		await host.get_tree().process_frame
		if not is_instance_valid(host) or not host.is_inside_tree():
			return
		if host.has_method("is_flow_cancelled") and bool(host.is_flow_cancelled()):
			return
		## 暂停面板打开时整棵树暂停（原版 `Board::Update()` 也停），波长 / 大波预告都该冻住
		if host.get_tree().paused:
			continue
		if survival != null and survival.is_waiting_next_stage():
			if not in_interlude:
				in_interlude = true
				if host.has_method("run_survival_stage_interlude"):
					await host.run_survival_stage_interlude(survival)
				else:
					Log.error("战斗流程事件：宿主没有 run_survival_stage_interlude()，直接进下一阶")
				if not is_instance_valid(host) or not host.is_inside_tree():
					return
				if host.has_method("is_flow_cancelled") and bool(host.is_flow_cancelled()):
					return
				survival.start_next_stage()
				in_interlude = false
			continue
		flow.advance(host.get_process_delta_time())
