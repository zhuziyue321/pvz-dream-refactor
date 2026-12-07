class_name PlantBombComponent
extends PlantBehaviorComponent
## 一次性爆破植物：定时炸弹（樱桃炸弹）与地雷（土豆雷）。
##
## 两种模式共用「到点 → 圆形范围伤害 → 本体消失」，差别只在触发条件（原版口径）：
##   · 定时炸弹：`Plant::PlantInitialize()` 里 `mDoSpecialCountdown = 100`（1 秒），
##     种下就播 `explode`；到点 `DoSpecial()` 以 `(mX + 40, mY + 40)` 为圆心、半径 115、
##     上下各一行全灭（`KillAllZombiesInRadius(..., 115, 1, ...)`）。
##     引信动画要**铺满这 1 秒**：原版本体 reanim 的 `mAnimRate = RandRangeFloat(10, 15)`
##     （`Plant::PlantInitialize()` 通用口径），14 帧的 `anim_explode` 约 0.93~1.4 秒，
##     和引信基本同长；而 R2GA 转出的 `CherryBomb_explode.tres` 按 reanim 的 30 fps 播只要
##     0.43 秒 —— 按 1.0 倍速播会先「炸开」再定格半秒才响，所以这里按引信长度反算倍率。
##   · 地雷（`Plant::UpdatePotato()`）：
##       埋 `mStateCountdown = 1500` tick（15 秒）→ 播 `anim_rise`（**18 fps**、混 20 帧）
##       + `PARTICLE_POTATO_MINE_RISE` + `FOLEY_DIRT_RISE` → 播完 `anim_armed`（12~15 fps 随机循环）
##       → 同行僵尸踩进触发框就 `DoSpecial()`：`SOUND_POTATO_MINE` + `PARTICLE_POTATO_MINE` +
##       `ShakeBoard(3, -4)`，圆心 `(mX + 20, mY + 40)`、半径 60、只打同行，1800 伤害。
##     待发时红灯泡按「离最近僵尸越近闪得越快」循环（原版独立 light reanim 的
##     `mFrameCount = TodAnimateCurve(200, 50, dist, 10, 3)`），并恢复眨眼
##     （首次 `400 + Rand(4000)` tick，之后 `400 + Rand(400)`）。
##
## 伤害：樱桃炸弹走 `Zombie.apply_burn()`（原版 `KillAllZombiesInRadius(..., theBurn = true)`）——
## 总血量 ≥1800 的吃 1800，其余无视剩余血量直接烧死并换炭黑尸体；土豆地雷走
## `TakeDamage(1800, 18U)`（`HITS_SHIELD_AND_BODY | DOESNT_LEAVE_BODY`，护盾与本体各吃满额；
## 后一位本项目还没接），血量 / 掉部件由僵尸自己处理。
##
## 爆炸演出照 `Plant::DoSpecial()` 的樱桃分支：`FOLEY_CHERRYBOMB` + `FOLEY_JUICY` +
## `PARTICLE_POWIE`（三个发射器）+ `ShakeBoard(3, -4)`；种下时另有 `FOLEY_REVERSE_EXPLOSION`。

## 原版樱桃炸弹 / 火爆辣椒的 `mDoSpecialCountdown`
const DEFAULT_FUSE_SECONDS := 1.0
## 原版土豆雷的 `mStateCountdown = 1500`
const DEFAULT_ARM_SECONDS := 15.0
## 原版 `UpdatePotato()`：`PlayBodyReanim("anim_rise", ..., 20, 18.0f)`
const RISE_ANIM_FPS := 18.0
## 原版 `UpdatePotato()` 待发循环：`RandRangeFloat(12.0f, 15.0f)`
const ARMED_RATE_MIN := 12.0
const ARMED_RATE_MAX := 15.0
## 原版 `DrawShadow()`：埋着 / 顶出土时影子缩到 0.65，出土过程按动画进度长回 1.0
const BURIED_SHADOW_SCALE := 0.65
## 原版独立 light reanim：`mAnimRate = aRate - 2.0f`
const GLOW_RATE_OFFSET := 2.0
## 原版 `TodAnimateCurve(200, 50, DistanceToClosestZombie(), 10, 3)`：远处 10 帧一圈，贴近 3 帧
const GLOW_FRAMES_FAR := 10.0
const GLOW_FRAMES_NEAR := 3.0
const GLOW_DISTANCE_FAR := 200.0
const GLOW_DISTANCE_NEAR := 50.0
## 原版 `UpdatePotato()` 待发那刻：`mBlinkCountdown = 400 + Rand(4000)`（tick，Rand(n) 取 0~n-1）
const BLINK_FIRST_TICKS_MIN := 400
const BLINK_FIRST_TICKS_MAX := 4399
## 原版 `Plant::DoBlink()`：`mBlinkCountdown = 400 + Rand(400)`（tick）
const BLINK_TICKS_MIN := 400
const BLINK_TICKS_MAX := 799
## 原版 `Plant::AttachBlinkAnim()`：`aBlinkReanim->mAnimRate = 15.0`
const BLINK_FPS := 15.0
## R2GA 转出的 `.tres` 是 reanim 的 12 fps
const REANIM_FPS := 12.0

