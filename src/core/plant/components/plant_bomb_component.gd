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
##   · 地雷：埋 1500 tick（15 秒），起身播完 `rise` 才待发；同行僵尸踩到
##     `Rect(mX - 40, mY, 95, 80)` 就炸，圆心 `(mX + 20, mY + 40)`、半径 60、只打同行。
##
## 伤害：樱桃炸弹走 `Zombie.apply_burn()`（原版 `KillAllZombiesInRadius(..., theBurn = true)`）——
## 总血量 ≥1800 的吃 1800，其余无视剩余血量直接烧死并换炭黑尸体；土豆地雷仍走 1800 点平伤
## （原版地雷 `theBurn = false`），血量 / 掉部件由僵尸自己处理。
##
## 爆炸演出照 `Plant::DoSpecial()` 的樱桃分支：`FOLEY_CHERRYBOMB` + `FOLEY_JUICY` +
## `PARTICLE_POWIE`（三个发射器）+ `ShakeBoard(3, -4)`；种下时另有 `FOLEY_REVERSE_EXPLOSION`。

## 原版樱桃炸弹 / 火爆辣椒的 `mDoSpecialCountdown`
const DEFAULT_FUSE_SECONDS := 1.0
## 原版土豆雷的 `mStateCountdown = 1500`
const DEFAULT_ARM_SECONDS := 15.0
## 原版土豆雷起身 `PlayBodyReanim("anim_rise", ..., 24.0f)`
const RISE_ANIM_FPS := 24.0
## R2GA 转出的 `.tres` 是 reanim 的 12 fps
const REANIM_FPS := 12.0

## 原版 `Plant::DoSpecial()` 樱桃分支的三条音效 / 震屏幅度
const FUSE_SOUND := "res://pak/sounds/reverse_explosion.ogg"
const EXPLOSION_SOUND := "res://pak/sounds/cherrybomb.ogg"
const JUICY_SOUND := "res://pak/sounds/juicy.ogg"
const SHAKE_AMOUNT := Vector2(3.0, -4.0)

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

## 成就「火爆兄弟」（`AchievementsDefs.ENTRIES` 下标 5）：一次炸死 ≥10 只
const EXPLODONATOR_ACHIEVEMENT := 5
const EXPLODONATOR_KILLS := 10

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


func setup(host: Plant, def: PlantDef) -> void:
	super.setup(host, def)
	_mode = Mode.MINE if definition != null and definition.behavior == PlantDef.BEHAVIOR_MINE \
		else Mode.TIMED
	_damage = int(param(&"damage", 1800))
	_radius = float(param(&"radius", 115.0))
	_row_range = int(param(&"row_range", 1))
	if _mode == Mode.TIMED:
		_countdown = float(param(&"fuse", DEFAULT_FUSE_SECONDS))
		_center_offset = Vector2(40.0, 40.0)
	else:
		_countdown = float(param(&"arm_time", DEFAULT_ARM_SECONDS))
		_center_offset = Vector2(20.0, 40.0)


func _ready() -> void:
	if _mode == Mode.TIMED:
		## 原版种下就切到 `anim_explode`（引信点燃那一帧起），同时播「吸气」音
		## （`FOLEY_REVERSE_EXPLOSION`）。
		## 延后一拍：组件 `_ready()` 先于宿主 `Plant._ready()` 的 `play_idle()`，直接播会被覆盖。
		_play_sound(FUSE_SOUND)
		_start_fuse.call_deferred()
	else:
		## 埋着：`idle` 是土堆；`rise` 播完才算待发
		play_action(&"idle", true)
		if plant != null and plant.animator != null:
			plant.animator.animation_finished.connect(_on_animation_finished)


func _process(delta: float) -> void:
	if not is_active():
		return
	if _mode == Mode.TIMED:
		_countdown -= delta
		if _countdown <= 0.0:
			_explode()
		return
	match _mine_state:
		MineState.BURIED:
			_countdown -= delta
			if _countdown <= 0.0:
				_mine_state = MineState.RISING
				play_action(&"rise", false, RISE_ANIM_FPS / REANIM_FPS)
		MineState.ARMED:
			if find_zombie_in_rect(get_trigger_rect()) != null:
				_explode()


#region 内部
## 点燃引信：播 `explode`（倍率等宿主装好动画再来算）
func _start_fuse() -> void:
	if not is_active():
		return
	play_action(&"explode", false, _fuse_animation_speed())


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


## 地雷起身动画播完：切待发循环
func _on_animation_finished(anim_name: StringName) -> void:
	if _mode != Mode.MINE or not is_active():
		return
	if _mine_state == MineState.RISING and definition != null \
			and anim_name == definition.get_animation_name(&"rise"):
		_mine_state = MineState.ARMED
		play_action(&"armed", true)


## 地雷触发框（原版普通僵尸分支：`mX` 左扩 40、宽 95）
func get_trigger_rect() -> Rect2:
	return Rect2(plant.position + Vector2(-40.0, 0.0), Vector2(95.0, CELL_HEIGHT))


## 爆炸：圆范围内逐个结算，然后本体消失（原版 `DoSpecial()` 末尾 `Die()`）
func _explode() -> void:
	if _exploded:
		return
	_exploded = true
	var center := plant.position + _center_offset
	var killed := 0
	for zombie in get_zombies_in_radius(center, _radius, _row_range):
		if _mode == Mode.TIMED:
			## 原版 `KillAllZombiesInRadius(..., theBurn = true)`：烧死而不是平伤
			if zombie.apply_burn(plant):
				killed += 1
		else:
			zombie.take_damage(DamageKeys.create(_damage, plant, 0, DamageKeys.TYPE_EXPLOSION))
	if _mode == Mode.TIMED:
		_play_explosion(center)
		_report_explodonator(killed)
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
	var profile := UserManager.get_current_profile()
	if profile == null or profile.has_achievement(EXPLODONATOR_ACHIEVEMENT):
		return
	profile.give_achievement(EXPLODONATOR_ACHIEVEMENT)
	UserManager.save_users()
	Log.info("成就：火爆兄弟（一个樱桃炸弹炸死 %d 只僵尸）" % kills)


func _play_sound(path: String) -> void:
	var stream := AssetRegistry.get_audio(path)
	if stream != null:
		SoundManager.play_sfx_with_pool(stream)


## 播放一个动作（没有该动作时退回 `idle`，不因为动画缺失而不爆炸）
func play_action(role: StringName, loop: bool, speed: float = 1.0) -> void:
	if definition == null or plant == null:
		return
	var anim_name := definition.get_animation_name(role)
	if anim_name == &"":
		return
	plant.play_animation(anim_name, loop, speed)
#endregion
