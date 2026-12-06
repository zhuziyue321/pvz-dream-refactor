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


## 本株还能不能干活（还活着、还没被释放、没在白天睡觉）
func is_active() -> bool:
	return plant != null and is_instance_valid(plant) and plant.is_alive() \
			and not plant.is_asleep()


#region 场上查询
## 同层里还活着的、仍然属于僵尸阵营的僵尸（父节点里的兄弟）
##
## 被迷糊菇策反的僵尸已经换成植物阵营，植物这边不再把它当目标（原版 `mMindControlled` 排除）。
func get_zombies() -> Array[Zombie]:
	var out: Array[Zombie] = []
	if plant == null or not is_instance_valid(plant):
		return out
	var parent := plant.get_parent()
	if parent == null:
		return out
	for child: Node in parent.get_children():
		var zombie := child as Zombie
		if zombie != null and zombie.is_alive() and zombie.is_zombie_side():
			out.append(zombie)
	return out


## 同一格里压在本株下面的那株（叠种：咖啡豆下面睡着的蘑菇）
func get_plant_under() -> Plant:
	if plant == null or not is_instance_valid(plant):
		return null
	var parent := plant.get_parent()
	if parent == null:
		return null
	for child: Node in parent.get_children():
		var other := child as Plant
		if other != null and other != plant and other.is_alive() \
				and other.lane == plant.lane and other.col == plant.col \
				and other.stack_level == plant.stack_level - 1:
			return other
	return null


## 在 [param rect]（板坐标）里找同行、最靠前（x 最小）的僵尸；没有返回 null
##
## 原版 `Plant::FindTargetZombie()`：取攻击框里 `mZombieRect.mX` 最小的那只（先打到最前面），
## 僵王不受行限制，重叠量 `>= 0` 即可选中，并且要过 `EffectedByDamage(damage_flags)`。
func find_zombie_in_rect(rect: Rect2, damage_flags: int = DamageRangeFlags.ALL) -> Zombie:
	var best: Zombie = null
	for zombie in get_zombies():
		if zombie.lane != plant.lane and not zombie.is_boss():
			continue
		if not zombie.effected_by_damage(damage_flags):
			continue
		if rect_overlap(rect, zombie.get_zombie_rect()) < 0.0:
			continue
		if best == null or zombie.get_zombie_rect().position.x < best.get_zombie_rect().position.x:
			best = zombie
	return best


## 圆形范围内的僵尸（原版 `Board::KillAllZombiesInRadius()`）
##
## [param row_range] = 0 只打同行，1 = 上下各扩一行；判定用「圆心到僵尸矩形的距离 ≤ 半径」。
## 行过滤照原版 `abs(aRow - row) < aRowRange` 前的僵王口径：僵王的行距恒按 0 算（任何 row_range 都跨行）。
func get_zombies_in_radius(center: Vector2, radius: float, row_range: int,
		damage_flags: int = DamageRangeFlags.ALL) -> Array[Zombie]:
	var out: Array[Zombie] = []
	for zombie in get_zombies():
		if not zombie.effected_by_damage(damage_flags):
			continue
		var row_dist := 0 if zombie.is_boss() else absi(zombie.lane - plant.lane)
		if row_dist > row_range:
			continue
		if distance_to_rect(center, zombie.get_zombie_rect()) > radius:
			continue
		out.append(zombie)
	return out


## 这个组件自己管眨眼（地雷待发有独立节拍）：宿主 `Plant` 的通用眨眼计时就跳过
func handles_own_blink() -> bool:
	return false


## 矩形重叠量（原版 `Board::GetRectOverlap()`）
##
## **只算横轴**：`min(右沿) - max(左沿)`，可为负，Y 完全不参与。
## 原版所有索敌 / 命中都只看 X —— 抛射类（瓜 / 卷心菜）的 `mY` 含飞行高度，
## 靠「不看 Y」才打得中同一行的僵尸；改成二维会在接投手后永远不命中。
static func rect_overlap(a: Rect2, b: Rect2) -> float:
	return minf(a.position.x + a.size.x, b.position.x + b.size.x) \
			- maxf(a.position.x, b.position.x)


## 点到矩形的最短距离（点落在矩形里是 0）
static func distance_to_rect(point: Vector2, rect: Rect2) -> float:
	var nearest := point.clamp(rect.position, rect.position + rect.size)
	return point.distance_to(nearest)
#endregion