## 原版 `Plant::DoSpecial()` 樱桃分支的三条音效 / 震屏幅度
const FUSE_SOUND := "res://pak/sounds/reverse_explosion.ogg"
const EXPLOSION_SOUND := "res://pak/sounds/cherrybomb.ogg"
const JUICY_SOUND := "res://pak/sounds/juicy.ogg"
const SHAKE_AMOUNT := Vector2(3.0, -4.0)
## 原版 `SOUND_POTATO_MINE` / `FOLEY_DIRT_RISE`
const MINE_SOUND := "res://pak/sounds/potato_mine.ogg"
const DIRT_RISE_SOUND := "res://pak/sounds/dirt_rise.ogg"

## `PARTICLE_POWIE` 的三张贴图（`Powie.xml`）
const POWIE_CLOUD_TEXTURE := "res://pak/particles/ExplosionCloud.png"
const POWIE_WORD_TEXTURE := "res://pak/images/ExplosionPowie.png"

## `Powie.xml` 的小云：14 颗、橙红、飞得快、0.4~0.6 秒
const POWIE_SMALL_CLOUDS := {
	"texture": POWIE_CLOUD_TEXTURE,
	"count": 14,
	"duration_min": 40.0,
	"duration_max": 60.0,
	"system_duration": 200,
	"radius_min": 10.0,
	"radius_max": 50.0,
	"speed_min": 2000.0,
	"speed_max": 2500.0,
	"random_angle": true,
	"friction_x": 0.15,
	"friction_y": 0.18,
	"spin_min": -200.0,
	"spin_max": 200.0,
	"random_launch_spin": true,
	"scale_start_min": 0.5,
	"scale_start_max": 0.5,
	"scale_min": 0.5,
	"scale_max": 0.5,
	"alpha": 1.0,
	"particle_alpha_fade_from": 0.7,   ## ParticleAlpha 1,70 0
	"alpha_fade_from": 0.8,            ## SystemAlpha 1,80 0
	"tint": Color(1.0, 0.7, 0.0),
}

## `Powie.xml` 的大云：14 颗、黄橙、飞得慢、铺满爆炸半径
const POWIE_BIG_CLOUDS := {
	"texture": POWIE_CLOUD_TEXTURE,
	"count": 14,
	"duration_min": 40.0,
	"duration_max": 60.0,
	"system_duration": 200,
	"radius_min": 10.0,
	"radius_max": 50.0,
	"speed_min": 500.0,
	"speed_max": 1200.0,
	"random_angle": true,
	"friction_x": 0.12,
	"friction_y": 0.18,
	"spin_min": -200.0,
	"spin_max": 200.0,
	"random_launch_spin": true,
	"scale_start_min": 1.2,
	"scale_start_max": 1.6,
	"scale_min": 1.2,
	"scale_max": 1.6,
	"alpha": 1.0,
	"particle_alpha_fade_from": 0.7,
	"alpha_fade_from": 0.8,
	"tint": Color(1.0, 0.9, 0.0),
}

## `Powie.xml` 的「嘭!!」：1 张、0.5 秒、不动
const POWIE_WORD := {
	"texture": POWIE_WORD_TEXTURE,
	"count": 1,
	"duration": 50.0,
	"system_duration": 50,
}

## `PotatoMine.xml` 的五个发射器（参数逐项照 `.xml`；原版 tick 100 次/秒）

## Mashed：炸完留在地上的土豆泥，2 秒后淡出（`ParticleScale .9`、`EmitterOffsetY 20`）
const MINE_MASHED := {
	"texture": "res://pak/reanim/PotatoMine_mashed.png",
	"count": 1,
	"duration": 200.0,
	"system_duration": 200,
	"scale_min": 0.9,
	"scale_max": 0.9,
	"particle_alpha_fade_from": 0.95,   ## ParticleAlpha 1,95 0
}

