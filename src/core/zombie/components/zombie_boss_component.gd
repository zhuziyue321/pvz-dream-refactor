class_name ZombieBossComponent
extends Node
## 僵王博士（原版 `ZombieType::ZOMBIE_BOSS` / `Zombie::UpdateBoss()`）的行为组件。
##
## 只做行为：入场 → 待机 → 召唤 / 踩踏 / 蹦极 / 砸车 / 低头吐球 → 三阶段 → 死亡演出。
## 身体仍是一只普通 [Zombie]（血量 / 受击 / 动画 / 渲染层级都在宿主），本组件不复制血量。
##
## 与原版对齐的口径：
##   · 站位固定在 `(0, 0)`（活动框 `(700, 80, 90, 430)` 直接写在 `Zombie.get_zombie_rect()`）；
##   · 只在低头三相位（`HEAD_IDLE_BEFORE` / `HEAD_SPIT` / `HEAD_IDLE_AFTER`）吃伤害，
##     且血量封在 1，最后一下要等下一次低头才炸（`Zombie::EffectedByDamage()` / `mBodyHealth == 1`）；
##   · 机甲破损阈值 20000 / 10000（50% / 25%），换阶段立刻蹦极 / 砸车，**踩踏要等砸车落地才解锁**
##     （`BossRVLanding()` 的 `mBossStompCounter = 4000`）；
##   · 四个节拍器全按原版 tick 折算（100 tick = 1 秒）：召唤 4.5~5.5 / 3.5~4.5 / 1.5~2.5 秒按阶段变，
##     低头 40~50 秒，蹦极 40~50 秒，踩踏 55~65 秒；冰封期间四个计数器都停（`UpdateBoss()` 的
##     `mIceTrapCounter == 0` 分支）；
##   · 召唤：前 35 秒普通、35~80 秒路障、80~125 秒铁桶，之后从 `gBossZombieList` 随机
##     （第 1 行不投巨人）；落点 `x = 600`；
##   · 踩踏：只砸「第 5 列以后还有植物」的相邻两行；
##   · 蹦极：三只一组吊到第 1~3 列（每只按列挑格），任一只开始上升就收（`BossAreBungeesDone()`）；
##   · 砸车：相邻两行 × 三列；
##   · 吐球：随机一行，火 / 冰各半，球从 `x = 455` 往左碾，出屏消失。
##
## 演出（与 `Zombie.cpp` 一一对应，细节见 `docs/模块/关卡5-10.md` §4）：
##   · 驾驶员：`BossSetup()` 的 `AttachReanim(REANIM_BOSS_DRIVER, Boss_head2, 28, -84)` + 缩放 1.2，
##     动作 idle / drive / laugh / death / flag → flag_loop 全按原版 rate 走；
##   · 机甲破损：`EffectedByDamage()` 跨过 4/5、1/2 阈值当帧换 damage1 / damage2 贴图；
##   · 音效 / 抖屏：踩踏与砸车的液压 / thump / `RVthrow`、入场两下 thump、抬头两下 thump、
##     入场 0.24·0.79 抖屏、几个接触点各一次 `ShakeBoard(1, 4)`；
##   · 死亡：`BossStartDeath()` 大爆炸 + 收头 → `PlayDeathAnim()` 本体（8 发小爆炸、
##     0.93 抖屏、0.99 驾驶员举旗 → flag_loop）；
##   · 未接：机甲二阶段的 `ApplyBossSmokeParticles()` 冒烟（pak 里只有 `ZamboniSmoke.xml`，
##     参数没翻译过来），以及分层渲染（`当前不做`）。

## 阶段
enum Phase {
	ENTER,
	IDLE,
	SPAWN,
	STOMP,
	BUNGEE_ENTER,
	BUNGEE_WAIT,
	BUNGEE_LEAVE,
	RV,
	HEAD_ENTER,
	HEAD_IDLE_BEFORE,
	HEAD_SPIT,
	HEAD_IDLE_AFTER,
	HEAD_LEAVE,
	DEAD,
	## `BossStartDeath()`：头收回（rate 24）那一段
	DEAD_HEAD,
	## `PlayDeathAnim()`：本体 `Zombie_boss_death`（rate 18）+ 8 发小爆炸 + 举旗
	DEAD_BODY,
}

