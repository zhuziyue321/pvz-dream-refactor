class_name ZombieJackboxComponent
extends Node
## 小丑僵尸：抱着玩偶匣走一段路，匣子炸开，炸死周围植物 / 僵尸，自己也不留尸体。
##
## 照原版 `Zombie::UpdateZombieJackInTheBox()`：
##   · 出场抽一个「还要走多远」`450 + Rand(300)`，5%（`Rand(20) == 0`）直接除以 3 早爆；
##   · 倒计时按 `距离 / mVelX × 2`（`ZOMBIE_LIMP_SPEED_FACTOR`）折算成 tick，走到 0 进 `POPPING`；
##   · `anim_pop` 播完（110 tick）才炸：先把附近的僵尸打死（同行 115 px，含自己以外的），
##     再把植物炸掉（90 px 圆），最后 `DieNoLoot()` 只留粒子。
##
## 原版的炸点判定走 `KillAllZombiesInRadius` / `KillAllPlantsInRadius`：
## 僵尸按**同一行 + 半径**，植物按**圆心距离**（跨行也算），这里照抄。

## 原版逻辑帧率
const TICKS_PER_SECOND := 100.0
## 原版 `ZOMBIE_LIMP_SPEED_FACTOR`：小丑的倒计时按走速折半算
const LIMP_SPEED_FACTOR := 2
## 原版 `aDistance = 450 + Rand(300)`
const DISTANCE_MIN := 450
const DISTANCE_MAX := 749
## 原版 `Rand(20) == 0` 早爆：距离除以 3
const EARLY_ROLL := 20
## 原版 POPPING 的 `mPhaseCounter = 110`（tick）
const POP_TICKS := 110.0
## 原版 `mPhaseCounter == 80` 时播 `FOLEY_JACK_SURPRISE`
const SURPRISE_TICK := 80.0
## 原版 `JackInTheBoxZombieRadius` / `JackInTheBoxPlantRadius`
const ZOMBIE_RADIUS := 115.0
const PLANT_RADIUS := 90.0
## 原版 `KillAllZombiesInRadius` 的伤害（一发必死）
const EXPLODE_DAMAGE := 1800

const SOUND_BOX := "res://pak/sounds/jackinthebox.ogg"
const SOUND_SURPRISE := "res://pak/sounds/jack_surprise.ogg"
const SOUND_EXPLOSION := "res://pak/sounds/explosion.ogg"

var _zombie: Zombie = null
## 离炸还有多少 tick（原版 `mPhaseCounter`）
var _run_left := 0.0
## POPPING 还剩多少 tick
var _pop_left := 0.0
var _popping := false
var _exploded := false
var _surprise_played := false


func setup(host: Zombie) -> void:
	_zombie = host
	var distance := float(randi_range(DISTANCE_MIN, DISTANCE_MAX))
	if randi() % EARLY_ROLL == 0:
		distance /= 3.0
	var speed := host.walk.speed if host.walk != null else ZombieDef.DEFAULT_WALK_SPEED_MIN
	_run_left = (distance / maxf(speed, 0.01)) * float(LIMP_SPEED_FACTOR)


## 进树后开始放匣子音乐（原版 `StartZombieSound()` 的 `FOLEY_JACKINTHEBOX`）
func start() -> void:
	_play(SOUND_BOX)


func is_popping() -> bool:
	return _popping


func _process(delta: float) -> void:
	if _zombie == null or not _zombie.is_alive() or _exploded:
		return
	if _zombie.is_frozen():
		return
	if not _popping:
		_run_left -= delta * TICKS_PER_SECOND
		if _run_left <= 0.0 and _zombie.has_head():
			_begin_pop()
		return
	_pop_left -= delta * TICKS_PER_SECOND
	if not _surprise_played and _pop_left <= SURPRISE_TICK:
		_surprise_played = true
		_play(SOUND_SURPRISE)
	if _pop_left <= 0.0:
		_explode()


## 停步 → 播 `anim_pop`（原版 `PlayZombieReanim("anim_pop", PLAY_ONCE_AND_HOLD, 20, 28.0f)`）
func _begin_pop() -> void:
	_popping = true
	_pop_left = POP_TICKS
	if _zombie.walk != null:
		_zombie.walk.passive = true
	_zombie.set_eat_blocked(true)
	if _zombie.eat != null:
		_zombie.eat.target = null
	_zombie.play_jackbox_pop()


## 到点爆炸：僵尸 / 植物 / 粒子 / 棋盘震动，最后自己消失
func _explode() -> void:
	_exploded = true
	_play(SOUND_EXPLOSION)
	var parent := _zombie.get_parent()
	var center := _zombie.get_zombie_rect().get_center()
	if parent != null:
		for child: Node in parent.get_children():
			var other := child as Zombie
			if other != null and other != _zombie and other.is_zombie_side() \
					and other.lane == _zombie.lane and other.is_alive():
				if absf(other.position.x - _zombie.position.x) <= ZOMBIE_RADIUS:
					other.take_damage(DamageKeys.create(EXPLODE_DAMAGE, _zombie, 0,
							DamageKeys.TYPE_EXPLOSION))
		for child: Node in parent.get_children():
			var plant := child as Plant
			if plant == null or not plant.is_alive():
				continue
			var distance := center.distance_to(plant.get_collision_rect().get_center())
			if distance <= PLANT_RADIUS:
				plant.take_damage(DamageKeys.create(EXPLODE_DAMAGE, _zombie, 0,
						DamageKeys.TYPE_EXPLOSION))
		ZombieParticles.jackbox_explode(parent, center, _zombie.z_index)
	## 砸罐子关：3×3 内的罐子跟着炸开（原版 `Challenge::ScaryPotterJackExplode()`）
	CoreEvents.emit(CoreEvents.BATTLE_JACKBOX_EXPLODED, {
		"zombie": _zombie, "lane": _zombie.lane, "position": center,
	})
	_zombie.disappear(&"jackbox_explode")


## 播一口音效（没有资源时只打一条日志，不阻断行为）
func _play(path: String) -> void:
	if not _zombie.is_inside_tree():
		return
	var stream := AssetRegistry.get_audio(path)
	if stream == null:
		Log.warn("小丑僵尸：缺少音效 %s" % path)
		return
	SoundManager.play_foley(stream)