## LowParts：10 块慢速碎土，圆发射器（半径 0~50）、摩擦 + 自转
const MINE_LOW_PARTS := {
	"texture": "res://pak/particles/PotatoMine_particles.png",
	"cols": 6,
	"rows": 1,
	"row": 0,
	"frames": 6,
	"count": 10,
	"duration": 200.0,
	"system_duration": 200,
	"radius_min": 0.0,
	"radius_max": 50.0,
	"scale_min": 1.0,
	"scale_max": 1.3,
	"speed_min": 200.0,
	"speed_max": 300.0,
	"random_angle": true,
	"friction_x": 0.2,
	"friction_y": 0.2,
	"accel_y": 0.0,
	"spin_min": -100.0,
	"spin_max": 100.0,
	"random_launch_spin": true,
	"particle_alpha_fade_from": 0.95,
}

## HighParts：30 块飞得高的碎土，向上 110°~250°、0.7~0.8 秒
const MINE_HIGH_PARTS := {
	"texture": "res://pak/particles/PotatoMine_particles.png",
	"cols": 6,
	"rows": 1,
	"row": 0,
	"frames": 6,
	"count": 30,
	"duration_min": 70.0,
	"duration_max": 80.0,
	"system_duration": 90,
	"radius_min": 0.0,
	"radius_max": 50.0,
	"scale_min": 1.0,
	"scale_max": 1.3,
	"speed_min": 1300.0,
	"speed_max": 2000.0,
	"angle_min": 110.0,
	"angle_max": 250.0,
	"friction_x": 0.2,
	"friction_y": 0.2,
	"accel_y": 5.0,
	"spin_min": -600.0,
	"spin_max": 600.0,
	"random_launch_spin": true,
	"particle_alpha_fade_from": 0.90,
}

## Word：「轰」字（`IMAGE_EXPLOSIONSPUDOW`），上移 30、0.7 秒淡出
const MINE_WORD := {
	"texture": "res://pak/particles/ExplosionSpudow.png",
	"count": 1,
	"duration": 70.0,
	"system_duration": 70,
	"particle_alpha_fade_from": 0.90,
}

## Flash：黄色闪光，放大到 10~15 倍、0.4 秒内淡出（`ParticleRed/Green/Blue 1,1,.5`）
const MINE_FLASH := {
	"texture": "res://pak/particles/PotatoMineFlash.png",
	"count": 1,
	"duration": 40.0,
	"system_duration": 40,
	"scale_min": 10.0,
	"scale_max": 15.0,
	"alpha_track": [[0.5, 0.0, "linear"], [0.0, 1.0]],
	"tint": Color(1.0, 1.0, 0.5),
}

## `PotatoMineRise.xml`：方框发射的 8 帧碎土，1.2 秒
const MINE_RISE_PARTICLE := {
	"texture": "res://pak/images/dirtsmall.png",
	"cols": 8,
	"rows": 2,
	"row": 0,
	"frames": 8,
	"spawn_rate": 50.0,
	"spawn_rate_end": 70.0,
	"duration_min": 30.0,
	"duration_max": 40.0,
	"system_duration": 120,
	"scale_min": 0.7,
	"scale_max": 0.9,
	"box_x": [-40.0, 40.0],
	"box_y": [-25.0, 25.0],
	"speed_min": 100.0,
	"speed_max": 200.0,
	"angle_min": 150.0,
	"angle_max": 210.0,
	"friction_x": 0.02,
	"friction_y": 0.02,
	"accel_y": 5.0,
	"spin_min": -1720.0,
	"spin_max": 1720.0,
	"random_launch_spin": true,
	"particle_alpha_fade_from": 0.70,   ## ParticleAlpha 1,70 0
	"alpha_fade_from": 0.92,            ## SystemAlpha 1,92 0
}

## 成就「火爆兄弟」（`AchievementsDefs.ENTRIES` 下标 5）：一次炸到 ≥10 只
const EXPLODONATOR_ACHIEVEMENT := 5
const EXPLODONATOR_KILLS := 10
## 成就「土豆泥」（下标 4）：地雷炸到 ≥1 只（原版 `AchievementId::Spudow`）
const SPUDOW_ACHIEVEMENT := 4