## 动画前缀（`Zombie_boss_` + 这一段）
const ANIM_PREFIX := "Zombie_boss_"
## 召唤间隔（秒 = 原版 tick / 100）：`BossSpawnAttack()` 按阶段写 `mSummonCounter`
const SUMMON_STAGE0_MIN := 4.5
const SUMMON_STAGE0_MAX := 5.5
const SUMMON_STAGE1_MIN := 3.5
const SUMMON_STAGE1_MAX := 4.5
const SUMMON_STAGE2_MIN := 1.5
const SUMMON_STAGE2_MAX := 2.5
## 刚登场 / 砸车落地时的召唤计时（原版 `mSummonCounter = 500`）
const SUMMON_FIRST := 5.0
## 低头间隔（原版 `BossHeadAttack()` 的 `mBossHeadCounter = 4000~5000`）
const HEAD_MIN := 40.0
const HEAD_MAX := 50.0
## 蹦极间隔（原版 `mBossBungeeCounter = 4000~5000`）
const BUNGEE_MIN := 40.0
const BUNGEE_MAX := 50.0
## 踩踏间隔（原版 `mBossStompCounter = 5500~6500`）
const STOMP_MIN := 55.0
const STOMP_MAX := 65.0
## 砸车落地后才解锁踩踏（原版 `BossRVLanding()`：`mBossStompCounter = 4000`）
const STOMP_UNLOCK := 4.0
## 二阶段砸车落地后强制蹦极（原版 `mBossBungeeCounter = 6500`）
const BUNGEE_AFTER_RV := 6.5
## 低头两个待机时长（原版 500 / 300 tick）
const HEAD_IDLE_BEFORE_SECONDS := 5.0
const HEAD_IDLE_AFTER_SECONDS := 3.0
## 召唤落点（原版 `mPosX = 600`）
const SPAWN_X := 600.0
## 三阶段血量阈值（原版 `GetBodyDamageIndex()`：`mBodyHealth < 4/5` → 1、`< 1/2` → 2）
const STAGE_ONE_FRACTION := 4.0 / 5.0
const STAGE_TWO_FRACTION := 1.0 / 2.0
## 死亡时头收回的播放倍率（原版 rate 24，素材 12 fps）
const DEATH_HEAD_SPEED := 2.0
## 死亡本体（`Zombie_boss_death`）的播放倍率（原版 rate 18，素材 12 fps）
const DEATH_BODY_SPEED := 1.5
## 蹦极等最多等多久（三只都回来 / 被打死；正常约 8 秒）
const BUNGEE_WAIT_MAX := 10.0
## 僵王层级：原版 `RENDER_LAYER_TOP`（压在植物 / 僵尸之上）。
## Godot 的 `z_index` 上限 4096，而胜利白场 4095 / 奖杯 4094 要用得上，所以取 4000
const TOP_Z_INDEX := 4000
## 待机动画的播放倍率（原版 `BossPlayIdle()` 的 rate 6，素材 12 fps）
const IDLE_SPEED := 0.5
## 驾驶员 reanim（原版 `REANIM_BOSS_DRIVER`）：挂在 `Boss_head2` 上，
## `AttachReanim(..., 28, -84)` + `mOffset.m00/m11 = 1.2`，基准帧 = 第 0 帧
const DRIVER_SCENE := "res://assets/reanim/zombies/zombie_boss_driver/Zombie_boss_driver.tscn"
const DRIVER_TRACK := &"Boss_head2"
const DRIVER_OFFSET := Vector2(28.0, -84.0)
const DRIVER_SCALE := 1.2
## 驾驶员各动作的倍率（原版 rate / 素材 12 fps）
const DRIVER_IDLE_SPEED := 18.0 / 12.0
const DRIVER_DRIVE_SPEED := 36.0 / 12.0
const DRIVER_REACT_SPEED := 18.0 / 12.0
const DRIVER_FLAG_SPEED := 30.0 / 12.0
const DRIVER_FLAG_LOOP_SPEED := 17.0 / 12.0
## 机甲破损贴图（原版 `EffectedByDamage()` 的 `SetImageOverride`）：阶段 1 / 2 各一套
const DAMAGE_TRACKS_STAGE_1 := {
	&"Boss_head": "res://pak/reanim/Zombie_boss_head_damage1.png",
	&"Boss_jaw": "res://pak/reanim/Zombie_boss_jaw_damage1.png",
	&"Boss_outerarm_hand": "res://pak/reanim/Zombie_boss_outerarm_hand_damage1.png",
	&"Boss_outerarm_thumb2": "res://pak/reanim/Zombie_boss_outerarm_thumb_damage1.png",
	&"Boss_innerleg_foot": "res://pak/reanim/Zombie_boss_foot_damage1.png",
}
const DAMAGE_TRACKS_STAGE_2 := {
	&"Boss_head": "res://pak/reanim/Zombie_boss_head_damage2.png",
	&"Boss_jaw": "res://pak/reanim/Zombie_boss_jaw_damage2.png",
	&"Boss_outerarm_hand": "res://pak/reanim/Zombie_boss_outerarm_hand_damage2.png",
	&"Boss_outerarm_thumb2": "res://pak/reanim/Zombie_boss_outerarm_thumb_damage2.png",
	&"Boss_outerleg_foot": "res://pak/reanim/Zombie_boss_foot_damage2.png",
}
## 吐冰球时眼 / 嘴发光换蓝（原版 `BossHeadAttack()` 对 `Boss_eyeglow_red` / `Boss_mouthglow_red` 的覆盖）
const EYEGLOW_BLUE := "res://pak/reanim/Zombie_boss_eyeglow_blue.png"
const MOUTHGLOW_BLUE := "res://pak/reanim/Zombie_boss_mouthglow_blue.png"
## 火球要还原的那层（`mreanim` 里这两条 track 的默认图，也就是 `SetImageOverride(..., nullptr)` 之后的样子）
const EYEGLOW_RED := "res://pak/reanim/Zombie_boss_eyeglow_red.png"
const MOUTHGLOW_RED := "res://pak/reanim/Zombie_boss_mouthglow_red.png"
## 音效（原版 foley id → pak 文件）
const SOUND_HYDRAULIC := "res://pak/sounds/hydraulic.ogg"
const SOUND_HYDRAULIC_SHORT := "res://pak/sounds/hydraulic_short.ogg"
const SOUND_THUMP := "res://pak/sounds/gargantuar_thump.ogg"
const SOUND_RV_THROW := "res://pak/sounds/RVthrow.ogg"
## 死亡动画里 13 发小爆炸的归一化触发点（原版 `PlayDeathAnim()` 的 `ShouldTriggerTimedEvent`）
const DEATH_BLAST_POINTS: Array[float] = [
	0.1, 0.12, 0.15, 0.19, 0.2, 0.26, 0.3, 0.4, 0.42, 0.5, 0.58, 0.61, 0.71,
]
## 死亡收尾（原版 0.93 抖屏 + thump，0.99 驾驶员举旗）
const DEATH_FINALE_POINT := 0.93
const DEATH_FLAG_POINT := 0.99
## 抬头两个 thump 点（原版 `PHASE_BOSS_HEAD_LEAVE` 的 0.48 / 0.8）
const HEAD_LEAVE_THUMPS: Array[float] = [0.48, 0.8]
## 低头液压声（原版 `PHASE_BOSS_HEAD_ENTER` 的 0.55）
const HEAD_ENTER_HYDRAULIC_POINT := 0.55

