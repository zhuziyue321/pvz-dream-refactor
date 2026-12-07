class_name ZombieZamboniComponent
extends Node
## 冰车：照原版 `Zombie::UpdateZamboni()` + `CheckForZombieStep()` → `CheckSquish(ATTACKTYPE_DRIVE_OVER)`。
##
## 三件事：
##   · **车速**：`mVelX = TodAnimateCurveFloat(700, 300, mPosX, 0.25, 0.05)`（只在 `mPosX > 400` 生效），
##     越靠近屋子开得越慢。冰车 reanim 没有 `_ground` 轨道，行走组件正好退回「每 tick 走满
##     `mVelX`」那一支，改速度就是改世界速度；
##   · **碾压**：攻击框 `Rect(10, -13, 133, 140)` 与同行植物横向重叠 ≥ 20、且不是地刺，
##     就当场碾死（原版 `SquishAllInSquare()`）继续开，不减速、不停车；
##   · **冰道**：车头 `x + 118`（下限 25）写进本行的 `mIceMinX`，冰计时器顶回 3000 tick。
##
## 不在这里做：地刺扎破轮胎（`mFlatTires` + `anim_wheelie*`）、死亡爆炸的烟雾 / 轮胎粒子
## （原版 `ZamboniDeath()`），差异见 `docs/模块/关卡3-6~3-9.md` §4。

## 原版 `SquishAllInSquare()` 是「直接杀死」，本作用一发超量碾压伤害走同一条伤害管线
## （地刺 / 南瓜这类护甲也一炮清掉，和原版「碾过去就是没了」等价）
const SQUISH_DAMAGE := 99999
## 原版 `CheckSquish()`：横向重叠 ≥ 20 才算压到
const MIN_OVERLAP := 20.0
## 原版 `UpdateZamboni()` 的速度曲线端点与区间
const SPEED_FAST_X := 700.0
const SPEED_SLOW_X := 300.0
const SPEED_FAST := 0.25
const SPEED_SLOW := 0.05
## 曲线只在 `mPosX > 400` 时重算，进 400 之内保持最后算出的 0.05
const SPEED_CURVE_LIMIT_X := 400.0
## 冰道：车头前 118px 起铺，最左到 25（原版 `UpdateZamboni()`）
const ICE_AHEAD_X := 118.0
const ICE_MIN_X := 25.0
## 原版 `ZamboniDeath()`：爆胎后 `mPhaseCounter = 280` tick（2.8 秒）再进 `ZOMBIE_DYING`
const FLAT_DEATH_SECONDS := 2.8

var _zombie: Zombie = null
var _map: BattleMap = null
## 轮胎已被地刺扎破（原版 `mFlatTires`）：车停死、不再铺冰 / 碾压，2.8 秒后倒地
var _flat := false
var _flat_left := 0.0


func setup(host: Zombie) -> void:
	_zombie = host
	if host.definition == null or not host.definition.is_zamboni():
		set_process(false)
		return
	## 冰车不啃：没有 `eat` 动画，进 EAT 状态会把车停在植物前（原版也只碾不啃）
	host.set_eat_blocked(true)


func _process(delta: float) -> void:
	if _zombie == null or not is_instance_valid(_zombie) or not _zombie.is_alive():
		return
	if _flat:
		_flat_left = maxf(_flat_left - delta, 0.0)
		if _flat_left <= 0.0:
			_zombie.die()
		return
	## 翻车 / 被碾 / 倒地这几段位置不受控，别再写速度或铺冰
	if _zombie.state == Zombie.State.DIE or _zombie.state == Zombie.State.MOWERED:
		return
	_apply_speed_curve()
	_lay_ice()
	_crush_plants()


## 地刺扎破轮胎（原版 `ZamboniDeath()`：`mVelX = 0`、`mFlatTires = true`、
## 播 `anim_wheelie`、`mPhaseCounter = 280` tick 后倒地；之后再挨地刺也只会原地哼）
##
## 近似：本作冰车 reanim 没有 `wheelie` 轨道，这里只把车停死 + 藏车轮贴图，
## 2.8 秒后走普通倒地（轮胎粒子也省）。
func on_spike_hit() -> void:
	if _flat or _zombie == null or not _zombie.is_alive():
		return
	_flat = true
	_flat_left = FLAT_DEATH_SECONDS
	if _zombie.walk != null:
		_zombie.walk.set_speed(0.0)
	_zombie.set_eat_blocked(true)


## 原版 `UpdateZamboni()` 的车速曲线：700 → 0.25、300 → 0.05，线性
func _apply_speed_curve() -> void:
	var x := _zombie.position.x
	if x > SPEED_CURVE_LIMIT_X and _zombie.walk != null:
		var t := clampf((SPEED_FAST_X - x) / (SPEED_FAST_X - SPEED_SLOW_X), 0.0, 1.0)
		_zombie.walk.set_speed(lerpf(SPEED_FAST, SPEED_SLOW, t))


## 车头铺冰：只在陆地行生效（水道行冰车进不去，`can_enter_pool` 已经排掉）
func _lay_ice() -> void:
	var map := _resolve_map()
	if map == null:
		return
	map.lay_ice(_zombie.lane, maxf(_zombie.position.x + ICE_AHEAD_X, ICE_MIN_X))


## 碾过同行植物：重叠 ≥ 20 就整格碾死（原版 `SquishAllInSquare()` 会连带压掉同格叠种）
func _crush_plants() -> void:
	var parent := _zombie.get_parent()
	if parent == null:
		return
	var attack := Rect2(_zombie.position + _zombie.get_attack_rect().position,
			_zombie.get_attack_rect().size)
	for child: Node in parent.get_children():
		var plant := child as Plant
		if plant == null or not plant.is_alive() or plant.lane != _zombie.lane:
			continue
		## 地刺扎不扎破轮胎是另一套（`mFlatTires`），这里先按原版 `!aPlant->IsSpiky()` 跳过
		if plant.is_spiky():
			continue
		if _rect_overlap(attack, plant.get_collision_rect()) < MIN_OVERLAP:
			continue
		plant.take_damage(DamageKeys.create(SQUISH_DAMAGE, _zombie, 0,
				DamageKeys.TYPE_SQUISH))


## 从僵尸的父层（`Lawn`）往上取地图；取不到就每帧重试
func _resolve_map() -> BattleMap:
	if _map != null and is_instance_valid(_map):
		return _map
	var lawn := _zombie.get_parent()
	_map = lawn.get_parent() as BattleMap if lawn != null else null
	return _map


## 原版 `Board::GetRectOverlap()`：只算横轴交集
func _rect_overlap(a: Rect2, b: Rect2) -> float:
	return minf(a.position.x + a.size.x, b.position.x + b.size.x) \
			- maxf(a.position.x, b.position.x)
