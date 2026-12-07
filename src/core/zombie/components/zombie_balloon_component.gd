class_name ZombieBalloonComponent
extends Node
## 气球僵尸：抓着气球飘过草坪，只有能打空中的伤害（仙人掌尖刺 / 三叶草 / 爆炸）能碰到它；
## 气球本身只有 20 点「飞行血」，打爆以后落地变普通僵尸继续走。
##
## 照原版 `Zombie::UpdateZombieFlyer()` / `LandFlyer()`：
##   · 飞行段 `mAltitude = 25`、整体画面抬 25 px，受击框 / 啃食框也一起抬（`air_rect`）；
##   · 飞行时只吃 `DAMAGES_FLYING`；炸开（`POPPING`）那 0.5 秒只吃 `DAMAGES_OFF_GROUND`；
##     落地后恢复正常地面判定；
##   · 飞行血打空 → 播 `anim_pop` + `balloon_pop`，0.68 秒里掉回地面，之后 `StartWalkAnim(0)`。
##
## 原版飞行段不吃 / 不啃（攻击框抬到植物头上），落地后才会啃植物。

## 原版 `Zombie.cpp` 构造函数里的 `mFlyingHealth = 20`
const FLYING_HEALTH := 20
## 原版 `mAltitude = 25`（正数 = 离地高度，画面往上抬）
const FLY_HEIGHT := 25.0
## 原版 `playAnim pop` 的时长（24 fps 的 12 帧）
const POP_SECONDS := 0.5
## 原版气球掉到地面的 `aFallTime = 0.68`
const FALL_SECONDS := 0.68
## 落水先往下沉 20 px（原版 `LandFlyer()` 池子分支的 `mAltitude = -20`）
const POOL_SINK_DEPTH := 20.0
const POOL_SINK_SECONDS := 0.25

const SOUND_POP := "res://pak/sounds/balloon_pop.ogg"

enum Phase { AIR, POPPING, GROUND, SINKING }

var _zombie: Zombie = null
## 气球的飞行血（原版 `mFlyingHealth`）
var _flying_health := FLYING_HEALTH
var _phase: Phase = Phase.AIR
var _timer := 0.0
## 落水下沉：剩余秒数（原版 `mAltitude` 从 0 沉到 -20）
var _sink_left := 0.0
## 已经落地的高度（0 = 到地面）
var _height := FLY_HEIGHT
var _started := false
## 我是僵尸：飞到这条 x 线自动爆（原版 `UpdateZombieFlyer()` 的 `IsIZombieLevel() && mPosX < 50`
## 分支）；NAN = 不启用
var izombie_pop_x := NAN


func setup(host: Zombie) -> void:
	_zombie = host


## 进树后切飞行姿态：画面抬高、影子藏起来、播 `idle`、不许啃
func start() -> void:
	if _started:
		return
	_started = true
	_zombie.set_airborne(true)
	_zombie.set_visual_offset(-FLY_HEIGHT)
	if _zombie.shadow != null:
		_zombie.shadow.visible = false
	_zombie.set_eat_blocked(true)
	if _zombie.eat != null:
		_zombie.eat.target = null
	_zombie.play_balloon_fly()


func is_flying_phase() -> bool:
	return _phase == Phase.AIR


func is_popping() -> bool:
	return _phase == Phase.POPPING


## 这一发伤害先吃气球血，返回还要落到本体上的量（原版 `TakeFlyingDamage()`）
func take_flying_damage(amount: int) -> int:
	if _phase != Phase.AIR:
		return amount
	var actual := mini(_flying_health, amount)
	_flying_health -= actual
	if _flying_health <= 0:
		_begin_pop()
	return amount - actual


func _process(delta: float) -> void:
	if _zombie == null or not _zombie.is_alive():
		return
	match _phase:
		Phase.AIR:
			## 我是僵尸：气球飞到左沿固定高度就爆，落地后走进房子吃脑子
			if not is_nan(izombie_pop_x) and _zombie.position.x <= izombie_pop_x:
				_begin_pop()
		Phase.POPPING:
			_timer -= delta
			if _timer <= 0.0:
				_phase = Phase.GROUND
				_timer = FALL_SECONDS
				_zombie.set_airborne(false)
				_zombie.play_walk(0.0)
		Phase.GROUND:
			if _timer > 0.0:
				_timer = maxf(_timer - delta, 0.0)
				_height = FLY_HEIGHT * (_timer / FALL_SECONDS)
				_zombie.set_visual_offset(-_height)
				if _timer <= 0.0:
					_finish_landing()
		Phase.SINKING:
			## 原版 `LandFlyer()` 的落水分支：先沉到 `mAltitude = -20`，再水花 + `DieWithLoot()`
			_sink_left = maxf(_sink_left - delta, 0.0)
			_zombie.set_visual_offset(lerpf(0.0, POOL_SINK_DEPTH,
					clampf(1.0 - _sink_left / POOL_SINK_SECONDS, 0.0, 1.0)))
			if _sink_left <= 0.0:
				_zombie.drown(POOL_SINK_DEPTH)
		_:
			pass


## 气球被打爆（原版 `LandFlyer()`）：播 `anim_pop`，停住啃食
func _begin_pop() -> void:
	if _phase != Phase.AIR:
		return
	_phase = Phase.POPPING
	_timer = POP_SECONDS
	_zombie.play_balloon_pop()
	_play(SOUND_POP)


## 落点在水道上就直接淹死（原版 `LandFlyer()` 的 `IsOnPool()` 分支）：
## 气球是唯一会飞过泳池的种，砸下来那一格是水面就不该继续走。
## 原版这里先 `mAltitude = -20` 沉一格、`PoolSplash(true)`、再 `DieWithLoot()`，所以多一段 `SINKING`。
func _finish_landing() -> void:
	_height = 0.0
	_zombie.set_visual_offset(0.0)
	if _is_over_pool():
		_phase = Phase.SINKING
		_sink_left = POOL_SINK_SECONDS
		_zombie.set_eat_blocked(true)
		return
	if _zombie.shadow != null:
		_zombie.shadow.visible = true
	_zombie.set_eat_blocked(false)


## 落点所在格是不是水道（原版 `Board::IsPoolSquare(mX + 45, mY)`）
func _is_over_pool() -> bool:
	var map := _find_map()
	if map == null:
		return false
	var col := int(floor((_zombie.position.x + 45.0 - BattleMap.LAWN_XMIN) / map.cell_width))
	if col < 0 or col >= BattleMap.COLUMNS:
		return false
	return map.is_pool_cell(col, _zombie.lane)


func _find_map() -> BattleMap:
	var node := _zombie.get_parent()
	while node != null:
		if node is BattleMap:
			return node
		node = node.get_parent()
	return null


func _play(path: String) -> void:
	if not _zombie.is_inside_tree():
		return
	var stream := AssetRegistry.get_audio(path)
	if stream == null:
		Log.warn("气球僵尸：缺少音效 %s" % path)
		return
	SoundManager.play_foley(stream)