var _zombie: Zombie = null
var _animator: ZombieAnimator = null
var _services: Dictionary = {}
var _pool: Array[StringName] = []

var _phase: Phase = Phase.ENTER
var _phase_time := 0.0
var _phase_length := 0.0
var _idle_length := 0.0
var _age := 0.0
var _vulnerable := false
var _dead := false

var _summon_left := SUMMON_FIRST
var _head_left := HEAD_MAX
var _bungee_left := -1.0
var _stomp_left := -1.0
var _stage := 0
var _applied_stage := 0
var _target_row := 0
var _target_col := 0
var _done := false
var _bungee_wait := 0.0

var _rng := RandomNumberGenerator.new()
## 驾驶员动画器（原版 `mSpecialHeadReanimID`）
var _driver: ReanimAnimator = null
## 已经换上的破损档（0 = 完好，1 / 2 = 两套伤损贴图）
var _look_stage := 0
## 本轮低头是否已经播过液压声
var _hydraulic_done := false
## 本轮抬头已经播过几个 thump（原版 0.48 / 0.8 两个点）
var _thump_done := 0
## 死亡动画里已经放过几发小爆炸
var _blast_done := 0
## 死亡收尾那一下是否已经做过（0.93 抖屏 / 0.99 举旗）
var _finale_done := false
var _flag_done := false
## 眼 / 嘴发光被换蓝前的原贴图（`{track: Texture2D}`，吐火球时写回去）
var _glow_backup: Dictionary = {}


func setup(host: Zombie) -> void:
	_zombie = host
	_rng.randomize()


## 注入战斗服务与僵王投放表（由 `BattleManager.spawn_boss()` 在入树前调）
##
## 服务键：`has_plants(row_a,row_b,col_a,col_b) -> bool`、`squish_plants(同理)`、
## `spawn_zombie(id,row,x)`、`spawn_bungee(col)`、`spawn_ball(is_fire,row)`、
## `kill_all()`、`boss_defeated()`。缺哪个就跳过那条，不抛错。
func configure(services: Dictionary, pool: Array[StringName]) -> void:
	_services = services.duplicate()
	_pool = pool.duplicate()
	## 原版构造：`mBossBungeeCounter = mBossStompCounter = -1`（没解锁），召唤 500 tick
	_bungee_left = -1.0
	_stomp_left = -1.0
	_summon_left = SUMMON_FIRST


