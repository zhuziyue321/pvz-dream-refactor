class_name PlantShooterComponent
extends PlantBehaviorComponent
## 直线射手（豌豆 / 寒冰 / 双发）：照原版 `Plant::FindTargetZombie()` + `Plant::Fire()`。
##
## 节拍（原版 `mLaunchCounter`）：
##   · 出场时 `mLaunchCounter = Rand(0, mLaunchRate)`，所以第一发是随机的；
##   · 每次结算后 `mLaunchCounter = mLaunchRate - Rand(15)`（1.5 秒 ± 0.15）；
##   · **先重置倒计时、再找目标**：前方没僵尸也照常重新计时（不攒发）。
##
## 开火（原版 `mShootingCounter`）：起手先播 `shooting` 动画，第一颗在 32 tick（0.32 秒）后
## 从豌豆口出来；双发是 51 tick 的计数器在第 26 / 1 tick 各出一颗（0.25s、0.50s）。
## 本组件只发**同一行**的直线弹；三线 / 裂荚在下面 / `split_pea` 分支，
## 投手走 `_lobbed` 抛物线分支（`Bullet.launch_lobbed()`）。

## 首颗的出膛延迟（原版 `mShootingCounter = 33`，第 1 tick 开火 → 32 tick）
const FIRST_SHOT_TICKS := 32
## 双发第一颗的延迟（`mShootingCounter = 51`，第 26 tick 开火 → 25 tick）
const BURST_FIRST_SHOT_TICKS := 25
## 原版射击动画帧率（豌豆 35 fps / 双发 45 fps），数据表可用 `shoot_fps` 覆盖
const DEFAULT_SHOOT_FPS := 35.0
## R2GA 转出的 `.tres` 是 reanim 的 12 fps
const REANIM_FPS := 12.0
## 原版 `Plant::Fire()` 的豌豆口：`GetPeaHeadOffset()`（stem 轨道 37.6/48.7）+ (24, -33)，
## 豌豆系三株共用同一套头部骨架 → 板坐标偏移（相对植物原点 = 格子左上）
##
## 这是**基准帧**的坐标：实际出膛点每发按茎轨当前姿势换算（`Plant.get_attachment_offset()`），
## 原版取的是 `GetTrackTransform("anim_stem")` 的 `mTransX/mTransY`，呼吸时会晃 1 px 左右。
const PEA_MUZZLE := Vector2(61.6, 15.7)
## 攻击框：原版 `GetPlantAttackRect(WEAPON_PRIMARY)` 的默认分支 = `Rect(mX + 60, mY, 棋盘余下宽度, 格高)`
const ATTACK_LEFT := 60.0
## 原版 `Plant::Fire()` 起手 `mApp->PlayFoley(FoleyType::FOLEY_THROW)`
##
## 采样表照 `Sexy.TodLib/TodFoley.cpp` 的四元素写：`{THROW, THROW, THROW, THROW2}`，
## 即 3/4 `throw.ogg` + 1/4 `throw2.ogg`（不是两段等概率）。
const THROW_FOLEYS: Array[String] = [
	"res://pak/sounds/throw.ogg",
	"res://pak/sounds/throw.ogg",
	"res://pak/sounds/throw.ogg",
	"res://pak/sounds/throw2.ogg",
]
## 寒冰射手额外播 `FOLEY_SNOW_PEA_SPARKLES`
const SNOW_PEA_SPARKLES := "res://pak/sounds/snow_pea_sparkles.ogg"
## `PARTICLE_SNOWPEA_PUFF` 的枪口白雾（`SnowPeaPuff.xml` 第一个发射器）
##
## 原版 `ParticleAlpha 0,80 0` 直译是全程 0（不可见），这里按可见语义取 1 → 0，
## 差异记在 `docs/模块/植物.md`。
const SNOW_PEA_PUFF := {
	"texture": "res://pak/particles/SnowPea_puff.png",
	"cols": 3,
	"rows": 1,
	"row": 0,
	"frames": 3,
	"count": 1,
	"duration": 20.0,
	"system_duration": 20,
	"scale_track": [[0.2, 0.0, "linear"], [0.4, 0.2], [0.6, 0.8], [0.2, 1.0]],
	"alpha_track": [[0.7, 0.0, "linear"], [0.0, 0.9]],
}
## `SnowPeaPuff.xml` 第二个发射器：8~12 颗小白点（贴图 3 帧、向下 5 px/秒²、随机自转）
const SNOW_PEA_BITS := {
	"texture": "res://pak/particles/SnowPea_particles.png",
	"cols": 3,
	"rows": 1,
	"row": 0,
	"frames": 3,
	"count_min": 8,
	"count_max": 12,
	"duration": 20.0,
	"system_duration": 20,
	"radius_min": 0.0,
	"radius_max": 5.0,
	"scale_start_min": 0.8,
	"scale_start_max": 1.2,
	"scale_min": 0.0,
	"scale_max": 0.0,
	"scale_ramp_ticks": 14,
	"friction_x": 0.1,
	"friction_y": 0.1,
	"accel_y": 5.0,
	"random_launch_spin": true,
	"spin_min": -200.0,
	"spin_max": 200.0,
}
## 枪口白雾相对出膛点的偏移（原版粒子的 `Field Position X [20 40] / Y [-30 20]` 取中值）
const SNOW_PEA_PUFF_OFFSET := Vector2(30.0, -5.0)
## 小喷菇孢子的出膛点（原版 `DoSpecial`：`(mX + 40, mY + 40)`）
const PUFF_MUZZLE := Vector2(40.0, 40.0)
## 香蒲补射的提前量（原版 `mLaunchCounter == 50`，即下一拍前 50 tick 再打一发）
const CATTAIL_EXTRA_LEAD_SECONDS := 0.5
## 投手没目标也照抛（原版 `FindTargetZombie()` 失败时按 `rangeX = 700 - mX` 兜底）
const LOB_NO_TARGET_X := 700.0
## 胆小菇害怕范围（原版 `GetOvalRectOverlap(mX + 40, mY + 40, 80, 120, ...)`）
const SCAREDY_CENTER := Vector2(40.0, 40.0)
const SCAREDY_OVAL := Vector2(80.0, 120.0)
## 原版 `FOLEY_PUFF` / `FOLEY_FUME`
const PUFF_SOUND := "res://pak/sounds/puff.ogg"
const FUME_SOUND := "res://pak/sounds/fume.ogg"
## 小喷菇 / 大喷菇的伤害判定范围标记（原版 `GetDamageRangeFlags()` = `GROUND | DOG` = 9）
const MUSHROOM_DAMAGE_FLAGS := DamageRangeFlags.GROUND | DamageRangeFlags.DOG
## 大喷菇的气泡（`FumeCloud.xml`）：一团 puff 贴图沿行往前飘，寿命 0.5~0.6 秒
##
## 原版是持续发射器（40 tick 里补到 40 颗、X 方向 20~300 的 Position 场），
## 这里折成**开火那一拍撒一把**、初速 120~300 px/s，视觉上同样是一股气往前推；
## 差异记在 `docs/模块/植物.md`。
const FUME_CLOUD := {
	"texture": "res://pak/particles/PuffShroom_puff1.png",
	"cols": 1,
	"rows": 1,
	"row": 0,
	"frames": 1,
	"count_min": 10,
	"count_max": 14,
	"duration": 50.0,
	"duration_max": 60.0,
	"system_duration": 60,
	"scale_min": 0.7,
	"scale_max": 1.1,
	"box_x": [-4.0, 12.0],
	"box_y": [-20.0, 20.0],
	"speed_min": 120.0,
	"speed_max": 300.0,
	"angle_min": 82.0,
	"angle_max": 98.0,
	"particle_alpha_fade_from": 0.8,
	"alpha_fade_from": 0.9,
}

