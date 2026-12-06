class_name PlantBehaviorComponent
extends Node
## 植物行为组件基类：宿主 `Plant` + `PlantDef`，一株植物最多挂一个具体行为（射击 / 产阳光 / 爆炸 / 吞食）。
##
## 为什么是组件而不是子类（红线 6）：植物 = 本体（血量 / 位置 / 动画）+ 行为组件，
## 状态只存一份 —— 组件只推进「什么时候做什么」，动画与收场仍然走 `Plant` 的方法。
##
## 场上查询的口径与 `ZombieEatComponent` 一致：植物与僵尸都挂在战场层（`BattleMap.get_lawn()`）
## 下，组件只在自己宿主的**父节点**里找兄弟，不扫全场景、也不认识 `BattleManager`。
##
## 子类要做的事：`_process()` 里推进自己的节拍，用 `param()` 读数据表里的行为参数；
## 想打 / 产 / 炸时调用 `Plant` / `BulletRegistry` / `CoreEvents`，别自己改血量或队列释放。

## 原版逻辑帧率（100 tick/s）：数据表里的 `launch_rate` / `mStateCountdown` 都是这个口径
const TICKS_PER_SECOND := 100.0
## 原版一格的宽度（`BOARD_WIDTH` 前的格子口径；攻击框高度用格高 100）
const CELL_WIDTH := 80.0
const CELL_HEIGHT := 100.0
## 棋盘宽（原版 `BOARD_WIDTH` = 800）：默认攻击框一直延伸到棋盘右沿
const BOARD_WIDTH := 800.0

## 宿主植物（`setup()` 成功后才有）
var plant: Plant = null
## 植物定义（行为参数都从这里读）
var definition: PlantDef = null


## 绑定宿主；在 `add_child()` **之前**调（组件的 `_ready()` 要用参数）
func setup(host: Plant, def: PlantDef) -> void:
	plant = host
	definition = def


## 行为参数（没写用 [param fallback]）
func param(key: StringName, fallback: Variant = null) -> Variant:
	if definition == null:
		return fallback
	return definition.get_param(key, fallback)


## tick → 秒
static func ticks_to_seconds(ticks: float) -> float:
	return ticks / TICKS_PER_SECOND


## 本株还能不能干活（还活着、还没被释放）
func is_active() -> bool:
	return plant != null and is_instance_valid(plant) and plant.is_alive()


#region 场上查询
## 同层里还活着的僵尸（父节点里的兄弟）
func get_zombies() -> Array[Zombie]:
	var out: Array[Zombie] = []
	if plant == null or not is_instance_valid(plant):
		return out
	var parent := plant.get_parent()
	if parent == null:
		return out
	for child: Node in parent.get_children():
		var zombie := child as Zombie
		if zombie != null and zombie.is_alive():
			out.append(zombie)
	return out


## 在 [param rect]（板坐标）里找同行、最靠前（x 最小）的僵尸；没有返回 null
##
## 原版 `Plant::FindTargetZombie()` 取攻击框里 `mX` 最小的那只（先打到最前面）。
func find_zombie_in_rect(rect: Rect2) -> Zombie:
	var best: Zombie = null
	for zombie in get_zombies():
		if zombie.lane != plant.lane:
			continue
		if rect_overlap(rect, zombie.get_zombie_rect()) <= 0.0:
			continue
		if best == null or zombie.position.x < best.position.x:
			best = zombie
	return best


## 圆形范围内的僵尸（原版 `Board::KillAllZombiesInRadius()`）
##
## [param row_range] = 0 只打同行，1 = 上下各扩一行；判定用「圆心到僵尸矩形的距离 ≤ 半径」。
## 行过滤照原版：`row_range == 0` 时僵王不受行限制（原版 `(!IsBoss || rowDist != 0)` 那个条件）。
func get_zombies_in_radius(center: Vector2, radius: float, row_range: int) -> Array[Zombie]:
	var out: Array[Zombie] = []
	for zombie in get_zombies():
		if not (zombie.is_boss() and row_range == 0) \
				and absi(zombie.lane - plant.lane) > row_range:
			continue
		if distance_to_rect(center, zombie.get_zombie_rect()) > radius:
			continue
		out.append(zombie)
	return out


## 矩形重叠量（原版 `GetRectOverlap()`：水平 / 垂直取小，越界按 0 处理）
static func rect_overlap(a: Rect2, b: Rect2) -> float:
	var overlap_x := minf(a.position.x + a.size.x, b.position.x + b.size.x) \
			- maxf(a.position.x, b.position.x)
	var overlap_y := minf(a.position.y + a.size.y, b.position.y + b.size.y) \
			- maxf(a.position.y, b.position.y)
	return minf(overlap_x, overlap_y)


## 点到矩形的最短距离（点落在矩形里是 0）
static func distance_to_rect(point: Vector2, rect: Rect2) -> float:
	var nearest := point.clamp(rect.position, rect.position + rect.size)
	return point.distance_to(nearest)
#endregion