## 入树后由 `Zombie._ready()` 调：关掉走路 / 啃食，播入场
func begin() -> void:
	if _zombie == null:
		return
	_animator = _zombie.animator as ZombieAnimator
	if _animator == null:
		Log.error("僵王：没有 ZombieAnimator，行为组件停摆")
		return
	_zombie.state = Zombie.State.STUN
	_zombie.set_eat_blocked(true)
	if _zombie.walk != null:
		_zombie.walk.set_process(false)
		_zombie.walk.set_physics_process(false)
	if _zombie.eat != null:
		_zombie.eat.set_process(false)
	_zombie.z_index = TOP_Z_INDEX
	_play("enter")
	_phase = Phase.ENTER
	_install_driver()
	_play_driver(&"idle", true, DRIVER_IDLE_SPEED)


## 挂驾驶员：原版 `BossSetup()` 把 `REANIM_BOSS_DRIVER` 挂到 `Boss_head2` 的 track 上
## （偏移 28,-84、缩放 1.2、基准帧 = 第 0 帧），之后所有驾驶员动作都由它自己的播放器走
func _install_driver() -> void:
	if _animator == null:
		return
	var driver := ReanimAnimator.new()
	driver.name = "Driver"
	if not driver.setup_scene(DRIVER_SCENE, "BossDriver", false):
		driver.free()
		return
	_animator.attach_to_track(driver, DRIVER_TRACK, DRIVER_OFFSET, DRIVER_SCALE, false)
	_driver = driver


## 驾驶员动作（动画名是 `Zombie_boss_driver_<名>`）
func _play_driver(anim: StringName, loop: bool, speed: float) -> void:
	if _driver == null:
		return
	_driver.play(StringName("Zombie_boss_driver_" + String(anim)), loop, speed)


## 这一发能不能打到僵王（`EffectedByDamage()`）：只有低头三相位
func is_vulnerable() -> bool:
	return _vulnerable and not _dead


## 受伤结算：非窗口期全免；血量封在 1（最后一下留给下一次低头）
func modify_damage(amount: int) -> int:
	if not is_vulnerable() or amount <= 0 or _zombie == null:
		return 0
	var left := _zombie.get_health()
	if left <= 1:
		return 0
	return mini(amount, left - 1)


func is_defeated() -> bool:
	return _dead


func get_phase() -> int:
	return int(_phase)


func _process(delta: float) -> void:
	if _zombie == null or not is_instance_valid(_zombie):
		return
	if not _dead and _zombie.state == Zombie.State.DIE:
		return
	_age += delta
	if not _dead:
		## 原版 `EffectedByDamage()` 挨完打当场重算破损指数，贴图当帧就换，不等下一次待机
		_refresh_stage()
		if _phase != Phase.ENTER:
			_tick_timers(delta)
		_apply_stage_look()
	_phase_time += delta
	match _phase:
		Phase.ENTER:
			## 原版 `PHASE_BOSS_ENTER`：0.24 / 0.79 两下 thump（入场跺两脚）
			if _thump_done < 2 and _phase_time >= _phase_length * (0.24 if _thump_done == 0 else 0.79):
				_thump_done += 1
				_play_sound(SOUND_THUMP)
				_call("boss_shake", [])
			if _phase_time >= _phase_length:
				_start_idle()
		Phase.IDLE:
			if _phase_time >= _idle_length:
				_choose_attack()
		Phase.SPAWN:
			if not _done and _phase_time >= _phase_length * 0.6:
				_done = true
				_spawn_contact()
			if _phase_time >= _phase_length:
				_start_idle()
		Phase.STOMP:
			if not _done and _phase_time >= _phase_length * _stomp_trigger():
				_done = true
				_stomp_contact()
			if _phase_time >= _phase_length:
				_start_idle()
		Phase.BUNGEE_ENTER:
			if not _done and _phase_time >= _phase_length * 0.4:
				_done = true
				_bungee_spawn()
			if _phase_time >= _phase_length:
				_phase = Phase.BUNGEE_WAIT
				_phase_time = 0.0
				_bungee_wait = 0.0
		Phase.BUNGEE_WAIT:
			_bungee_wait += delta
			if _bungee_wait >= BUNGEE_WAIT_MAX or _bungees_done():
				## 原版 `BossBungeeLeave()`：被黄油定住的那几只当场 `DieWithLoot()`
				_kill_buttered_bungees()
				_play("bungee_1_leave", false, 18.0 / 12.0)
				_phase = Phase.BUNGEE_LEAVE
		Phase.BUNGEE_LEAVE:
			if _phase_time >= _phase_length:
				_start_idle()
		Phase.RV:
			if not _done and _phase_time >= _phase_length * 0.65:
				_done = true
				_rv_landing()
			if _phase_time >= _phase_length:
				_start_idle()
		Phase.HEAD_ENTER:
			## 原版 `PHASE_BOSS_HEAD_ENTER`：0.55 播液压声
			if not _hydraulic_done and _phase_time >= _phase_length * HEAD_ENTER_HYDRAULIC_POINT:
				_hydraulic_done = true
				_play_sound(SOUND_HYDRAULIC)
			if _phase_time >= _phase_length:
				_start_head_idle_before()
		Phase.HEAD_IDLE_BEFORE:
			if _zombie.get_health() <= 1:
				_start_death()
			elif _phase_time >= HEAD_IDLE_BEFORE_SECONDS:
				_start_spit()
		Phase.HEAD_SPIT:
			if not _done and _phase_time >= _phase_length * 0.42:
				_done = true
				_spawn_ball()
			if _phase_time >= _phase_length:
				_start_head_idle_after()
		Phase.HEAD_IDLE_AFTER:
			if _zombie.get_health() <= 1:
				_start_death()
			elif _phase_time >= HEAD_IDLE_AFTER_SECONDS:
				## 原版 `EffectedByDamage()`：头一收就整段免疫（`mZombiePhase` 不在三个低头相位）
				_vulnerable = false
				_play("head_leave")
				_phase = Phase.HEAD_LEAVE
				_thump_done = 0
		Phase.HEAD_LEAVE:
			## 原版 `PHASE_BOSS_HEAD_LEAVE`：0.48 / 0.8 各一下 thump + 抖屏
			if _thump_done < 2 and _phase_time >= _phase_length * HEAD_LEAVE_THUMPS[_thump_done]:
				_thump_done += 1
				_play_sound(SOUND_THUMP)
				_call("boss_shake", [])
			if _phase_time >= _phase_length:
				_start_idle()
		Phase.DEAD_HEAD:
			if _phase_time >= _phase_length:
				_start_dead_body()
		Phase.DEAD_BODY:
			_tick_dead_body()
		Phase.DEAD:
			pass