## 原版 `GetDamageRangeFlags()`：樱桃 `127`（除「只打被魅惑」以外全部）、地雷 `77`（含钻地 / 水下 / 狗）
const CHERRY_DAMAGE_FLAGS := DamageRangeFlags.ALL
const MINE_DAMAGE_FLAGS := DamageRangeFlags.GROUND | DamageRangeFlags.SUBMERGED \
		| DamageRangeFlags.DOG | DamageRangeFlags.UNDERGROUND
## 原版 `Plant::Animate()` 对樱桃 / 辣椒每 tick 随机 ±1 px 的抖动（`mShakeOffsetX/Y`）
const SHAKE_PIXELS := 1

## 待发红灯的部件名（R2GA 场景里 `anim_glow` 轨道那个 `Sprite2D`）
const GLOW_TRACK := &"Anim_glow"

## 模式
enum Mode { TIMED, MINE }
## 地雷的三个阶段
enum MineState { BURIED, RISING, ARMED }

var _mode := Mode.TIMED
var _damage := 1800
var _radius := 115.0
var _row_range := 1
## 圆心相对植物原点的偏移
var _center_offset := Vector2(40.0, 40.0)
## 炸弹引信 / 地雷埋设剩余秒数
var _countdown := 0.0
var _mine_state := MineState.BURIED
var _exploded := false
## 待发循环的动画帧率（原版 `RandRangeFloat(12, 15)`）
var _armed_rate := ARMED_RATE_MIN
## 距下一次眨眼还有多少秒
var _blink_countdown := 0.0
## 眨眼层正在播（一次性动作，播完回 `armed`）
var _blinking := false
## 待发红灯（原版独立 light reanim 的 `anim_glow`；这里直接开关已烘进 `armed` 的那个部件）
var _glow_sprite: Sprite2D = null
var _glow_left := 0.0
var _glow_flash_left := 0.0


func setup(host: Plant, def: PlantDef) -> void:
	super.setup(host, def)
	_mode = Mode.MINE if definition != null and definition.behavior == PlantDef.BEHAVIOR_MINE \
		else Mode.TIMED
	_damage = int(param(&"damage", 1800))
	if _mode == Mode.TIMED:
		_radius = float(param(&"radius", 115.0))
		_row_range = int(param(&"row_range", 1))
		_countdown = float(param(&"fuse", DEFAULT_FUSE_SECONDS))
		_center_offset = Vector2(40.0, 40.0)
	else:
		_radius = float(param(&"radius", 60.0))
		_row_range = int(param(&"row_range", 0))
		_countdown = float(param(&"arm_time", DEFAULT_ARM_SECONDS))
		_center_offset = Vector2(20.0, 40.0)


## 待发地雷的眨眼有独立节拍（首次 `400 + Rand(4000)`、之后 `400 + Rand(400)`），宿主不要插手
func handles_own_blink() -> bool:
	return true


## 外部强制引爆（原版 `Squish()` 里灰烬植物被压先 `DoSpecial()`）
func detonate() -> void:
	_explode()


## 土豆雷是否已起身待发（原版 `mState != STATE_NOTREADY`；埋着的被压不炸）
func is_armed_mine() -> bool:
	return _mode == Mode.MINE and _mine_state == MineState.ARMED


## 是土豆雷（地雷分支）还是定时炸弹（樱桃 / 辣椒）
func is_mine() -> bool:
	return _mode == Mode.MINE


func _ready() -> void:
	if _mode == Mode.TIMED:
		## 原版种下就切到 `anim_explode`（引信点燃那一帧起），同时播「吸气」音
		## （`FOLEY_REVERSE_EXPLOSION`）。
		## 延后一拍：组件 `_ready()` 先于宿主 `Plant._ready()` 的 `play_idle()`，直接播会被覆盖。
		_play_sound(FUSE_SOUND)
		_start_fuse.call_deferred()
	else:
		## 埋着：待机由宿主 `Plant._ready()` 播（`idle` = 土堆）；`rise` 播完才算待发
		if plant != null and plant.animator != null:
			plant.animator.animation_finished.connect(_on_animation_finished)


func _process(delta: float) -> void:
	if not is_active():
		return
	if _mode == Mode.TIMED:
		_shake_body()
		_countdown -= delta
		if _countdown <= 0.0:
			_explode()
		return
	match _mine_state:
		MineState.BURIED:
			_update_shadow()
			_countdown -= delta
			if _countdown <= 0.0:
				_start_rise()
		MineState.RISING:
			_update_shadow()
		MineState.ARMED:
			_update_shadow()
			_update_blink(delta)
			if find_mine_target() != null:
				_explode()
				return
			_update_glow(delta)


