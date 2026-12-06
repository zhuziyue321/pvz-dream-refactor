class_name BowlingNut
extends Node2D
## 坚果保龄球里滚出去的那颗坚果（原版 `Plant` 的 `WALLNUT_BOWLING` 分支）。
##
## 行为照 `../stabledecompile-master/Lawn/Plant.cpp` 的 `Plant::UpdateBowling()`：
##   · 刚放出时是 `STATE_NOTREADY`：**只在点击的那一行里直线向右滚**（约 240 px/s），y 不动；
##   · 撞到僵尸之后才切成 `STATE_BOWLING_UP/DOWN`，一边向右一边以约 200 px/s 往相邻行走（斜前方）；
##   · 换行途中每到一个行的中心线做一次判定：命中该行僵尸 → 扣血 / 爆炸，然后**反向弹到相邻行**；
##   · 走到第 0 / 4 行边界会自己弹回来，不会跑出草坪；
##   · 飞出棋盘右沿就消失。
##
## 伤害口径（原版 `FindTargetZombie()` 分支）：
##   · 有铁网门 → 直接 1800（穿过门打死本体）；
##   · 有头盔 → 只扣头盔 900（铁桶要撞两次掉桶、第三次才死）；
##   · 都没有 → 本体 1800。
## 爆炸坚果（红坚果）第一次碰到僵尸就原地爆，3 行内 90 半径的僵尸各吃 1800。
##
## 表现：本体用 `Wallnut` 的 idle 动画（原版滚动靠 `_ground` 影子轨道表现，本作没有
## 单独的滚动动画，先让坚果保持 idle 平移，差异记在 `docs/模块/坚果保龄球.md`）。

## 一颗坚果结束（飞出棋盘 / 爆炸）；管理器据此摘掉引用
signal finished(nut: BowlingNut)

## 水平滚动速度（px/s；原版由 `_ground` 轨道速度 × 动画速率折算，约 200~300）
const ROLL_SPEED := 240.0
## 上下换行速度（px/s；原版每 tick 2 px = 200 px/s）
const LANE_SPEED := 200.0
## 单次物理子步的最大位移：防止低帧率直接跨过一行中心
const MAX_STEP := 2.0
## 命中判定框（相对坚果原点 = 格子左上；覆盖格子中间那一块）
const ATTACK_RECT := Rect2(5.0, 20.0, 70.0, 80.0)
## 爆炸半径 / 行范围 / 伤害（原版 `KillAllZombiesInRadius(..., 90, 1, ...)`）
const EXPLOSION_RADIUS := 90.0
const EXPLOSION_ROW_RANGE := 1
const EXPLOSION_DAMAGE := 1800
## 爆炸贴图与音效
const EXPLOSION_TEXTURE := "res://pak/images/ExplosionPowie.png"
const EXPLOSION_SOUND := "res://pak/sounds/cherrybomb.ogg"
const LAUNCH_SOUND := "res://pak/sounds/bowling.ogg"
const IMPACT_SOUND := "res://pak/sounds/bowlingimpact.ogg"

## 当前所在行（0 起）
var lane: int = 0
## 是不是爆炸坚果
var explosive := false

var _manager: Node = null
var _max_lane := 4
## 1 = 正在向下换行，-1 = 向上，0 = 还没碰到僵尸（贴在本行直线滚）
var _dir := 0
var _running := false
var _animator: PlantAnimator = null


func _ready() -> void:
	set_process(false)


## 装配：管理器 + 用的植物卡 + 起始行；调用前节点必须已经在树里
func setup(manager: Node, plant_id: StringName, start_lane: int) -> bool:
	if manager == null or manager.get_map() == null:
		Log.error("BowlingNut：管理器或地图为空，坚果无法滚动")
		return false
	_manager = manager
	_max_lane = maxi(manager.get_row_count() - 1, 0)
	lane = clampi(start_lane, 0, _max_lane)
	explosive = plant_id == &"pvz:explode_o_nut"
	var animator := PlantRegistry.create_animator(ModLoader.registries, plant_id)
	if animator == null:
		Log.error("BowlingNut：取不到 %s 的动画" % String(plant_id))
		return false
	_animator = animator
	add_child(_animator)
	_animator.play_idle()
	if explosive:
		## 原版爆炸坚果是 Wallnut 叠一层红色滤镜
		_animator.modulate = Color(1.0, 0.42, 0.42)
	_play_sound(LAUNCH_SOUND)
	_running = true
	set_process(true)
	return true


func _process(delta: float) -> void:
	if not _running or _manager == null or delta <= 0.0:
		return
	var remaining := delta
	while remaining > 0.0 and _running:
		var step := minf(remaining, MAX_STEP / ROLL_SPEED)
		remaining -= step
		_step(step)


func _step(dt: float) -> void:
	position.x += ROLL_SPEED * dt
	if position.x > BattleMap.BOARD_SIZE.x + 40.0:
		_finish()
		return
	## 原版刚放出的坚果是 `STATE_NOTREADY`：`mY` 不动，只在本行直线滚，
	## 撞到僵尸才切到 `STATE_BOWLING_UP/DOWN` 开始往相邻行斜着走
	if _dir == 0:
		_check_straight_hit()
		return
	var old_y := position.y
	var target_lane := clampi(lane + _dir, 0, _max_lane)
	var target_y := _lane_center_y(target_lane)
	position.y += float(_dir) * LANE_SPEED * dt
	## 跨过「下一行」的中心线才算到站：这一步同时把 lane 改到新行，
	## 再在新行做一次命中判定（原版先 `mRow--/++` 再 `FindTargetZombie(mRow)`）
	if (old_y - target_y) * (position.y - target_y) <= 0.0:
		position.y = target_y
		lane = target_lane
		_on_lane_center()


