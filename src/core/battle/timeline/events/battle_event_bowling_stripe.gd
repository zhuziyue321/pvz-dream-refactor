class_name BattleEventBowlingStripe
extends BattleTimelineEvent
## 坚果保龄球红线：显示 / 隐藏草坪上那条发射区红线（只影响视觉，不参与判定）。
##
## 首周目 1-5 的流程是「戴夫说到保龄球时显示」；重打 / 迷你游戏一进关就有。
## 关卡脚本用 `bowling_stripe()` 兜底，防止戴夫那段被跳过时红线一直藏着。

var visible := true


func run(host: Node) -> void:
	if host != null and host.has_method("show_bowling_stripe"):
		host.show_bowling_stripe(visible)
	await wait_seconds(host, 0.0)