#region 内部
## 点燃引信：播 `explode`（倍率等宿主装好动画再来算）
func _start_fuse() -> void:
	if not is_active():
		return
	play_action(&"explode", false, _fuse_animation_speed())


## 引信抖动：原版 `Plant::Animate()` 每 tick 把 `mShakeOffsetX/Y` 随机成 `RandRangeFloat(-1, 1)`，
## `Draw()` 再叠到本体上 —— 樱桃炸弹在烧的 1 秒里整株一直在抖。
##
## 只挪动画层（影子留在原地，原版抖的也只有 reanim 本体）；`Animator` 是植物的子节点，偏移不会影响落格。
func _shake_body() -> void:
	if plant == null or plant.animator == null:
		return
	plant.animator.position = Vector2(
		randf_range(-SHAKE_PIXELS, SHAKE_PIXELS),
		randf_range(-SHAKE_PIXELS, SHAKE_PIXELS),
	)


## 引信动画的播放倍率：把 `explode` 拉满整条引信（1 秒）
##
## 原版种下那帧就 `SetFramesForLayer("anim_explode")`，用的还是本体 reanim 建好时的
## `mAnimRate = RandRangeFloat(10, 15)`（`Plant::PlantInitialize()`），14 帧正好 0.93~1.4 秒，
## 和 100 tick 的引信同长 —— 演出一直在往前走，响的那一刻才刚炸开。
## 我们这份 `.tres` 是 reanim `<fps>30</fps>` 直转的 0.433 秒，按 1.0 倍速播会在
## 0.43 秒就「炸开」然后定格半秒多，所以按引信长度反算倍率（`Dream` 的 explode 同样拉成 1.0 秒）。
func _fuse_animation_speed() -> float:
	if plant == null or plant.animator == null or definition == null:
		return 1.0
	var length := plant.animator.get_animation_length(definition.get_animation_name(&"explode"))
	if length <= 0.0 or _countdown <= 0.0:
		return 1.0
	return length / _countdown


## 影子跟着阶段缩（原版 `DrawShadow()`：埋着 0.65、起身 `0.65 + 0.35 * mAnimTime`、待发 1.0）
func _update_shadow() -> void:
	if plant == null or plant.shadow == null:
		return
	var shadow_scale := 1.0
	if _mine_state == MineState.BURIED:
		shadow_scale = BURIED_SHADOW_SCALE
	elif _mine_state == MineState.RISING and definition != null and plant.animator != null:
		var rise_name := definition.get_animation_name(&"rise")
		var length := plant.animator.get_animation_length(rise_name)
		var playhead := plant.animator.get_playback_position(rise_name)
		if length > 0.0 and playhead >= 0.0:
			shadow_scale = BURIED_SHADOW_SCALE \
					+ (1.0 - BURIED_SHADOW_SCALE) * clampf(playhead / length, 0.0, 1.0)
	plant.shadow.set_scale_factor(shadow_scale)


## 埋设时间到：撒土 + 播 `anim_rise`（原版 `UpdatePotato()` 的 NOTREADY 分支）
func _start_rise() -> void:
	_mine_state = MineState.RISING
	## 原版落点 `(mX + mWidth / 2, mY + mHeight / 2)` = 植物原点 + (40, 40)
	_spawn_particle(MINE_RISE_PARTICLE, Vector2(40.0, 40.0))
	_play_sound(DIRT_RISE_SOUND)
	if not play_action(&"rise", false, RISE_ANIM_FPS / REANIM_FPS,
			Plant.TRANSITION_BLEND_SECONDS):
		_arm()


## 动画播完：起身 → 待发；眨眼 → 回待发
func _on_animation_finished(anim_name: StringName) -> void:
	if _mode != Mode.MINE or not is_active() or definition == null:
		return
	if _mine_state == MineState.RISING \
			and anim_name == definition.get_animation_name(&"rise"):
		_arm()
	elif _blinking and anim_name == definition.get_animation_name(PlantDef.ROLE_BLINK):
		_end_blink()


