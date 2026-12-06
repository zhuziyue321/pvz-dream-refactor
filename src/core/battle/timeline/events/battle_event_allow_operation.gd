class_name BattleEventAllowOperation
extends BattleTimelineEvent
## 放开玩家操作：可以点卡 / 种植 / 收阳光，但**还没开战**（不出怪、不掉天降阳光）。
##
## 教程关靠这一步把「先动手」排在「开打」之前；本体不认识「教程」，只认这一条指令。
## 1-5 首周目铲子教学期间只放开手、不放卡槽：`show_seed_bank = false`（原版教学期间
## 传送带整条藏在上方，铲子单独画）。

## 是否同时把卡槽栏放下来（默认 true；1-5 铲子教学传 false）
var show_seed_bank := true


func run(host: Node) -> void:
	if host != null and host.has_method("set_operation_allowed"):
		host.set_operation_allowed(true, show_seed_bank)
	await wait_seconds(host, 0.0)