## 多嘴小蘑菇四向浓烟的朝向（`FUME_CLOUD` 的 82~98° 各转一份）
const GLOOM_CLOUD_ANGLES: Array[float] = [0.0, 90.0, 180.0, -90.0]
## 多嘴小蘑菇一团四连击的出膛 tick（原版 `mShootingCounter` 200 倒数 126 / 98 / 70 / 42）
const GLOOM_SHOT_TICKS: Array[int] = [74, 102, 130, 158]

var _bullet_id: StringName = &"pvz:pea"
var _burst := 1
## 连发时每一颗的间隔（秒）；机枪射手 = 17 tick，双发 = 25 tick
var _burst_interval := 0.25
## 连发第一颗的 tick（原版 `mShootingCounter` 初值：双发 51 → 25 tick，机枪 100 → 32 tick）
var _burst_first_shot_ticks := BURST_FIRST_SHOT_TICKS
## 连发时每颗是否重起一次 shooting（双发需要、机枪射手不需要：原版一枪四发只播一条 38fps 的动画）
var _replay_burst_anim := true
var _shoot_fps := DEFAULT_SHOOT_FPS
## 原版 `GetDamageRangeFlags()`：直线射手只打 `DAMAGES_GROUND`
var _damage_flags := DamageRangeFlags.GROUND
## 攻击框起点（相对植物原点）；默认 60
var _attack_left := ATTACK_LEFT
## 攻击框宽度；<= 0 = 一直延伸到棋盘右沿
var _attack_width := 0.0
## 出膛点（基准帧板坐标偏移）
var _muzzle := PEA_MUZZLE
## 出膛点直接按植物原点加偏移（小喷菇不走茎轨）
var _muzzle_absolute := false
## 第一次开火到出膛的 tick 数（原版 `mShootingCounter` 的初值：豌豆 32、小喷菇 28、大喷菇 49）
var _first_shot_ticks := FIRST_SHOT_TICKS
## 开火音效（空 = `FOLEY_THROW` 两段随机）
var _foley := ""
## 雾状喷射（大喷菇）：不出子弹，开火那一拍直接结算一片矩形
var _fume := false
var _fume_damage := 20
## 多嘴小蘑菇：3x3 一圈一起喷（原版 `DoRowAreaDamage(20, 2U)`）
var _gloom := false
## 多嘴小蘑菇的攻击框（相对植物原点；攻击框 `Rect(mX - 80, mY - 80, 240, 240)`）
var _gloom_rect := Rect2(-80.0, -80.0, 240.0, 240.0)
## 猫尾草：全场索敌、追踪弹（原版 `MOTION_HOMING`）
var _homing := false
## 香蒲一拍的补射是否已经打完（原版 `mLaunchCounter == 50` 那次）
var _homing_extra_fired := false
## 香蒲至少开过一拍（否则出场随机到 <50 tick 时会凭空多打一发）
var _homing_has_fired := false
## 胆小菇：附近有僵尸就趴下
var _scaredy := false
## 三重射手：同一次开火往本行 + 上下各一行各出一颗（原版 `LaunchThreepeater()`）
var _three_rows := false
## 杨桃：一次 5 颗、五个方向（原版 `StarFruitFire()`）
var _star := false
## 双向射手：前脑打前方、后脑打后方（原版 `SEED_SPLITPEA` 的两套索敌）
var _split_pea := false
## 投手：子弹走抛物线（原版 `motion = MOTION_LOBBED`，落点按目标僵尸现算）
var _lobbed := false
## 玉米投手 25% 概率换成黄油：另一套弹种 / 出膛点 / 伤害
var _butter_bullet: StringName = &""
var _butter_chance := 0.0
var _butter_muzzle := Vector2.ZERO
## 双向射手后脑的出膛点（原版 `(mX + aOffsetX - 67, mY + aOffsetY - 33)`）
const SPLIT_PEA_BACK_MUZZLE := Vector2(-29.4, 15.7)
## 杨桃的索敌半径（5 个方向最远打到的距离；原版逐个方向判，这里合成一个圆）
const STAR_RANGE := 480.0
var _scare_state := ScareState.READY
## 趴下 / 起身的兜底计时（动画缺失时也能走完）
var _scare_left := 0.0
## 距下一次开火判定还有多少秒
var _reload := 0.0
## 本轮的待发子弹（还剩多少秒出膛，按先后顺序）
var _pending: Array[float] = []
## 与 `_pending` 一一对应：true = 双向射手后脑的后向弹
var _pending_back: Array[bool] = []
var _rng := RandomNumberGenerator.new()