## 起身播完：随机 12~15 fps 循环 `anim_armed`，红灯开始闪，眨眼计时从 `400 + Rand(4000)` 起
func _arm() -> void:
	_mine_state = MineState.ARMED
	_armed_rate = randf_range(ARMED_RATE_MIN, ARMED_RATE_MAX)
	_play_armed()
	_blink_countdown = _roll_ticks(BLINK_FIRST_TICKS_MIN, BLINK_FIRST_TICKS_MAX)
	if plant != null and plant.animator != null:
		_glow_sprite = plant.animator.get_sprite(GLOW_TRACK)
	_glow_left = 0.0
	_glow_flash_left = 0.0


## 待发循环
func _play_armed() -> void:
	play_action(&"armed", true, _armed_rate / REANIM_FPS)


## 地雷触发框（原版 `GetPlantAttackRect(WEAPON_PRIMARY)`：`Rect(mX, mY, mWidth - 25, mHeight)`）
func get_attack_rect() -> Rect2:
	return Rect2(plant.position,
			Vector2(Plant.COLLISION_SIZE.x - 25.0, Plant.COLLISION_SIZE.y))


## 找踩上来的僵尸（原版 `FindTargetZombie(mRow, WEAPON_PRIMARY)` 的土豆雷分支）
##
## 与普通攻击框的差别：
##   · 没头的僵尸不踩雷（原版 `!mHasHead` 直接跳）；
##   · 普通僵尸把攻击框左边扩 40（`Rect(mX - 40, mY, 95, 80)`）——
##     原版经典「僵尸脚还没进格就引爆」的判定；撑杆跳（及其它倒退走的僵尸）反而右缩 40；
##   · 正在啃植物的僵尸左右多容 30 px；
##   · 撑杆跳未落地不踩雷（原版跳过 `PRE_VAULT` / `IN_VAULT`）。
func find_mine_target() -> Zombie:
	var base := get_attack_rect()
	var best: Zombie = null
	for zombie in get_zombies():
		if not zombie.has_head():
			continue
		if not zombie.effected_by_damage(MINE_DAMAGE_FLAGS):
			continue
		if not zombie.is_boss() and zombie.lane != plant.lane:
			continue
		if _is_pole_vaulter_in_air(zombie):
			continue
		var rect := base
		if _uses_narrow_rect(zombie):
			rect.position.x += 40.0
			rect.size.x -= 40.0
		else:
			rect.position.x -= 40.0
			rect.size.x += 40.0
		var extra := 30.0 if zombie.is_eating() else 0.0
		if rect_overlap(rect, zombie.get_zombie_rect()) < -extra:
			continue
		if best == null or zombie.position.x < best.position.x:
			best = zombie
	return best


## 原版 `aZombie->mZombieType != ZOMBIE_POLEVAULTER && !aZombie->IsWalkingBackwards()`：
## 不成立时攻击框右缩 40（撑杆跳、被策反掉头走的僵尸都走这一支）
func _uses_narrow_rect(zombie: Zombie) -> bool:
	return (zombie.definition != null and zombie.definition.is_pole_vaulter()) \
			or zombie.is_mind_controlled()


## 撑杆跳起跳前 / 腾空中都不踩雷（原版 `PHASE_POLEVAULTER_PRE_VAULT` / `IN_VAULT`）
func _is_pole_vaulter_in_air(zombie: Zombie) -> bool:
	return zombie.definition != null and zombie.definition.is_pole_vaulter() \
			and not zombie.has_vaulted()


## 原版 `Plant::DistanceToClosestZombie()`：同行僵尸与本株基础攻击框的「负重叠」，最小 0
func distance_to_closest_zombie() -> float:
	var base := get_attack_rect()
	var closest := 1000.0
	for zombie in get_zombies():
		if zombie.lane != plant.lane:
			continue
		var distance := -rect_overlap(base, zombie.get_zombie_rect())
		if distance < closest:
			closest = maxf(distance, 0.0)
	return closest


## 待发红灯：原版独立 light reanim 按 `mFrameCount`（10 → 3）循环，越近闪得越快
##
## R2GA 把 `anim_glow` 烘进了 `armed`（10 帧里亮 1 帧），这里每帧按距离重算节奏再开关它：
## 组件排在 Animator 之后，`AnimationPlayer` 写完的 `visible` 会被这里覆盖。
func _update_glow(delta: float) -> void:
	if _glow_sprite == null:
		return
	var glow_rate := maxf(_armed_rate - GLOW_RATE_OFFSET, 1.0)
	var period := _glow_frame_count() / glow_rate
	if _glow_left <= 0.0:
		_glow_left = period
		_glow_flash_left = 1.0 / glow_rate
	_glow_left -= delta
	_glow_flash_left = maxf(_glow_flash_left - delta, 0.0)
	_glow_sprite.visible = _glow_flash_left > 0.0