func _tick_timers(delta: float) -> void:
	## 原版 `UpdateBoss()`：`mIceTrapCounter != 0` 时四个计数器全停（被冰川菇冻住就整只停摆）
	if _zombie.is_frozen():
		return
	if _summon_left > 0.0:
		_summon_left = maxf(_summon_left - delta, 0.0)
	if _head_left > 0.0:
		_head_left = maxf(_head_left - delta, 0.0)
	if _bungee_left > 0.0:
		_bungee_left = maxf(_bungee_left - delta, 0.0)
	if _stomp_left > 0.0:
		_stomp_left = maxf(_stomp_left - delta, 0.0)


## 三个阶段随血量推进（原版 `GetBodyDamageIndex()`）；只记状态，换阶段动作在待机里发
func _refresh_stage() -> void:
	var health := _zombie.get_health()
	var maximum := maxi(_zombie.get_max_health(), 1)
	var next := 0
	if health < maximum * STAGE_TWO_FRACTION:
		next = 2
	elif health < maximum * STAGE_ONE_FRACTION:
		next = 1
	_stage = next


func _start_idle() -> void:
	_phase = Phase.IDLE
	_phase_time = 0.0
	_refresh_stage()
	_play("idle", true, IDLE_SPEED)
	_idle_length = _rng.randf_range(1.0, 2.0)


## 原版 `UpdateBoss()` 的 IDLE 分支：血只剩 1 → 直接死；阶段变化 → 蹦极 / 砸车；
## 然后按「踩踏 → 低头 → 蹦极（1/4 砸车）→ 召唤」的优先级挑下一招
func _choose_attack() -> void:
	if _zombie.get_health() <= 1:
		_start_death()
		return
	if _stage != _applied_stage:
		## 原版：破损指数一变，1 阶段立刻放蹦极（`BossBungeeAttack()`）、
		## 2 阶段立刻放砸车（`BossRVAttack()`）。踩踏不在这里解锁，只在砸车落地时开
		_applied_stage = _stage
		if _stage >= 2:
			_start_rv()
		else:
			_start_bungee()
		return
	if _stomp_left == 0.0 and _find_stomp_row() >= 0:
		_start_stomp()
		return
	if _head_left == 0.0:
		_start_head_attack()
		return
	if _bungee_left == 0.0:
		## 原版 `Rand(mApp->IsAdventureMode() ? 4 : 2)`：冒险模式 1/4 砸车
		if _rng.randi_range(0, 3) == 0:
			_start_rv()
		else:
			_start_bungee()
		return
	if _summon_left == 0.0:
		_start_spawn()
		return
	_start_idle()


func _start_spawn() -> void:
	_target_row = _pick_row()
	_play("spawn_%d" % (_target_row + 1))
	_phase = Phase.SPAWN
	_done = false
	## 原版 `BossSpawnAttack()`：召唤间隔按阶段抽
	_summon_left = _summon_interval()