## 直线滚阶段：每一步都看一眼本行。
## 原版 `UpdateBowling()` 每 tick 都在行中心做 `FindTargetZombie(mRow)`，
## 坚果还没换行时「行中心」就是它自己那一行，等价于逐步判定。
func _check_straight_hit() -> void:
	var target := _find_target_zombie()
	if target == null:
		return
	if explosive:
		_explode()
		return
	target.take_bowling_hit(self)
	_play_sound(IMPACT_SOUND)
	_turn_after_hit()


## 到达一行中心线：判定命中 → 扣血 / 爆炸；再决定下一次往哪一行走。
## 原版 `Plant::UpdateBowling()` 末尾的 `aNewState`：
##   · 0 / 4 行固定往场内弹；
##   · 还在走的时候撞到僵尸 → **一律反向**（来回弹）；
##   · 只有直线滚阶段的第一次命中才 `Rand(2)` 随机上/下。
func _on_lane_center() -> void:
	var target := _find_target_zombie()
	if target != null:
		if explosive:
			_explode()
			return
		target.take_bowling_hit(self)
		_play_sound(IMPACT_SOUND)
		_turn_after_hit()
	elif lane <= 0:
		_dir = 1
	elif lane >= _max_lane:
		_dir = -1
	z_index = lane * 50 + 35


## 命中之后定方向（原版 `aNewState`）
func _turn_after_hit() -> void:
	if lane <= 0:
		_dir = 1
	elif lane >= _max_lane:
		_dir = -1
	elif _dir == 0:
		_dir = 1 if randi() % 2 == 0 else -1
	else:
		_dir = -_dir
	## 只有一行时换不了行，继续直线滚
	if _max_lane <= 0:
		_dir = 0


## 找当前行里最靠前（x 最小）的可命中僵尸
func _find_target_zombie() -> Zombie:
	if _manager == null:
		return null
	var attack := Rect2(position + ATTACK_RECT.position, ATTACK_RECT.size)
	var best: Zombie = null
	var best_x := 0.0
	for zombie in _manager.get_zombies():
		if not is_instance_valid(zombie) or not zombie.is_alive():
			continue
		if zombie.lane != lane:
			continue
		if _rect_overlap(attack, zombie.get_zombie_rect()) <= 0.0:
			continue
		if best == null or zombie.position.x < best_x:
			best = zombie
			best_x = zombie.position.x
	return best


## 爆炸：当前行 ±1 行、90 半径内所有僵尸吃 1800，播贴图 + 音效后消失
func _explode() -> void:
	var center := position + Vector2(40.0, 50.0)
	if _manager != null:
		for zombie in _manager.get_zombies():
			if not is_instance_valid(zombie) or not zombie.is_alive():
				continue
			if absi(zombie.lane - lane) > EXPLOSION_ROW_RANGE:
				continue
			if not _circle_rect_overlap(center, EXPLOSION_RADIUS, zombie.get_zombie_rect()):
				continue
			zombie.take_damage(DamageKeys.create(EXPLOSION_DAMAGE, self, 0, DamageKeys.TYPE_EXPLOSION))
	_spawn_explosion_flash(center)
	_play_sound(EXPLOSION_SOUND)
	_finish()


func _spawn_explosion_flash(center: Vector2) -> void:
	if _manager == null or _manager.get_battlefield() == null:
		return
	var texture := AssetRegistry.get_texture(EXPLOSION_TEXTURE)
	if texture == null:
		return
	var flash := Sprite2D.new()
	flash.name = "BowlingExplosion"
	flash.texture = texture
	flash.position = center
	flash.z_index = 1800
	flash.scale = Vector2(0.9, 0.9)
	_manager.get_battlefield().add_child(flash)
	var tween := flash.create_tween()
	tween.set_parallel(true)
	tween.tween_property(flash, "scale", Vector2(1.25, 1.25), 0.35)
	tween.tween_property(flash, "modulate:a", 0.0, 0.35)
	tween.set_parallel(false)
	tween.tween_callback(flash.queue_free)


func _finish() -> void:
	if not _running:
		return
	_running = false
	set_process(false)
	finished.emit(self)
	queue_free()


func _lane_center_y(index: int) -> float:
	if _manager == null or _manager.get_map() == null:
		return position.y
	return _manager.get_map().get_plant_anchor(0, index).y


func _play_sound(path: String) -> void:
	var stream := AssetRegistry.get_audio(path)
	if stream != null:
		SoundManager.play_sfx_with_pool(stream)


## 矩形重叠量（原版 `GetRectOverlap()`）
static func _rect_overlap(a: Rect2, b: Rect2) -> float:
	var overlap_x := minf(a.position.x + a.size.x, b.position.x + b.size.x) \
		- maxf(a.position.x, b.position.x)
	var overlap_y := minf(a.position.y + a.size.y, b.position.y + b.size.y) \
		- maxf(a.position.y, b.position.y)
	return minf(overlap_x, overlap_y)


## 圆 × 矩形（原版 `GetCircleRectOverlap()`）
static func _circle_rect_overlap(center: Vector2, radius: float, rect: Rect2) -> bool:
	var nearest := Vector2(
		clampf(center.x, rect.position.x, rect.position.x + rect.size.x),
		clampf(center.y, rect.position.y, rect.position.y + rect.size.y))
	return center.distance_squared_to(nearest) <= radius * radius
