class_name BattleEventStartConveyor
extends BattleTimelineEvent
## 传送带开始滚动（原版 `mConveyorBeltCounter` 从这里起算：卡片滑到卡位 + 定时补新卡）。
##
## 装配出来时皮带是停着的（`SeedBank.conveyor_paused = true`）：过场 / 教程期间不掉卡，
## 玩家也拿不到卡。排在小推车之后、`start_battle()` 之前那一拍。

const HOST_METHOD := &"start_conveyor"

func run(host: Node) -> void:
	if host == null:
		return
	if host.has_method(HOST_METHOD):
		host.call(HOST_METHOD)
	else:
		Log.warn("传送带开始滚动：宿主没有 %s()，皮带不会动" % HOST_METHOD)
	await wait_seconds(host, 0.0)