## 胆小菇姿势（原版 `STATE_SCAREDYSHROOM_*`）
enum ScareState { READY, LOWERING, SCARED, RAISING }


func setup(host: Plant, def: PlantDef) -> void:
	super.setup(host, def)
	_bullet_id = StringName(param(&"bullet", &"pvz:pea"))
	_burst = maxi(int(param(&"burst", 1)), 1)
	_burst_interval = float(param(&"burst_interval", 0.25))
	_burst_first_shot_ticks = maxi(int(param(&"burst_first_shot_ticks",
		BURST_FIRST_SHOT_TICKS)), 0)
	_replay_burst_anim = bool(param(&"replay_burst_anim", true))
	_shoot_fps = float(param(&"shoot_fps", DEFAULT_SHOOT_FPS))
	_damage_flags = int(param(&"damage_flags", DamageRangeFlags.GROUND))
	_attack_left = float(param(&"attack_left", ATTACK_LEFT))
	_attack_width = float(param(&"attack_width", 0.0))
	_first_shot_ticks = maxi(int(param(&"first_shot_ticks", FIRST_SHOT_TICKS)), 0)
	var raw_muzzle: Variant = param(&"muzzle", null)
	if raw_muzzle is Vector2:
		_muzzle = raw_muzzle
		_muzzle_absolute = true
	_foley = String(param(&"foley", ""))
	_fume = bool(param(&"fume", false))
	_fume_damage = int(param(&"damage", 20))
	_gloom = bool(param(&"gloom", false))
	var raw_gloom_rect: Variant = param(&"gloom_rect", null)
	if raw_gloom_rect is Rect2:
		_gloom_rect = raw_gloom_rect
	_homing = bool(param(&"homing", false))
	_scaredy = bool(param(&"scaredy", false))
	_three_rows = bool(param(&"three_rows", false))
	_star = bool(param(&"star", false))
	_split_pea = bool(param(&"split_pea", false))
	_lobbed = bool(param(&"lobbed", false))
	var raw_butter: Variant = param(&"butter_bullet", null)
	if raw_butter is StringName or raw_butter is String:
		_butter_bullet = StringName(raw_butter)
	_butter_chance = float(param(&"butter_chance", 0.0))
	var raw_butter_muzzle: Variant = param(&"butter_muzzle", null)
	if raw_butter_muzzle is Vector2:
		_butter_muzzle = raw_butter_muzzle
	_rng.randomize()


func _ready() -> void:
	## 原版 `mLaunchCounter = Rand(0, mLaunchRate)`：`Rand(n)` 取 `[0, n)`，出场后随机一段才开始第一次
	var rate := definition.launch_rate if definition != null else 150
	_reload = ticks_to_seconds(float(_rng.randi_range(0, maxi(rate - 1, 0))))
	if plant != null and plant.animator != null:
		plant.animator.animation_finished.connect(_on_animation_finished)


