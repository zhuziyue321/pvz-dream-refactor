class_name BattleEventInitLawnMover
extends BattleTimelineEvent
## 初始化小推车（原版 1-1 开局从左侧把推车开进来）。
##
## 不阻塞流程：推车自己滚进来，流程接着走「准备…安放…植物」/ 教程（Dream 同口径）。
## 续玩快照把 [member instant] 置 true，车直接落位，不重播 1 秒入场。

var instant: bool = false


func run(host: Node) -> void:
	if host != null and host.has_method("play_lawn_mover_intro"):
		host.play_lawn_mover_intro(instant)
	await wait_seconds(host, 0.0)
