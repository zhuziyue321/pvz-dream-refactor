class_name BattleEventRollSod
extends BattleTimelineEvent
## 铺草皮：原版首周目 1-1 在**镜头归位之后**才把草皮从左往右滚开。
##
## 原版 `CutScene::Update()`：`TimePanLeftEnd = TimeRollSodStart = 6000`，
## 草皮卷 + 撒泥 + digger 音跑 `TimeRollSodStart..End`（6000~8000ms）；
## 本作把这一拍做成独立事件，由 1-1 的 `run_flow()` 排在「展示僵尸 → 相机归位」之后。
##
## 没有草皮层的关（非 1-1 首周目）宿主直接返回，不占时间。
## 续玩快照把 [member instant] 置 true，草皮直接铺满，不重播 2 秒滚动。

var instant: bool = false


func run(host: Node) -> void:
	if host != null and host.has_method("play_sod_reveal"):
		await host.play_sod_reveal(instant)
	else:
		await wait_seconds(host, 0.0)
