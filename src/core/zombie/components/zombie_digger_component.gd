class_name ZombieDiggerComponent
extends Node
## 矿工僵尸：从右侧**地下**一路挖到草坪左边，钻出来愣一下，再掉头朝右、从背后啃植物。
##
## 照原版 `Zombie::UpdateZombieDigger()`：
##   · `TUNNELING`：`x < 10` 之前一直在地下（画面藏起来，只留 `DiggerTunnel` 泥土粒子），
##     走速 0.66~0.68，只吃 `DAMAGES_UNDERGROUND`；
##   · 到左边切 `RISING`（130 tick）：整体从地下 120 px 抬到地面，前 40 tick 露头、
##     `mPhaseCounter == 30` 播 `anim_landing`；出土段只吃 `DAMAGES_OFF_GROUND`；
##   · 落地后 `STUNNED`：播 `anim_dizzy` 转两圈；
##   · 再 `WALKING`：掉头朝右、速度固定 0.12（原版 `PickRandomSpeed()` 的矿工分支），
##     从背后啃植物。
##
## 原版还有「磁力菇吸走镐子后原地发呆再空手爬出来」一段；本作磁力菇未移植，
## 挖到一半被吸镐的分支先不做（记在 `docs/模块/迷雾僵尸.md`）。

const TICKS_PER_SECOND := 100.0
## 原版 `mPhaseCounter = 130`
const RISE_TICKS := 130.0
## 原版 `mAltitude` 从 -120 起（负 = 地下）
const TUNNEL_DEPTH := 120.0
## 原版 `PHASE_DIGGER_WALKING` 的 `mVelX = 0.12`
const WALK_SPEED := 0.12
## 出土前 40 tick 只露头（`min(mPhaseCounter, 40)`）
const RISE_CLIP_EXTRA := 40.0
## 每隔多久撒一把泥土（纯表现）
const DIRT_INTERVAL := 0.1

const SOUND_DIG := "res://pak/sounds/digger_zombie.ogg"
const SOUND_RISE := "res://pak/sounds/dirt_rise.ogg"

enum Phase { TUNNELING, RISING, STUNNED, WALKING }

var _zombie: Zombie = null
var _phase: Phase = Phase.TUNNELING
var _rise_left := RISE_TICKS
var _dirt_left := 0.0
var _stun_left := 0.0
var _landing_played := false
var _started := false


func setup(host: Zombie) -> void:
	_zombie = host


## 进树：藏起本体、切挖掘动画、开始放挖土音乐
func start() -> void:
	if _started:
		return
	_started = true
	_zombie.set_animator_hidden(true)
	if _zombie.shadow != null:
		_zombie.shadow.visible = false
	_zombie.set_eat_blocked(true)
	if _zombie.eat != null:
		_zombie.eat.target = null
	if _zombie.walk != null:
		_zombie.walk.passive = true
	_zombie.play_digger_dig()
	_play(SOUND_DIG)


func is_underground() -> bool:
	return _phase == Phase.TUNNELING


func is_rising_phase() -> bool:
	return _phase == Phase.RISING


func _process(delta: float) -> void:
	if _zombie == null or not _zombie.is_alive():
		return
	match _phase:
		Phase.TUNNELING:
			_advance_tunnel(delta)
		Phase.RISING:
			_advance_rise(delta)
		Phase.STUNNED:
			_stun_left -= delta
			if _stun_left <= 0.0:
				_begin_walking()
		_:
			pass


## 地下推进：手动按走速挪（挖掘动画没有可用的 `_ground` 位移）
func _advance_tunnel(delta: float) -> void:
	var speed := _zombie.walk.speed if _zombie.walk != null else 0.66
	_zombie.position.x -= speed * TICKS_PER_SECOND \
			* _zombie.get_chill_speed_factor() * delta
	_dirt_left -= delta
	if _dirt_left <= 0.0:
		_dirt_left = DIRT_INTERVAL
		ZombieParticles.digger_tunnel(_zombie)
	if _zombie.position.x < 10.0:
		_begin_rise()


## 到左边：露头，播 `anim_drill` + `DiggerRise` 泥土
func _begin_rise() -> void:
	_phase = Phase.RISING
	_rise_left = RISE_TICKS
	_landing_played = false
	_zombie.set_animator_hidden(false)
	_zombie.set_visual_offset(TUNNEL_DEPTH)
	_zombie.play_digger_drill()
	ZombieParticles.digger_rise(_zombie)
	_play(SOUND_RISE)


## 出土：-120 → 20（缓出）→ 0（缓入）；前 40 tick 裁掉地下那截
func _advance_rise(delta: float) -> void:
	_rise_left = maxf(_rise_left - delta * TICKS_PER_SECOND, 0.0)
	var altitude := _rise_altitude()
	_zombie.set_visual_offset(-altitude)
	_zombie.set_ground_clip(minf(_rise_left, RISE_CLIP_EXTRA))
	if not _landing_played and _rise_left <= 30.0:
		_landing_played = true
		_zombie.play_digger_landing()
	if _rise_left <= 0.0:
		_begin_stun()


func _rise_altitude() -> float:
	if _rise_left > 40.0:
		var t := clampf((RISE_TICKS - _rise_left) / (RISE_TICKS - 40.0), 0.0, 1.0)
		var eased := 1.0 - (1.0 - t) * (1.0 - t)
		return lerpf(-TUNNEL_DEPTH, 20.0, eased)
	var drop := clampf((30.0 - _rise_left) / 30.0, 0.0, 1.0)
	return lerpf(20.0, 0.0, drop * drop)


## 落地发呆：播 `anim_dizzy`，两圈后起身
func _begin_stun() -> void:
	_phase = Phase.STUNNED
	_zombie.set_visual_offset(0.0)
	_zombie.clear_ground_clip()
	_zombie.set_motion_hold(true)
	_stun_left = _zombie.play_digger_dizzy() * 2.0
	if _stun_left <= 0.0:
		_stun_left = 2.0


## 起身：掉头朝右、慢速走、可以啃植物
func _begin_walking() -> void:
	_phase = Phase.WALKING
	_zombie.clear_ground_clip()
	_zombie.set_visual_offset(0.0)
	_zombie.set_motion_hold(false)
	_zombie.set_eat_blocked(false)
	_zombie.set_walking_backwards(true)
	if _zombie.walk != null:
		_zombie.walk.set_speed(WALK_SPEED)
		_zombie.walk.passive = false
	if _zombie.shadow != null:
		_zombie.shadow.visible = true
	_zombie.play_walk(0.0)


func _play(path: String) -> void:
	if not _zombie.is_inside_tree():
		return
	var stream := AssetRegistry.get_audio(path)
	if stream == null:
		Log.warn("矿工僵尸：缺少音效 %s" % path)
		return
	SoundManager.play_foley(stream)
