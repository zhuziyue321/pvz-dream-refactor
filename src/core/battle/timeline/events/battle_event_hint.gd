class_name BattleEventHint
extends BattleTimelineEvent
## 教程提示条：把一句话写进战斗场景底部的提示条（原版 `MessageWidget` 的 TUTORIAL 档）。
##
## 传空串 = 收起提示条（见 `battle_screen.show_tutorial_hint()`）；本事件只管显示，
## 等多久 / 说什么由关卡脚本的 `run_flow()` 排。

## 要显示的台词（空串 = 收起）
var text: String = ""


func run(host: Node) -> void:
	if host != null and host.has_method("show_tutorial_hint"):
		host.show_tutorial_hint(text)
	await wait_seconds(host, 0.0)
