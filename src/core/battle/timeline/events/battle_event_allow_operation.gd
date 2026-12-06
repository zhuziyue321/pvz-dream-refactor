class_name BattleEventAllowOperation
extends BattleTimelineEvent
## 放开玩家操作：可以点卡 / 种植 / 收阳光，但**还没开战**（不出怪、不掉天降阳光）。
##
## 教程关靠这一步把「先动手」排在「开打」之前；本体不认识「教程」，只认这一条指令。


func run(host: Node) -> void:
	if host != null and host.has_method("set_operation_allowed"):
		host.set_operation_allowed(true)
	await wait_seconds(host, 0.0)
