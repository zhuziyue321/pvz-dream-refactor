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
## 演出差异（`docs/模块/关卡5-10.md` 登记）：
##   · 机甲破损的贴图替换（head_damage / jaw_damage…）未接，阶段只影响行为；
##   · 死亡演「头收回 1.83 秒 + `Zombie_boss_death` 5.89 秒」两段（原版中间只夹一帧待机）；
##   · 开死亡演出那一发的爆炸粒子与音效已接（[BossParticles.explode]），其余
##     液压 / thump / 破损烟雾粒子仍未接。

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
	if _dead or _zombie == null or not is_instance_valid(_zombie):
		return
	if _zombie.state == Zombie.State.DIE:
		return
	_age += delta
	if _phase != Phase.ENTER:
		_tick_timers(delta)
	_phase_time += delta
	match _phase:
		Phase.ENTER:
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
		Phase.HEAD_LEAVE:
			if _phase_time >= _phase_length:
				_start_idle()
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


## 原版 `PHASE_BOSS_STOMPING`：第 0~1 行 0.5、第 2~3 行 0.55 才落地
func _stomp_trigger() -> float:
	return 0.55 if _target_row >= 2 else 0.5


func _stomp_contact() -> void:
	_call("squish_plants", [_target_row, _target_row + 1, 5, 8])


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


## 原版 `BossRVLanding()`：压两行 × 三列、召唤重置 5 秒、解锁踩踏（只在还没解锁时）、
## 二阶段强制 6.5 秒后蹦极
func _rv_landing() -> void:
	_call("squish_plants", [_target_row, _target_row + 1, _target_col, _target_col + 2])
	_summon_left = SUMMON_FIRST
	if _stage >= 1 and _stomp_left < 0.0:
		_stomp_left = STOMP_UNLOCK
	if _stage >= 2:
		_bungee_left = BUNGEE_AFTER_RV


func _start_head_attack() -> void:
	_head_left = _rng.randf_range(HEAD_MIN, HEAD_MAX)
	_vulnerable = false
	_play("head_enter")
	_phase = Phase.HEAD_ENTER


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


func _spawn_ball() -> void:
	var fire := bool(get_meta(&"boss_ball_fire", true))
	_call("spawn_ball", [fire, _target_row])


func _start_head_idle_after() -> void:
	_play("head_idle", true, 0.5 if _zombie.is_chilled() else 1.0)
	_phase = Phase.HEAD_IDLE_AFTER
	_phase_time = 0.0


## 原版 `BossStartDeath()` + `PlayDeathAnim()`：头收回（rate 24）→ 本体 `anim_death`（rate 18）
## → `BossDie()` 判胜。开演先烧掉全场僵尸、销毁场上的火球 / 冰球
func _start_death() -> void:
	_vulnerable = false
	_dead = true
	_phase = Phase.DEAD
	_call("kill_all", [])
	_call("kill_balls", [])
	## 原版 `BossStartDeath()` 第一件事：`AddTodParticle(700, 150, 400000, BOSS_EXPLOSION)`
	## + `SOUND_BOSSEXPLOSION` + `FOLEY_GARGANTUDEATH`，再收头
	_call("boss_explosion", [])
	_play("head_leave", false, DEATH_HEAD_SPEED)
	var head_length := _phase_length
	await get_tree().create_timer(head_length).timeout
	if not is_instance_valid(self) or not is_instance_valid(_zombie):
		return
	_play("death", false, DEATH_BODY_SPEED)
	var body_length := _phase_length
	Log.info("僵王：头收回完毕，播放死亡动画 %.2f 秒" % body_length)
	await get_tree().create_timer(body_length).timeout
	if not is_instance_valid(self) or not is_instance_valid(_zombie):
		return
	_call("boss_defeated", [])
	Log.info("僵王：死亡动画播完，判胜")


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
