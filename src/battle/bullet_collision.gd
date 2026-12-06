class_name BulletCollision
extends Node
## 子弹 × 僵尸的碰撞层：照原版 `Projectile::CheckForCollision()` / `FindCollisionTarget()`。
##
## 为什么单独一层：子弹自己只管飞（`Bullet.advance()`），不该在子弹里扫全场景（红线 6 的
## 「宿主只转发」口径）。本节点挂在战斗场景下，每帧做两件事：
##   1. **回收**：飞出棋盘的子弹 `die()`（原版 `mPosX > WIDE_BOARD_WIDTH` 或右沿出屏）；
##   2. **命中**：取 `Bullet.get_collision_rect()` 与同行僵尸的 `Zombie.get_zombie_rect()`
##      做重叠判定（原版 `GetRectOverlap(...) > 0`），命中就挑最靠前（x 最小）的那只调 `hit()`。
##
## 只打同行：原版按 `mRow == theZombie->mRow` 过滤；这里用子弹出膛时写下的 `lane`
## （`Bullet.set_cell()`），所以子弹必须带格子坐标 —— 植物组件开火时都会补上。
##
## 僵尸侧的特殊弹道（投手 / 杨桃）也用同一套矩形：它们的碰撞框在 `BulletDef.motion`
## 上分开算（见 `Bullet.get_collision_rect()`），不需要在关卡里另写一份。

## 原版 `BOARD_WIDTH`（与 `BattleMap.BOARD_SIZE.x` 同值）
const BOARD_WIDTH := 800.0
## 子弹默认框宽（原版 `mWidth` = 40）
const BULLET_WIDTH := 40.0

## 这一场的管理器（取子弹 / 僵尸清单与战场层）
var _manager: BattleManager = null


## 由战斗场景在管理器就绪后调用
func setup(manager: BattleManager) -> void:
	_manager = manager
	set_process(manager != null)


func _process(_delta: float) -> void:
	if _manager == null:
		return
	var field := _manager.get_battlefield()
	if field == null or not is_instance_valid(field):
		return
	var zombies := _manager.get_zombies()
	if zombies.is_empty():
		## 场上没僵尸也要回收飞出棋盘的子弹
		for child: Node in field.get_children():
			var bullet := child as Bullet
			if bullet != null:
				_cull(bullet)
		return
	for child: Node in field.get_children():
		var bullet := child as Bullet
		if bullet == null:
			continue
		if not bullet.is_alive():
			continue
		_cull(bullet)
		if not bullet.is_alive():
			continue
		_resolve(bullet, zombies)


#region 内部
## 出屏回收
func _cull(bullet: Bullet) -> void:
	if bullet.definition == null or not bullet.is_alive():
		return
	## 僵尸豌豆往左飞，右沿出屏不代表它没用了（原版把它排除在这条规则外）
	if not bullet.definition.hits_plants() and bullet.position.x > BOARD_WIDTH:
		bullet.die()
		return
	if bullet.position.x + BULLET_WIDTH < 0.0:
		bullet.die()


## 命中判定：同行（僵王不限行）+ 敌对 + 矩形重叠 > 0 → 打最靠前的那只
func _resolve(bullet: Bullet, zombies: Array[Zombie]) -> void:
	if bullet.definition == null or bullet.definition.hits_plants():
		## 打植物的子弹（僵尸豌豆）不参与这条链路
		return
	var rect := bullet.get_collision_rect()
	var best: Zombie = null
	var best_x := 0.0
	for zombie in zombies:
		if not is_instance_valid(zombie) or not zombie.is_alive():
			continue
		## 原版 `aZombie->mZombieType == ZOMBIE_BOSS || aZombie->mRow == mRow`
		if bullet.lane >= 0 and zombie.lane != bullet.lane and not zombie.is_boss():
			continue
		if not bullet.can_hit(zombie):
			continue
		if _rect_overlap(rect, zombie.get_zombie_rect()) <= 0.0:
			continue
		var zombie_x := zombie.get_zombie_rect().position.x
		if best == null or zombie_x < best_x:
			best = zombie
			best_x = zombie_x
	if best != null:
		bullet.hit(best)


## 矩形重叠量（原版 `Board::GetRectOverlap()`：只算横轴，可为负，Y 不参与）
static func _rect_overlap(a: Rect2, b: Rect2) -> float:
	return minf(a.position.x + a.size.x, b.position.x + b.size.x) \
			- maxf(a.position.x, b.position.x)
#endregion
