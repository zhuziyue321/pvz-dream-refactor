class_name BattleEventChooseCard
extends BattleTimelineEvent
## 选卡：`SeedChooserScreen` 未移植，宿主直接放行、不弹自造面板。
##
## 与 Dream 一样，能不能选卡不在这里判：不能选卡的关卡（传送带 / 预选卡填满）
## 由关卡参数 `BattleLevel.can_choose_cards = false` 在 `run_flow()` 里整步跳过。
## 这样事件本身只做一件事——等人，参数不会堆进来。

func run(host: Node) -> void:
	if not host.has_method("begin_choose_card"):
		Log.error("战斗流程事件：宿主没有 begin_choose_card()，选卡步骤被跳过")
		return
	await host.begin_choose_card()
