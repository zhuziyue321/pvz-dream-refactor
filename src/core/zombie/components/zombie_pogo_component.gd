class_name ZombiePogoComponent
extends Node
## 跳跳僵尸：踩着弹簧高跷一路弹跳往前，遇到植物就高高跳过去；踩到高坚果会把高跷崩断，
## 掉下来变成一只普通步行的僵尸。
##
## 照原版 `Zombie::UpdateZombiePogo()`：
##   · 每 80 tick 一次落地，高度走 `9 → 高度 + 9` 的弹跳曲线（`CURVE_BOUNCE_SLOW_MIDDLE`）；
##   · 落地那一刻用 `ATTACKTYPE_VAULT` 找前方植物：普通植物接一次「原地高跳 + 前跳」越过，
##     高坚果 / 巨型坚果直接 `PogoBreak()`；
##   · 高跷断了以后按普通僵尸重抽速度（0.23~0.37），掉高跷粒子、落地继续走。
##
## 原版还有磁力菇吸走高跷的分支，以及「弹跳段不吃不啃」；前者本作磁力菇未移植，后者照做。

## 原版 `POGO_BOUNCE_TIME = 80` tick
const BOUNCE_SECONDS := 0.8
## 普通弹跳的峰值高度（原版 `aHeight` 取僵尸高度，视觉上约 55 px）
const BOUNCE_HEIGHT := 55.0
## 越过植物时的高跳高度（原版高跳段 `mAltitude = aHeight + 9` 里的高跳分支）
const LEAP_HEIGHT := 150.0
## 起步 / 落地时脚底离地的基准高度（原版曲线两端都是 9）
const BASE_HEIGHT := 9.0
## 原版 `aFallTime = 0.84`（高跷崩断后落地）
const BREAK_FALL_SECONDS := 0.84
## 越过的落点：植物左边留出的身位
const LEAP_MARGIN := 70.0
## 原版 `FindPlantTarget(ATTACKTYPE_VAULT)` 的重叠门槛
const MIN_OVERLAP := 20.0

const SOUND_POGO := "res://pak/sounds/pogo_zombie.ogg"

enum Phase { BOUNCING, LEAP, BREAKING, WALKING }

var _zombie: Zombie = null
var _phase: Phase = Phase.BOUNCING
var _t := 0.0
var _leap_from := 0.0
var _leap_to := 0.0
var _break_from := 0.0
var _started := false


func setup(host: Zombie) -> void:
	_zombie = host
	_t = randf() * BOUNCE_SECONDS


## 进树：播 `pogo`、禁啃、开始弹
func start() -> void:
	if _started:
		return
	_started = true
	_zombie.set_eat_blocked(true)
	if _zombie.eat != null:
		_zombie.eat.target = null
	_zombie.play_walk_as(ZombieDef.ROLE_POGO, 0.0)
	_play(SOUND_POGO)


func is_bouncing() -> bool:
	return _phase == Phase.BOUNCING or _phase == Phase.LEAP


func _process(delta: float) -> void:
	if _zombie == null or not _zombie.is_alive():
		return
	match _phase:
		Phase.BOUNCING:
			_advance_bounce(delta)
		Phase.LEAP:
			_advance_leap(delta)
		Phase.BREAKING:
			_advance_break(delta)
		_:
			pass


## 普通弹跳：每圈落地时找一次植物，找到就决定「高跳越过」还是「崩断高跷」
func _advance_bounce(delta: float) -> void:
	_t += delta
	var progress := fmod(_t, BOUNCE_SECONDS) / BOUNCE_SECONDS
	_zombie.set_visual_offset(-_bounce_height(progress, BOUNCE_HEIGHT))
	if _t < BOUNCE_SECONDS:
		return
	_t -= BOUNCE_SECONDS
	var plant := _find_plant_ahead()
	if plant == null:
		return
	if _is_pogo_breaker(plant):
		_begin_break()
	else:
		_begin_leap(plant)