func _process(delta: float) -> void:
	if not is_active():
		return
	_advance_scaredy(delta)
	_advance_pending(delta)
	## 原版两个计数器各走各的：`mLaunchCounter` 不因「还在出膛」而停
	_reload -= delta
	if _homing:
		_maybe_fire_homing_extra()
	if _reload <= 0.0:
		_fire_beat()


#region 胆小菇
## 附近有僵尸就趴下（原版 `UpdateScaredyShroom()`）
##
## 非 READY 期间每帧把 `mLaunchCounter` 顶回满值 —— 趴着的时候不发孢子，
## 站起来也从头等一轮，不会「刚抬头就喷」。
func _advance_scaredy(delta: float) -> void:
	if not _scaredy:
		return
	var near := _has_zombie_nearby()
	match _scare_state:
		ScareState.READY:
			if near:
				_scare_state = ScareState.LOWERING
				_scare_left = 0.6
				play_action(&"scared", false, 10.0 / REANIM_FPS, Plant.SHORT_BLEND_SECONDS)
		ScareState.LOWERING:
			_scare_left -= delta
			if _scare_left <= 0.0:
				_scare_state = ScareState.SCARED
				play_action(&"scaredidle", true, 1.0, Plant.SHORT_BLEND_SECONDS)
		ScareState.SCARED:
			if not near:
				_scare_state = ScareState.RAISING
				_scare_left = 0.6
				play_action(&"grow", false, _rng.randf_range(7.0, 12.0) / REANIM_FPS,
						Plant.SHORT_BLEND_SECONDS)
		ScareState.RAISING:
			_scare_left -= delta
			if _scare_left <= 0.0:
				_scare_state = ScareState.READY
				plant.play_idle(Plant.TRANSITION_BLEND_SECONDS)
	if _scare_state != ScareState.READY:
		var rate := definition.launch_rate if definition != null else 150
		_reload = maxf(_reload, ticks_to_seconds(float(rate)))


## 80x120 的椭圆范围（用内接矩形近似）里有没有僵尸；上下各容一行（僵王不限行）
##
## 原版 `GetOvalRectOverlap()` 是二维椭圆 × 矩形，不能套 `rect_overlap()`（那只算横轴）。
func _has_zombie_nearby() -> bool:
	var oval := Rect2(plant.position + SCAREDY_CENTER - SCAREDY_OVAL * 0.5, SCAREDY_OVAL)
	for zombie in get_zombies():
		if absi(zombie.lane - plant.lane) > 1 and not zombie.is_boss():
			continue
		if oval.intersects(zombie.get_zombie_rect()):
			return true
	return false
#endregion


#region 内部
## 一个开火节拍：先重置倒计时，再找同行前方僵尸（没目标就白等一轮）
func _fire_beat() -> void:
	var rate := definition.launch_rate if definition != null else 150
	_reload = ticks_to_seconds(float(rate - _rng.randi_range(0, 15)))
	if _scaredy and _scare_state != ScareState.READY:
		return
	if _gloom:
		## 原版 `SEED_GLOOMSHROOM` 分支：3x3 圈里任一行有僵尸就喷；
		## `mShootingCounter = 200`，四团云分别在 74 / 102 / 130 / 158 tick 出手
		## （原版 126 / 98 / 70 / 42 倒数），伤害 126 / 98 / 70 / 42 各结算一次
		if not _has_gloom_target():
			return
		plant.play_shoot(_shoot_fps / REANIM_FPS, Plant.TRANSITION_BLEND_SECONDS)
		for index in GLOOM_SHOT_TICKS.size():
			_pending.append(ticks_to_seconds(float(GLOOM_SHOT_TICKS[index])))
			_pending_back.append(false)
		return
	if _homing:
		## 原版香蒲不限行、不限前后：全场上只要还有能打的僵尸就发
		if not _has_homing_target():
			return
		plant.play_shoot(_shoot_fps / REANIM_FPS, Plant.TRANSITION_BLEND_SECONDS)
		_pending.append(ticks_to_seconds(float(_first_shot_ticks)))
		_pending_back.append(false)
		_homing_extra_fired = false
		_homing_has_fired = true
		return
	if _split_pea:
		_begin_split_pea_shot()
		return
	if _star:
		if not _has_star_target():
			return
		plant.play_shoot(_shoot_fps / REANIM_FPS, Plant.TRANSITION_BLEND_SECONDS)
		_pending.append(ticks_to_seconds(float(_first_shot_ticks)))
		_pending_back.append(false)
		return
	if _three_rows:
		## 原版 `LaunchThreepeater()`：本行看得到僵尸就三颗一起打（上下两行同行有僵尸才打，
		## 但**动画**是三个头一起播 —— 这里同样一次播三个头的射击）
		if not _has_row_target():
			return
	else:
		## 投手例外：原版 `Fire()` 抛完再找目标，没有目标也照抛（落点按 700 兜底）
		if not _lobbed and find_zombie_in_rect(get_attack_rect(), _damage_flags) == null:
			return
	## 原版 `FindTargetAndFire()` 起手 `StartBlend(20)`（分层是头层、单场景是整株）
	plant.play_shoot(_shoot_fps / REANIM_FPS, Plant.TRANSITION_BLEND_SECONDS)
	for index in _burst:
		var delay := ticks_to_seconds(float(_first_shot_ticks))
		if _burst > 1:
			delay = ticks_to_seconds(float(_burst_first_shot_ticks)) + index * _burst_interval
		_pending.append(delay)
		_pending_back.append(false)