## 原版 `TodAnimateCurve(200, 50, DistanceToClosestZombie(), 10, 3, CURVE_LINEAR)`
func _glow_frame_count() -> float:
	var t := clampf((distance_to_closest_zombie() - GLOW_DISTANCE_FAR)
			/ (GLOW_DISTANCE_NEAR - GLOW_DISTANCE_FAR), 0.0, 1.0)
	return lerpf(GLOW_FRAMES_FAR, GLOW_FRAMES_NEAR, t)


## 眨眼计时（原版 `UpdateBlink()` 每 tick 减一，到 0 就 `DoBlink()`）
func _update_blink(delta: float) -> void:
	if _blinking:
		return
	_blink_countdown -= delta
	if _blink_countdown > 0.0:
		return
	_blink_countdown = _roll_ticks(BLINK_TICKS_MIN, BLINK_TICKS_MAX)
	_start_blink()


## 播一次眨眼（原版 `AttachBlinkAnim()`：15 fps；眨眼期间不叠新的）
##
## `blink` 这段只画闭眼的两帧，单播会把整株藏掉 —— 和射击一样用「眨眼 + 待发」的可见并集兜住。
func _start_blink() -> void:
	if plant == null or plant.animator == null or definition == null or _mine_state != MineState.ARMED:
		return
	var blink_name := definition.get_animation_name(PlantDef.ROLE_BLINK)
	var armed_name := definition.get_animation_name(&"armed")
	if blink_name == &"" or armed_name == &"":
		return
	_blinking = true
	plant.animator.set_visible_union([blink_name, armed_name])
	if play_action(PlantDef.ROLE_BLINK, false, BLINK_FPS / REANIM_FPS):
		return
	_blinking = false
	plant.animator.clear_visible_union()


## 眨眼播完：撤并集，回待发循环
func _end_blink() -> void:
	_blinking = false
	if plant != null and plant.animator != null:
		plant.animator.clear_visible_union()
	_play_armed()


## `BLINK_*` / `BLINK_FIRST_*` 的 tick 区间 → 秒
func _roll_ticks(min_ticks: int, max_ticks: int) -> float:
	return float(randi_range(min_ticks, max_ticks)) / TICKS_PER_SECOND


## 爆炸：圆范围内逐个结算，然后本体消失（原版 `DoSpecial()` 末尾 `Die()`）
func _explode() -> void:
	if _exploded:
		return
	_exploded = true
	## 抖动收掉，免得炸完的粒子原点跟着偏
	if plant != null and plant.animator != null:
		plant.animator.position = Vector2.ZERO
	var center := plant.position + _center_offset
	var hits := 0
	var damage_flags := CHERRY_DAMAGE_FLAGS if _mode == Mode.TIMED else MINE_DAMAGE_FLAGS
	for zombie in get_zombies_in_radius(center, _radius, _row_range, damage_flags):
		hits += 1
		if _mode == Mode.TIMED:
			## 原版 `KillAllZombiesInRadius(..., theBurn = true)`：烧死而不是平伤
			zombie.apply_burn(plant)
		else:
			## 原版 `GetKilledlZombiesInRadius()`：本体血 ≤ 1800 的先 `DropAllParticles(true)`（打飞头 / 手臂），
			## 再 `TakeDamage(1800, 18U)`（护盾与本体各吃满额）
			if zombie.get_health() - _damage <= 0:
				zombie.drop_all_particles(true)
			zombie.take_damage(DamageKeys.create(_damage, plant,
					Entity.DamageFlag.HITS_SHIELD_AND_BODY, DamageKeys.TYPE_EXPLOSION))
	if _mode == Mode.TIMED:
		_play_explosion(center)
		## 原版数的是**命中数**（`aKilledZombies++` 在扣血前），不是击杀数
		_report_explodonator(hits)
	else:
		_play_mine_explosion(center)
		_report_spudow(hits)
	if plant != null and is_instance_valid(plant):
		plant.die()