func _spawn_contact() -> void:
	var zombie_id: StringName = &"pvz:normal"
	if _age < 35.0:
		zombie_id = &"pvz:normal"
	elif _age < 80.0:
		zombie_id = &"pvz:cone"
	elif _age < 125.0:
		zombie_id = &"pvz:bucket"
	elif not _pool.is_empty():
		var candidates := _pool.duplicate()
		if _target_row == 0:
			candidates.erase(&"pvz:gargantuar")
		if not candidates.is_empty():
			zombie_id = candidates[_rng.randi_range(0, candidates.size() - 1)]
	_call("spawn_zombie", [zombie_id, _target_row, SPAWN_X])


func _find_stomp_row() -> int:
	var candidates: Array[int] = []
	for row in 4:
		if bool(_call("has_plants", [row, row + 1, 5, 8])):
			candidates.append(row)
	if candidates.is_empty():
		return -1
	return candidates[_rng.randi_range(0, candidates.size() - 1)]


func _start_stomp() -> void:
	_target_row = _find_stomp_row()
	if _target_row < 0:
		_start_idle()
		return
	_play("stomp_%d" % (_target_row + 1))
	_phase = Phase.STOMP
	_done = false
	_stomp_left = _rng.randf_range(STOMP_MIN, STOMP_MAX)
	## 原版 `BossStompAttack()`：抬脚那一下播 `FOLEY_HYDRAULIC_SHORT`
	_play_sound(SOUND_HYDRAULIC_SHORT)


## 原版 `PHASE_BOSS_STOMPING`：第 0~1 行 0.5、第 2~3 行 0.55 才落地
func _stomp_trigger() -> float:
	return 0.55 if _target_row >= 2 else 0.5


func _stomp_contact() -> void:
	_call("squish_plants", [_target_row, _target_row + 1, 5, 8])
	## 原版 `BossStompContact()`：`FOLEY_THUMP` + `ShakeBoard(1, 4)`
	_play_sound(SOUND_THUMP)
	_call("boss_shake", [])


func _start_bungee() -> void:
	_target_col = _rng.randi_range(0, 2)
	_play("bungee_1_enter")
	_phase = Phase.BUNGEE_ENTER
	_done = false
	_bungee_left = _rng.randf_range(BUNGEE_MIN, BUNGEE_MAX)


func _bungee_spawn() -> void:
	for index in 3:
		_call("spawn_bungee", [_target_col + index])


## 原版 `BossAreBungeesDone()`：任一只进入上升相位就收，否则等三只全都不在了
func _bungees_done() -> bool:
	var alive := 0
	for child: Node in _zombie.get_parent().get_children():
		var other := child as Zombie
		if other == null or not is_instance_valid(other) or not other.is_alive():
			continue
		if other.bungee != null and other.bungee.has_target() \
				and other.bungee.get_phase() != ZombieBungeeComponent.Phase.DONE:
			if other.bungee.get_phase() == ZombieBungeeComponent.Phase.RAISING:
				return true
			alive += 1
	return alive == 0


## 原版 `BossRVAttack()`：起点也重置蹦极计时（`mBossBungeeCounter = 4000~5000`）
func _start_rv() -> void:
	_target_row = _rng.randi_range(0, 3)
	_target_col = _rng.randi_range(0, 2)
	_bungee_left = _rng.randf_range(BUNGEE_MIN, BUNGEE_MAX)
	_play("RV_1", false, 16.0 / 12.0)
	_phase = Phase.RV
	_done = false
	## 原版 `BossRVAttack()`：举车那一下播 `FOLEY_HYDRAULIC_SHORT`
	_play_sound(SOUND_HYDRAULIC_SHORT)


## 原版 `BossRVLanding()`：压两行 × 三列、召唤重置 5 秒、解锁踩踏（只在还没解锁时）、
## 二阶段强制 6.5 秒后蹦极
func _rv_landing() -> void:
	_call("squish_plants", [_target_row, _target_row + 1, _target_col, _target_col + 2])
	_summon_left = SUMMON_FIRST
	if _stage >= 1 and _stomp_left < 0.0:
		_stomp_left = STOMP_UNLOCK
	if _stage >= 2:
		_bungee_left = BUNGEE_AFTER_RV
	## 原版 `BossRVLanding()`：`SOUND_RVTHROW` + `ShakeBoard(1, 2)`
	_play_sound(SOUND_RV_THROW)
	_call("boss_shake", [])


func _start_head_attack() -> void:
	_head_left = _rng.randf_range(HEAD_MIN, HEAD_MAX)
	_vulnerable = false
	_hydraulic_done = false
	_play("head_enter")
	_phase = Phase.HEAD_ENTER
	## 原版 `BossHeadAttack()`：低头时驾驶员进入 `anim_drive`（rate 36）
	_play_driver(&"drive", true, DRIVER_DRIVE_SPEED)