## 双向射手：前 / 后两个头各判各的目标、各播各的射击
##
## 原版 `UpdateShooter()` 的 `SEED_SPLITPEA` 分支：前脑在第 26 tick、后脑在第 1 / 26 tick 各开一次火；
## 这里按一拍各出一颗（前向一颗、后向一颗），差异记在 `docs/模块/植物.md`。
func _begin_split_pea_shot() -> void:
	var forward := find_zombie_in_rect(get_attack_rect(), _damage_flags) != null
	var backward := find_zombie_in_rect(get_back_attack_rect(), _damage_flags) != null
	if not forward and not backward:
		return
	if forward:
		plant.play_shoot(_shoot_fps / REANIM_FPS, Plant.TRANSITION_BLEND_SECONDS)
	if backward:
		plant.play_back_shoot(_shoot_fps / REANIM_FPS, Plant.TRANSITION_BLEND_SECONDS)
	var delay := ticks_to_seconds(float(_first_shot_ticks))
	if forward:
		_pending.append(delay)
		_pending_back.append(false)
	if backward:
		## 原版后脑一拍两发：`mShootingCounter` 在第 26 / 1 tick 各开一次火
		_pending.append(delay)
		_pending_back.append(true)
		_pending.append(ticks_to_seconds(float(_first_shot_ticks * 2)))
		_pending_back.append(true)


## 推进待发子弹：到点就出一颗
func _advance_pending(delta: float) -> void:
	if _pending.is_empty():
		return
	for index in range(_pending.size() - 1, -1, -1):
		_pending[index] -= delta
		if _pending[index] > 0.0:
			continue
		var back := _pending_back[index] if index < _pending_back.size() else false
		_pending.remove_at(index)
		if index < _pending_back.size():
			_pending_back.remove_at(index)
		_spawn_bullet(back)


## 出一颗子弹：挂到植物同一层（战场层），同一行里后加的节点画在上面
##
## 出膛这一刻照原版 `Plant::Fire()`：算当前豌豆口 → `FOLEY_THROW` → 寒冰再加
## `FOLEY_SNOW_PEA_SPARKLES` + 枪口白雾 → 生成子弹。双发的第二颗同样走这里。
func _spawn_bullet(back: bool = false) -> void:
	if not is_active():
		return
	if _star:
		_spawn_stars()
		return
	if back:
		_spawn_back_pea()
		return
	if _three_rows:
		_spawn_three_rows()
		return
	if _lobbed:
		_spawn_lobbed()
		return
	var parent := plant.get_parent()
	if parent == null:
		return
	var muzzle := plant.position + (_muzzle if _muzzle_absolute
			else plant.get_attachment_offset(_muzzle))
	## 多嘴小蘑菇也带 `fume` 标记（浓烟系），判定必须排在 `_fire_fume` 之前，否则只会喷一行
	if _gloom:
		_fire_gloom(muzzle)
		return
	if _fume:
		_fire_fume(muzzle)
		return
	if _homing:
		_spawn_homing(muzzle)
		return
	_play_throw_sound()
	if _bullet_id == &"pvz:snowpea":
		_play_snow_pea_flash(parent, muzzle)
	var bullet := BulletRegistry.spawn(ModLoader.registries, _bullet_id,
		muzzle, Entity.Faction.PLANT, plant, 0, null, plant.get_bullet_shadow_y())
	if bullet == null:
		Log.warn("植物射击：子弹 %s 建不出来（%s）" % [String(_bullet_id), String(plant.id)])
		return
	bullet.set_cell(plant.lane)
	parent.add_child(bullet)
	## 原版双发在第 26 tick 出第一颗、第 25 tick **重起**一次头层 `anim_shooting`
	## （`mShootingCounter` 走到 25 时又设一遍），所以有第二个前冲；单发不重播。
	if _burst > 1 and _replay_burst_anim and not _pending.is_empty():
		plant.play_shoot(_shoot_fps / REANIM_FPS, Plant.TRANSITION_BLEND_SECONDS)


