class_name BattleEventSpawnPlant
extends BattleTimelineEvent
## 开局直接摆植物（原版 `Board::NewPlant()`）：不花阳光、不经过卡槽。
##
## 目前只有 1-5 用：铲子教学要玩家把那 3 株豌豆射手挖光，所以它们得在教程之前就站在草坪上。
## 事件只带「摆哪几格」，建植物 / 占格 / 入树都归 `BattleManager.spawn_plant_at()`。

## 植物 id（`plant` 表，如 `pvz:peashooter`）
var plant_id: StringName = &""
## 格子列表（`Vector2i(x = 列, y = 行)`，与 `BattleMap.get_cell_at()` 同序）
var cells: Array[Vector2i] = []


func run(host: Node) -> void:
	if host != null and host.has_method("spawn_system_plants"):
		host.spawn_system_plants(plant_id, cells)
	await wait_seconds(host, 0.0)