## 高跳越过：0.8 秒里从脚下跳到植物左边（原版 `mVelX = (mX - aPlant->mX + 60) / 80`）
func _begin_leap(plant: Plant) -> void:
	_phase = Phase.LEAP
	_t = 0.0
	_leap_from = _zombie.position.x
	_leap_to = plant.position.x - LEAP_MARGIN
	if _zombie.walk != null:
		_zombie.walk.passive = true


func _advance_leap(delta: float) -> void:
	_t += delta
	var progress := clampf(_t / BOUNCE_SECONDS, 0.0, 1.0)
	_zombie.set_visual_offset(-_bounce_height(progress, LEAP_HEIGHT))
	_zombie.position.x = lerpf(_leap_from, _leap_to, progress * progress * (3.0 - 2.0 * progress))
	if progress < 1.0:
		return
	_phase = Phase.BOUNCING
	_t = 0.0
	_zombie.set_visual_offset(0.0)
	if _zombie.walk != null:
		_zombie.walk.passive = false


## 高跷崩断：掉棒、落地，之后按普通僵尸走
func _begin_break() -> void:
	_phase = Phase.BREAKING
	_t = 0.0
	_break_from = _current_height()
	_zombie.set_eat_blocked(false)
	if _zombie.walk != null:
		_zombie.walk.passive = true
	_zombie.play_walk(0.0)
	ZombieParticles.pogo_break(_zombie)


func _advance_break(delta: float) -> void:
	_t += delta
	var progress := clampf(_t / BREAK_FALL_SECONDS, 0.0, 1.0)
	_zombie.set_visual_offset(-_break_from * (1.0 - progress * progress))
	if progress < 1.0:
		return
	_phase = Phase.WALKING
	_zombie.set_visual_offset(0.0)
	if _zombie.walk != null:
		_zombie.walk.roll_default_speed()
		_zombie.walk.passive = false


## 弹跳曲线：两端 9、中间峰值（原版 `CURVE_BOUNCE_SLOW_MIDDLE` 近似成正弦）
func _bounce_height(progress: float, height: float) -> float:
	return BASE_HEIGHT + sin(progress * PI) * height


func _current_height() -> float:
	var progress := fmod(_t, BOUNCE_SECONDS) / BOUNCE_SECONDS
	return _bounce_height(progress, BOUNCE_HEIGHT)


## 前方与本只攻击框横向重叠 ≥ 20 的植物（原版 `FindPlantTarget(ATTACKTYPE_VAULT)`）
func _find_plant_ahead() -> Plant:
	var parent := _zombie.get_parent()
	if parent == null:
		return null
	var attack := Rect2(_zombie.position + _zombie.get_attack_rect().position,
			_zombie.get_attack_rect().size)
	var best: Plant = null
	for child: Node in parent.get_children():
		var plant := child as Plant
		if plant == null or not plant.is_alive() or not plant.can_be_eaten():
			continue
		if plant.lane != _zombie.lane:
			continue
		var rect := plant.get_collision_rect()
		if rect.position.x > _zombie.position.x + 40.0:
			continue
		var overlap := minf(attack.position.x + attack.size.x, rect.position.x + rect.size.x) \
				- maxf(attack.position.x, rect.position.x)
		if overlap < MIN_OVERLAP:
			continue
		if best == null or rect.position.x > best.get_collision_rect().position.x:
			best = plant
	return best


## 会崩断高跷的植物：高坚果 / 巨型坚果（原版 `SEED_TALLNUT` / `SEED_GIANT_WALLNUT`）
func _is_pogo_breaker(plant: Plant) -> bool:
	return plant.id == &"pvz:tall_nut" or plant.id == &"pvz:giant_wallnut"


func _play(path: String) -> void:
	if not _zombie.is_inside_tree():
		return
	var stream := AssetRegistry.get_audio(path)
	if stream == null:
		Log.warn("跳跳僵尸：缺少音效 %s" % path)
		return
	SoundManager.play_foley(stream)