## 投手：出膛那一刻才找目标（原版 `Fire(nullptr)` → `FindTargetZombie()`），
## 按目标框现算抛物线；玉米投手另有 25% 概率把这一发换成黄油。
##
## 落点只在这个瞬间定一次：目标之后往前走，弹也照旧落在原处（原版同样不追踪）。
func _spawn_lobbed() -> void:
	var target := find_zombie_in_rect(get_attack_rect(), _damage_flags)
	var parent := plant.get_parent()
	if parent == null:
		return
	var bullet_id := _bullet_id
	var muzzle := plant.position + _muzzle
	if _butter_bullet != &"" and _butter_chance > 0.0 and _rng.randf() < _butter_chance:
		bullet_id = _butter_bullet
		muzzle = plant.position + _butter_muzzle
		## 原版黄油那一发先把玉米投手换成「举黄油」的脸，这里不切渲染组，只记在弹种上
	_play_throw_sound()
	var bullet := BulletRegistry.create(ModLoader.registries, bullet_id,
		Entity.Faction.PLANT, plant)
	if bullet == null:
		Log.warn("投手：子弹 %s 建不出来（%s）" % [String(bullet_id), String(plant.id)])
		return
	bullet.set_cell(plant.lane)
	parent.add_child(bullet)
	var map := plant.find_battle_map()
	var ground_delta := Callable()
	if map != null:
		var origin_ground := map.get_zombie_y(muzzle.x, plant.lane)
		ground_delta = func(x: float) -> float:
			return map.get_zombie_y(x, plant.lane) - origin_ground
	## 抛物线要飞 1.2 秒，目标在这段时间里还在往左走：落点按「它的行走速度 × 飞行时间」
	## 提前收到僵尸当前位置之前（原版 `ZombieTargetLeadX(50)` 只按 0.5 秒提前，屋顶上会偏）
	var aim_rect := Rect2(Vector2(LOB_NO_TARGET_X, plant.position.y), Vector2.ZERO)
	if target != null:
		aim_rect = target.get_zombie_rect()
		aim_rect.position.x -= target.get_walk_speed_per_second() * Bullet.LOB_FLIGHT_SECONDS
	bullet.launch_lobbed(muzzle, aim_rect, ground_delta, plant.get_bullet_shadow_y())


## 三重射手：本行 / 上一行 / 下一行里任一有目标就打（原版 `LaunchThreepeater()`）
func _has_row_target() -> bool:
	var rect := get_attack_rect()
	for offset in [0, -1, 1]:
		var lane: int = int(plant.lane) + offset
		if not plant.can_shoot_lane(lane):
			continue
		if _find_zombie_in_lane(rect, lane) != null:
			return true
	return false


## 指定行里最靠前的僵尸（不能直接用 `find_zombie_in_rect()`：它写死只找本行）
func _find_zombie_in_lane(rect: Rect2, lane: int) -> Zombie:
	var best: Zombie = null
	for zombie in get_zombies():
		if zombie.lane != lane and not zombie.is_boss():
			continue
		if not zombie.effected_by_damage(_damage_flags):
			continue
		if rect_overlap(rect, zombie.get_zombie_rect()) < 0.0:
			continue
		if best == null or zombie.get_zombie_rect().position.x < best.get_zombie_rect().position.x:
			best = zombie
	return best


## 三颗豌豆：同一出膛点，分别飞本行 / 下一行 / 上一行
##
## 照原版 `Plant::Fire()`：三颗都从 `(mX + 45, mY + 10)` 出发，上下两行是
## `MOTION_THREEPEATER`（初速 ±3 px/tick、每帧 ×0.97 衰减），**y 从出膛点弧过去**，
## 所以位置不按目标格对齐，只把 `lane` 设成目标行（判定 / 绘制层级用行）。
func _spawn_three_rows() -> void:
	var parent := plant.get_parent()
	if parent == null:
		return
	var muzzle := plant.position + (_muzzle if _muzzle_absolute
			else plant.get_attachment_offset(_muzzle))
	_play_throw_sound()
	## 下、中、上三颗（原版 head1 = 下一行、head2 = 本行、head3 = 上一行）
	for offset in [1, 0, -1]:
		var lane: int = int(plant.lane) + offset
		if not plant.can_shoot_lane(lane):
			continue
		var bullet := BulletRegistry.create(ModLoader.registries, _bullet_id,
			Entity.Faction.PLANT, plant)
		if bullet == null:
			Log.warn("三重射手：子弹 %s 建不出来（%s）"
				% [String(_bullet_id), String(plant.id)])
			return
		bullet.set_cell(lane)
		parent.add_child(bullet)
		var direction := 0
		if offset != 0:
			## 侧向弹道：上 = 0（velY 取负）、下 = 1（velY 取正）
			bullet.set_motion_override(&"threepeater")
			direction = 0 if offset < 0 else 1
		bullet.launch(muzzle, direction, null, plant.get_bullet_shadow_y(lane))


## 杨桃：五个方向各一颗（原版 `StarFruitFire()`），出膛点 `(mX + 25, mY + 25)`
##
## 斜飞的星星会换行：把战场格高传给子弹，让它每帧按 y 反算 `lane`。
func _spawn_stars() -> void:
	var parent := plant.get_parent()
	if parent == null:
		return
	var muzzle := plant.position + _muzzle
	var map := plant.find_battle_map()
	_play_throw_sound()
	for index in 5:
		var bullet := BulletRegistry.create(ModLoader.registries, _bullet_id,
			Entity.Faction.PLANT, plant)
		if bullet == null:
			Log.warn("杨桃：子弹 %s 建不出来（%s）" % [String(_bullet_id), String(plant.id)])
			return
		bullet.set_cell(plant.lane)
		parent.add_child(bullet)
		if map != null:
			bullet.set_star_grid(map.grid_to_pixel(0, 0).y, map.cell_height, map.rows)
		bullet.launch(muzzle, index, null, plant.get_bullet_shadow_y())


