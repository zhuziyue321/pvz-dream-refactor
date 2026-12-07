class_name BattleEventIZombieBattle
extends BattleTimelineEvent
## 我是僵尸：整段交给宿主（`battle_screen.run_izombie_battle()`）。
##
## 与 `BattleEventPotBattle` 同一分工：本事件只做「调宿主 + 等它结束」，
## 脑子 / 植物盘 / 胜负判定 / 无尽轮次都在宿主与 `IzombieDirector` 里。

## 无尽模式：吃完 5 颗脑子清场重摆，不判胜
var endless := false


func run(host: Node) -> void:
	if not host.has_method("run_izombie_battle"):
		Log.error("战斗流程事件：宿主没有 run_izombie_battle()，我是僵尸步骤被跳过")
		return
	if host.has_method("is_flow_cancelled") and bool(host.is_flow_cancelled()):
		return
	await host.run_izombie_battle(endless)
