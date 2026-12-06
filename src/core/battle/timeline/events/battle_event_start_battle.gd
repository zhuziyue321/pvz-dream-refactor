class_name BattleEventStartBattle
extends BattleTimelineEvent
## 开战：把 `battle_flow` 表里的战斗段跑起来，直到分出胜负。
##
## 与 Dream `LevelTimelineEventStartBattle` 的分工一致：
##   · 本事件只负责「把这一段打完」；
##   · 波数 / 首波 / 出怪节奏归 `BattleFlow`（由关卡参数 `configure_flow()` 灌进去）；
##   · 胜负只落状态，不结算 —— 结算由流程末尾的 `gain` 事件做。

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

	flow.start_battle()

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
		flow.advance(host.get_process_delta_time())