## 双向射手后脑：往左打的一颗（原版 `WEAPON_SECONDARY` 的出膛点 = 豌豆口向左 91 px）
func _spawn_back_pea() -> void:
	var parent := plant.get_parent()
	if parent == null:
		return
	var muzzle := plant.position + plant.get_attachment_offset(SPLIT_PEA_BACK_MUZZLE)
	_play_throw_sound()
	var bullet := BulletRegistry.spawn(ModLoader.registries, _bullet_id,
		muzzle, Entity.Faction.PLANT, plant, 0, null, plant.get_bullet_shadow_y())
	if bullet == null:
		Log.warn("双向射手：子弹 %s 建不出来（%s）" % [String(_bullet_id), String(plant.id)])
		return
	bullet.set_cell(plant.lane)
	bullet.set_motion_override(&"backwards")
	parent.add_child(bullet)
	bullet.launch(muzzle)


## 杨桃的索敌：本行 ±2、半径内任意僵尸（原版逐个方向判，这里合成一个圆）
func _has_star_target() -> bool:
	var center := plant.position + Vector2(40.0, 40.0)
	for zombie in get_zombies():
		if not zombie.effected_by_damage(_damage_flags):
			continue
		if absi(zombie.lane - plant.lane) > 2 and not zombie.is_boss():
			continue
		if distance_to_rect(center, zombie.get_zombie_rect()) > STAR_RANGE:
			continue
		return true
	return false


## 后向攻击框：从植物左侧 [param _attack_left] 一直延伸到棋盘左沿
func get_back_attack_rect() -> Rect2:
	return Rect2(plant.position + Vector2(-(BOARD_WIDTH - _attack_left), 0.0),
		Vector2(BOARD_WIDTH - _attack_left, CELL_HEIGHT))

##
## 2U = `HITS_SHIELD_AND_BODY`：铁网门和本体各吃满额，所以气泡能穿门。
func _fire_fume(_muzzle: Vector2) -> void:
	var parent := plant.get_parent()
	if parent != null:
		TodParticle.spawn(parent, _muzzle, FUME_CLOUD)
	var rect := get_attack_rect()
	for zombie in get_zombies():
		if zombie.lane != plant.lane:
			continue
		if not zombie.effected_by_damage(_damage_flags):
			continue
		if rect_overlap(rect, zombie.get_zombie_rect()) <= 0.0:
			continue
		zombie.take_damage(DamageKeys.create(_fume_damage, plant,
				Entity.DamageFlag.HITS_SHIELD_AND_BODY, DamageKeys.TYPE_NORMAL))
	SoundManager.play_foley(AssetRegistry.get_audio(FUME_SOUND))


#region 多嘴小蘑菇 / 猫尾草
## 多嘴小蘑菇的 3x3 攻击框（板坐标）
func get_gloom_attack_rect() -> Rect2:
	return Rect2(plant.position + _gloom_rect.position, _gloom_rect.size)


## 3x3 圈里（上下各一行）有没有能打的僵尸
func _has_gloom_target() -> bool:
	var rect := get_gloom_attack_rect()
	for zombie in get_zombies():
		if not zombie.is_boss() and absi(zombie.lane - plant.lane) > 1:
			continue
		if not zombie.effected_by_damage(_damage_flags):
			continue
		if rect_overlap(rect, zombie.get_zombie_rect()) < 0.0:
			continue
		return true
	return false


## 多嘴小蘑菇开喷：四向浓烟 + 3x3 圈里每只 20（`2U` = 穿盾）
func _fire_gloom(muzzle: Vector2) -> void:
	var parent := plant.get_parent()
	if parent != null:
		_spawn_gloom_clouds(parent, muzzle)
	var rect := get_gloom_attack_rect()
	for zombie in get_zombies():
		if not zombie.is_boss() and absi(zombie.lane - plant.lane) > 1:
			continue
		if not zombie.effected_by_damage(_damage_flags):
			continue
		if rect_overlap(rect, zombie.get_zombie_rect()) < 0.0:
			continue
		zombie.take_damage(DamageKeys.create(_fume_damage, plant,
				Entity.DamageFlag.HITS_SHIELD_AND_BODY, DamageKeys.TYPE_NORMAL))
	SoundManager.play_foley(AssetRegistry.get_audio(FUME_SOUND))


## 四向浓烟：`FumeCloud.xml` 只有「向右 82~98°」一条，这里转四个方向各撒一把
func _spawn_gloom_clouds(parent: Node, muzzle: Vector2) -> void:
	for base_angle in GLOOM_CLOUD_ANGLES:
		var data := FUME_CLOUD.duplicate()
		data["angle_min"] = float(FUME_CLOUD["angle_min"]) + base_angle
		data["angle_max"] = float(FUME_CLOUD["angle_max"]) + base_angle
		data["box_x"] = [-10.0, 10.0]
		data["box_y"] = [-10.0, 10.0]
		TodParticle.spawn(parent, muzzle, data)


## 香蒲：全场还有没有能打的僵尸（不限行）
func _has_homing_target() -> bool:
	for zombie in get_zombies():
		if zombie.effected_by_damage(_damage_flags):
			return true
	return false


