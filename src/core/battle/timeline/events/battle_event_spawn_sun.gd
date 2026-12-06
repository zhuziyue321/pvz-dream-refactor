class_name BattleEventSpawnSun
extends BattleTimelineEvent
## 教程专属：单独掉一颗阳光给玩家收（不是天降阳光的节拍器）。
##
## 原版 1-1 教学里戴夫说「收集阳光」时当场掉一颗，与 `SkySunSpawner` 的常规节拍无关。
## 这里复用同一套阳光实体与入账链路，只是把「什么时候掉、掉在哪」交给关卡脚本。

## 落点（原版 800x600 板坐标；缺省落在中间偏上，箭头好指）
var position: Vector2 = Vector2(360.0, 210.0)
## 面值（原版 COIN_SUN = 25）
var value: int = 25


func run(host: Node) -> void:
	if host != null and host.has_method("spawn_tutorial_sun"):
		host.spawn_tutorial_sun(position, value)
	await wait_seconds(host, 0.0)
