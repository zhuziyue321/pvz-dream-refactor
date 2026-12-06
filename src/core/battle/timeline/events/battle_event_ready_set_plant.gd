class_name BattleEventReadySetPlant
extends BattleTimelineEvent
## 「准备…安放…植物」（原版 `REANIM_READYSETPLANT` / `CutScene::Update()` 的 `aTimeReadySetPlant`）。
##
## 默认排在「小推车入场」与「开战」之间；播不播由 `BattleLevel.can_play_ready_set_plant()` 决定
## （首周目 1-1 / 1-2 与不选卡的特殊模式不播，见 `docs/模块/战斗.md` §4.1）。
## 表现由宿主实现（本事件不认识动画节点）。


func run(host: Node) -> void:
	if host != null and host.has_method("play_ready_set_plant"):
		await host.play_ready_set_plant()
	else:
		await wait_seconds(host, 0.0)