func _start_head_idle_before() -> void:
	## 原版头层在冰封 / 减速时 rate 砍半（`UpdateBoss()` 里 `mChilledCounter > 0 → 6.0`）
	_play("head_idle", true, 0.5 if _zombie.is_chilled() else 1.0)
	_phase = Phase.HEAD_IDLE_BEFORE
	_phase_time = 0.0
	_vulnerable = true


func _start_spit() -> void:
	_target_row = _rng.randi_range(0, 4)
	var fire := _rng.randi_range(0, 1) == 0
	_play("head_attack_%d" % (_target_row + 1))
	_phase = Phase.HEAD_SPIT
	_done = false
	_vulnerable = true
	# 火 / 冰只影响球的贴图；原版在 `BossHeadSpit()` 里定下来
	set_meta(&"boss_ball_fire", fire)
	## 原版 `BossHeadAttack()`：冰球把眼 / 嘴发光换成蓝色，火球换回默认（红色）那层
	_override_glow(fire)


func _spawn_ball() -> void:
	var fire := bool(get_meta(&"boss_ball_fire", true))
	_call("spawn_ball", [fire, _target_row])
	## 原版 `BossHeadSpitContact()`：吐出来那一下驾驶员 `anim_laugh`
	_play_driver(&"laugh", true, DRIVER_REACT_SPEED)


func _start_head_idle_after() -> void:
	_play("head_idle", true, 0.5 if _zombie.is_chilled() else 1.0)
	_phase = Phase.HEAD_IDLE_AFTER
	_phase_time = 0.0
	## 原版 `PHASE_BOSS_HEAD_ATTACK` 收尾：驾驶员回到 `anim_idle`（rate 18）
	_play_driver(&"idle", true, DRIVER_IDLE_SPEED)


## 原版 `BossStartDeath()`：先烧全场、销毁火球 / 冰球、放那一发大爆炸与音效，再收头（rate 24）。
## 收完由 [method _start_dead_body] 接 `PlayDeathAnim()` 的本体死亡（rate 18）。
func _start_death() -> void:
	_vulnerable = false
	_dead = true
	_call("kill_all", [])
	_call("kill_balls", [])
	## 原版 `BossStartDeath()` 第一件事：`AddTodParticle(700, 150, 400000, BOSS_EXPLOSION)`
	## + `SOUND_BOSSEXPLOSION` + `FOLEY_GARGANTUDEATH`，再收头
	_call("boss_explosion", [])
	_play("head_leave", false, DEATH_HEAD_SPEED)
	_phase = Phase.DEAD_HEAD
	_thump_done = 0
	_blast_done = 0
	_finale_done = false
	_flag_done = false


## 头收回完毕：本体死亡动画 + 驾驶员死亡（原版 `PlayDeathAnim()` 对僵王：
## `BossDie()` 先判胜、再给驾驶员播 `anim_death`）
func _start_dead_body() -> void:
	_call("boss_defeated", [])
	_play("death", false, DEATH_BODY_SPEED)
	_phase = Phase.DEAD_BODY
	_play_driver(&"death", false, DRIVER_REACT_SPEED)
	Log.info("僵王：头收回完毕，播放死亡动画 %.2f 秒" % _phase_length)


## 死亡动画里的定时事件（原版 `PlayDeathAnim()` 的 `ShouldTriggerTimedEvent`）：
## 0.26 / 0.3 / 0.4 / 0.42 / 0.5 / 0.58 / 0.61 / 0.71 各一发小爆炸；0.93 抖屏 + thump；
## 0.99 驾驶员举旗；播完就收场
func _tick_dead_body() -> void:
	var length := maxf(_phase_length, 0.001)
	var progress := _phase_time / length
	while _blast_done < DEATH_BLAST_POINTS.size():
		if progress < DEATH_BLAST_POINTS[_blast_done]:
			break
		_blast_done += 1
		_call("boss_small_explosion", [])
	if not _finale_done and progress >= DEATH_FINALE_POINT:
		_finale_done = true
		_call("boss_small_explosion", [])
		_play_sound(SOUND_THUMP)
		_call("boss_shake", [])
	if not _flag_done and progress >= DEATH_FLAG_POINT:
		_flag_done = true
		## 原版 `PlayReanim("anim_flag", PLAY_ONCE_AND_HOLD, 20, 30)`，播完（`mLoopCount > 0`）
		## 立刻切 `anim_flag_loop`（rate 17）
		_play_driver(&"flag", false, DRIVER_FLAG_SPEED)
		_death_flag_timeout()
	if _phase_time >= length:
		_phase = Phase.DEAD
		Log.info("僵王：死亡动画播完，判胜")


