class_name BattleEventArrow
extends BattleTimelineEvent
## 教程箭头：指向卡槽里的某张卡 / 场上一颗阳光 / 卡槽右边的铲子 / 一块能种的草地 /
## 草坪上第一株植物 / 收起。
##
## 只发指令，不自己找节点 —— 目标解析与每帧跟随都在 `battle_screen.point_tutorial_arrow()`，
## 关卡脚本只写「指哪」。

enum Target { NONE, CARD, SUN, SHOVEL, LAWN, PLANT }

## 指向目标
var target: Target = Target.NONE
## CARD 目标要指的植物 id（如 `pvz:peashooter`）
var plant_id: StringName = &""


func run(host: Node) -> void:
	if host != null and host.has_method("point_tutorial_arrow"):
		host.point_tutorial_arrow(int(target), plant_id)
	await wait_seconds(host, 0.0)
