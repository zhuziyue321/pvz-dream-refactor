class_name BattleEventSetBackground
extends BattleTimelineEvent
## 换成本关的底图（原版首周目前四关共用 `IMAGE_BACKGROUND1UNSODDED` 未铺草皮版）。
##
## 与可玩行 / 草皮层分开列，是因为三者各自可省：有的关只换行、有的关只换底图。
## 二周目起宿主整份忽略（二周目不换底图）。

## 底图路径（`res://` 绝对路径，走 `AssetRegistry`）
var path: String = ""


func run(host: Node) -> void:
	if host != null and host.has_method("set_unsodded_background"):
		host.set_unsodded_background(path)
	await wait_seconds(host, 0.0)
