class_name BattleEventDaveDialog
extends BattleTimelineEvent
## 关卡戴夫对话：把一段台词交给宿主播完（角色出场 → 逐句等点击 → 离场）。
##
## 台词内容属于关卡，事件只负责搬运：`lines` 每项 `{"text": String, "event": StringName}`，
## `event` 非空时宿主在念到那句时按事件名处理（1-5：显示保龄球红线）。

## 台词数组（由关卡脚本构造，见 `BattleLevel.dave_dialog()`）
var lines: Array = []


func run(host: Node) -> void:
	if host != null and host.has_method("play_dave_dialog"):
		await host.play_dave_dialog(lines)