## 举旗动画播完切循环（原版 `anim_flag` → `mLoopCount > 0` → `anim_flag_loop`）
func _death_flag_timeout() -> void:
	var wait := 0.3
	if _driver != null:
		var length := _driver.get_animation_length(&"Zombie_boss_driver_flag")
		if length > 0.0:
			wait = length / maxf(DRIVER_FLAG_SPEED, 0.01)
	await get_tree().create_timer(wait).timeout
	if not is_instance_valid(self):
		return
	_play_driver(&"flag_loop", true, DRIVER_FLAG_LOOP_SPEED)


## 三阶段破损贴图（原版 `EffectedByDamage()`：跨过阈值那一发就换，不用等下一次待机）
func _apply_stage_look() -> void:
	if _stage <= _look_stage or _animator == null:
		return
	_look_stage = _stage
	var table: Dictionary = DAMAGE_TRACKS_STAGE_2 if _stage >= 2 else DAMAGE_TRACKS_STAGE_1
	for track: StringName in table:
		_animator.set_texture_override(track, AssetRegistry.get_texture(String(table[track])))


## 眼 / 嘴发光：冰球换蓝、火球还原（原版 `BossHeadAttack()` 的 `SetImageOverride`）
##
## 原版火球是 `SetImageOverride(..., nullptr)`；这里先把动画原本那张存一份，
## 清覆盖时写回去 —— 否则那两条 track 若不是每帧都有贴图键，会一直停在蓝色。
func _override_glow(fire: bool) -> void:
	if _animator == null:
		return
	var tracks: Array[StringName] = [&"Boss_eyeglow_red", &"Boss_mouthglow_red"]
	var blue_paths: Array[String] = [EYEGLOW_BLUE, MOUTHGLOW_BLUE]
	var red_paths: Array[String] = [EYEGLOW_RED, MOUTHGLOW_RED]
	for index in tracks.size():
		var track := tracks[index]
		if not _glow_backup.has(track):
			_glow_backup[track] = _animator.get_track_texture(track)
		if fire:
			var original := _glow_backup.get(track) as Texture2D
			if original == null:
				original = AssetRegistry.get_texture(red_paths[index])
			_animator.set_texture_override(track, original)
		else:
			_animator.set_texture_override(track, AssetRegistry.get_texture(blue_paths[index]))


## 播一条音效（pak 路径；取不到就跳过，不抛错）
func _play_sound(path: String) -> void:
	var stream := AssetRegistry.get_audio(path)
	if stream != null:
		SoundManager.play_sfx_with_pool(stream)


## 原版 `BossBungeeLeave()`：被黄油定住的蹦极当场 `DieWithLoot()`（整只消失、照常掉钱）
func _kill_buttered_bungees() -> void:
	if _zombie == null or _zombie.get_parent() == null:
		return
	for child: Node in _zombie.get_parent().get_children():
		var other := child as Zombie
		if other == null or not is_instance_valid(other) or not other.is_alive():
			continue
		if other.bungee == null or not other.is_buttered():
			continue
		other.request_loot(&"bungee_leave")
		other.die()


## 召唤间隔按当前阶段抽（原版 `BossSpawnAttack()` 的 450~550 / 350~450 / 150~250 tick）
func _summon_interval() -> float:
	match _stage:
		1:
			return _rng.randf_range(SUMMON_STAGE1_MIN, SUMMON_STAGE1_MAX)
		2:
			return _rng.randf_range(SUMMON_STAGE2_MIN, SUMMON_STAGE2_MAX)
	return _rng.randf_range(SUMMON_STAGE0_MIN, SUMMON_STAGE0_MAX)


func _play(suffix: String, loop: bool = false, speed: float = 1.0) -> void:
	_phase_time = 0.0
	_done = false
	if _animator == null:
		return
	var anim := StringName(ANIM_PREFIX + suffix)
	if not _animator.play(anim, loop, speed):
		Log.warn("僵王：动画 %s 播不出来" % anim)
		_phase_length = 0.1
		return
	_phase_length = 0.0 if loop else _animator.get_current_animation_length() / maxf(speed, 0.01)
	_phase = _phase_from_anim(suffix)


## `_play` 只认动画名；相位由调用方在同一帧覆盖，这里给 `.5` 之类的中途切换留一个兜底
func _phase_from_anim(_suffix: String) -> Phase:
	return _phase


func _pick_row() -> int:
	var rows := 5
	if _zombie != null:
		var map := _zombie.find_battle_map()
		if map != null:
			rows = maxi(map.rows, 1)
	return _rng.randi_range(0, rows - 1)


func _call(key: String, args: Array) -> Variant:
	var callable: Callable = _services.get(key, Callable())
	if callable.is_valid():
		return callable.callv(args)
	return null