## 爆炸演出（原版樱桃分支）：`PARTICLE_POWIE` 三个发射器 + 两条音效 + `ShakeBoard(3, -4)`
func _play_explosion(center: Vector2) -> void:
	var parent := plant.get_parent() if plant != null else null
	if parent != null:
		## 原版 `AddTodParticle(..., RENDER_LAYER_TOP, PARTICLE_POWIE)`：
		## 一个 `Powie.xml` 里三个发射器，运行时按三个 `TodParticle` 起（都压在实体之上）
		TodParticle.spawn(parent, center, POWIE_BIG_CLOUDS)
		TodParticle.spawn(parent, center, POWIE_SMALL_CLOUDS)
		TodParticle.spawn(parent, center, POWIE_WORD)
	_play_sound(EXPLOSION_SOUND)
	_play_sound(JUICY_SOUND)
	_shake_board()


## 土豆雷爆炸（原版 `DoSpecial()` 的土豆雷分支）：
## `SOUND_POTATO_MINE` + `PARTICLE_POTATO_MINE`（泥、碎土、轰字、闪光）+ `ShakeBoard(3, -4)`
##
## 粒子系统原点 `(aPosX + 20, aPosY)` = 植物原点 + (40, 40)，各发射器的 `EmitterOffsetY` 再叠上去。
func _play_mine_explosion(center: Vector2) -> void:
	var parent := plant.get_parent() if plant != null else null
	if parent != null:
		var origin := center + Vector2(20.0, 0.0)
		TodParticle.spawn(parent, origin + Vector2(0.0, 20.0), MINE_MASHED)
		TodParticle.spawn(parent, origin + Vector2(0.0, 20.0), MINE_LOW_PARTS)
		TodParticle.spawn(parent, origin, MINE_HIGH_PARTS)
		TodParticle.spawn(parent, origin + Vector2(0.0, -30.0), MINE_WORD)
		TodParticle.spawn(parent, origin, MINE_FLASH)
	_play_sound(MINE_SOUND)
	_shake_board()


## 在植物原点 + [param offset] 撒一组粒子（挂在草坪层，坐标 = 原版板坐标）
func _spawn_particle(definition: Dictionary, offset: Vector2) -> void:
	var parent := plant.get_parent() if plant != null else null
	if parent == null:
		return
	TodParticle.spawn(parent, plant.position + offset, definition)


## 原版 `mBoard->ShakeBoard(3, -4)`：整块棋盘晃 0.12 秒（HUD 是 CanvasLayer，不跟着晃）
func _shake_board() -> void:
	if plant == null or not plant.is_inside_tree():
		return
	var camera := plant.get_viewport().get_camera_2d() as BattleCamera
	if camera != null:
		camera.shake(SHAKE_AMOUNT)


## 原版：`KillAllZombiesInRadius(...) >= 10` → `GiveAchievement(Explodonator)`
func _report_explodonator(kills: int) -> void:
	if kills < EXPLODONATOR_KILLS:
		return
	_give_achievement(EXPLODONATOR_ACHIEVEMENT, "火爆兄弟（一个樱桃炸弹炸死 %d 只僵尸）" % kills)


## 原版：`GetKilledlZombiesInRadius(...) >= 1` → `GiveAchievement(Spudow)`
func _report_spudow(hits: int) -> void:
	if hits < 1:
		return
	_give_achievement(SPUDOW_ACHIEVEMENT, "土豆泥（土豆地雷炸到 %d 只僵尸）" % hits)


## 记一条成就（已达成 / 没有档案时静默跳过）
func _give_achievement(index: int, message: String) -> void:
	var profile := UserManager.get_current_profile()
	if profile == null or profile.has_achievement(index):
		return
	profile.give_achievement(index)
	UserManager.save_users()
	Log.info("成就：%s" % message)


func _play_sound(path: String) -> void:
	var stream := AssetRegistry.get_audio(path)
	if stream != null:
		SoundManager.play_sfx_with_pool(stream)


## 播放一个动作（没有该动作时静默返回 false，不因为动画缺失而不爆炸）
##
## [param blend_seconds] > 0 时走播放器直通的混帧（原版 `theBlendTime`，起身要混 20 tick）
func play_action(role: StringName, loop: bool, speed: float = 1.0,
		blend_seconds: float = 0.0) -> bool:
	if definition == null or plant == null or plant.animator == null:
		return false
	var anim_name := definition.get_animation_name(role)
	if anim_name == &"":
		return false
	## 起手动作前收掉眨眼（原版 `EndBlink()`），否则眨眼会被待机兜底拉回去
	plant.end_blink()
	return plant.play_animation(anim_name, loop, speed, blend_seconds)
#endregion