## 香蒲挑目标：优先打飞行僵尸（原版权重给飞行 +10000），同档取离出膛点最近的
func _find_homing_target(muzzle: Vector2) -> Zombie:
	var best: Zombie = null
	var best_distance := INF
	var best_flying := false
	for zombie in get_zombies():
		if not zombie.effected_by_damage(_damage_flags):
			continue
		var flying := zombie.is_flying()
		if best != null and best_flying and not flying:
			continue
		var distance := distance_to_rect(muzzle, zombie.get_zombie_rect())
		if (flying and not best_flying) or distance < best_distance:
			best_distance = distance
			best_flying = flying
			best = zombie
	return best


## 香蒲补射：原版 `mLaunchCounter == 50` 时再打一发（下一拍前 19 tick 出手）
func _maybe_fire_homing_extra() -> void:
	if not _homing_has_fired or _homing_extra_fired or _reload <= 0.0 \
			or _reload > CATTAIL_EXTRA_LEAD_SECONDS:
		return
	if not _has_homing_target():
		return
	_homing_extra_fired = true
	plant.play_shoot(_shoot_fps / REANIM_FPS, Plant.TRANSITION_BLEND_SECONDS)
	_pending.append(ticks_to_seconds(float(_first_shot_ticks)))
	_pending_back.append(false)


## 香蒲开火：发一颗追踪尖刺；`lane` 先按目标行摆，追踪途中会飞过去
func _spawn_homing(muzzle: Vector2) -> void:
	var target := _find_homing_target(muzzle)
	if target == null:
		return
	var parent := plant.get_parent()
	if parent == null:
		return
	_play_throw_sound()
	var bullet := BulletRegistry.create(ModLoader.registries, _bullet_id,
		Entity.Faction.PLANT, plant)
	if bullet == null:
		Log.warn("猫尾草：子弹 %s 建不出来（%s）" % [String(_bullet_id), String(plant.id)])
		return
	bullet.set_cell(target.lane)
	parent.add_child(bullet)
	bullet.launch(muzzle, 0, target, plant.get_bullet_shadow_y(target.lane))
#endregion


## 开火音效（原版 `FOLEY_THROW` 四元素采样随机；小喷菇 / 大喷菇各用专属音效）
func _play_throw_sound() -> void:
	var path := _foley
	if path.is_empty():
		path = THROW_FOLEYS[_rng.randi_range(0, THROW_FOLEYS.size() - 1)]
	## 两段采样在同一个 FoleyType 下共享 0.1 秒限流（`play_foley()` 的 gate_key）
	SoundManager.play_foley(AssetRegistry.get_audio(path), 0.0, &"foley_throw")


## 寒冰射手出膛的冷气：`FOLEY_SNOW_PEA_SPARKLES` + 枪口白雾 + 小白点
func _play_snow_pea_flash(parent: Node, muzzle: Vector2) -> void:
	SoundManager.play_foley(AssetRegistry.get_audio(SNOW_PEA_SPARKLES))
	if parent == null:
		return
	var at := muzzle + SNOW_PEA_PUFF_OFFSET
	TodParticle.spawn(parent, at, SNOW_PEA_PUFF)
	TodParticle.spawn(parent, at, SNOW_PEA_BITS)


## 射击动作播完回待机（`shooting` 是一次性动画，播完停在末帧）；胆小菇的趴下 / 起身也在这里换段
func _on_animation_finished(anim_name: StringName) -> void:
	if definition == null:
		return
	if _scaredy:
		if anim_name == definition.get_animation_name(&"scared"):
			_scare_state = ScareState.SCARED
			play_action(&"scaredidle", true, 1.0, Plant.SHORT_BLEND_SECONDS)
			return
		if anim_name == definition.get_animation_name(&"grow") \
				and _scare_state == ScareState.RAISING:
			_scare_state = ScareState.READY
			plant.play_idle(Plant.TRANSITION_BLEND_SECONDS)
			return
	if not is_active():
		return
	## 原版 `Plant::Animate()` 射击计数归零走 `PlayIdleAnim()`，也是 20 tick 混合
	if anim_name == definition.get_animation_name(PlantDef.ROLE_SHOOT) and _pending.is_empty():
		plant.play_idle(Plant.TRANSITION_BLEND_SECONDS)


## 攻击框：从植物右侧 [param _attack_left] 处起，宽 [param _attack_width]
## （<=0 时照原版 `GetPlantAttackRect()` 默认分支给满 `BOARD_WIDTH`=800，会越过棋盘右沿到 `mX+860`）
func get_attack_rect() -> Rect2:
	var width := _attack_width if _attack_width > 0.0 else BOARD_WIDTH
	return Rect2(plant.position + Vector2(_attack_left, 0.0),
		Vector2(width, CELL_HEIGHT))


## 播一个动作（没有该动作时静默返回 false）
##
## [param blend_seconds] 换动作的姿势混合（原版 `PlayBodyReanim()` 的 `theBlendTime`）
func play_action(role: StringName, loop: bool, speed: float = 1.0,
		blend_seconds: float = 0.0) -> bool:
	if definition == null or plant == null:
		return false
	var anim_name := definition.get_animation_name(role)
	if anim_name == &"":
		return false
	return plant.play_animation(anim_name, loop, speed, blend_seconds)
#endregion
