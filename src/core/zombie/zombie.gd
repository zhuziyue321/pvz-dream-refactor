class_name Zombie
extends Entity
## 一只僵尸：`ZombieDef`（`zombie` 表里的 `pvz:<类型>`）+ `ZombieAnimator` + 本体血量。
##
## 建法（不要 `Zombie.new()` 之后自己接动画）：
##   var zombie := ZombieRegistry.create_zombie(ModLoader.registries, &"pvz:cone")
##   add_child(zombie)          ## 入树后自动朝左、播 `walk`
##   zombie.set_cell(2)         ## 僵尸只占行（列恒为 -1）
##
## 行为边界（白天五种已接完）：走路（`ZombieWalkComponent`）/ 啃食（`ZombieEatComponent`）/
## 动画切换 / 本体血量 + 头盔护盾与掉部件 / **掉头后的临界（残血流失，`ZombieCriticalValueComponent`）** /
## 进屋判负 / 倒地演出后消失 归这里；
## 撑杆跳另有 `ZombieVaultComponent`，旗帜另有旗杆挂件。
## 冰车 / 巨人 / 蹦极等其它场景的特殊行为还没移植。
##
## 朝向：僵尸原画朝左（`_native_facing() = -1`），所以默认 `facing = -1` 是**不镜像**；
## `set_facing(1)`（掉头往右跑）才翻。与植物正好相反，别按植物那套写。

## 走进房子（原版 `Board::ZombiesWon()` 的触发点）：由行走组件到 `BOARD_EDGE` 时发一次
signal reached_house()

## 原版 `Zombie::PlayDeathAnim()` 的倒地帧率：普通僵尸 `RandRangeFloat(24.0, 30.0)`
## （数据表 `death_rate` 覆盖定速类型，见 `ZombieDef.death_rate`）
const DEATH_ANIM_RATE_MIN := 24.0
const DEATH_ANIM_RATE_MAX := 30.0
## 原版 `PlayDeathAnim()` 的 `theBlendTime = 20`：换倒地动作前混 20 个动画帧
##
## 不混的话，走路循环到一半直接切倒地第 0 帧，手 / 脚 / 头会在一帧内平移十几像素。
const DEATH_BLEND_FRAMES := 20.0
## 原版 `Zombie::UpdateDeath()`：倒地动画播完 `mZombieFade = 100`（tick）后 `DieNoLoot()`；按秒存
const DEATH_FADE_SECONDS := 1.0
## 原版 `DrawReanim()` 的 `alpha = 255 * mZombieFade / 10`：只有最后 10 tick（0.1 秒）在淡出
const DEATH_FADE_ALPHA_SECONDS := 0.1
## 动画信号兜底：倒地时长之外多留这么多秒，免得信号丢了留个不动的尸体
const DIE_FALLBACK_MARGIN := 0.5

## 原版 `LawnMoweredZombie.reanim` 的 8 帧（`mAnimRate = 8` → 每帧 0.125 秒）：
## 被碾后本体只做变换（翻滚 + 位移 + 缩扁），播完即 `DieWithLoot()`；
## 这里用同一组关键帧插值本体 transform，不额外换贴图。
const MOW_FRAME_SECONDS := 1.0 / 8.0
const MOW_OFFSETS: Array[Vector2] = [
	Vector2(0.0, 0.0), Vector2(70.8, -7.9), Vector2(134.9, 22.8),
	Vector2(172.5, 82.9), Vector2(175.5, 92.2), Vector2(178.7, 101.4),
	Vector2(181.8, 110.6), Vector2(184.9, 119.8),
]
const MOW_ROTATIONS: Array[float] = [0.0, 0.569, 1.138, 1.707, 1.707, 1.707, 1.707, 1.707]
const MOW_SCALES: Array[Vector2] = [
	Vector2(1.001, 1.0), Vector2(0.999, 0.999), Vector2(0.999, 0.999),
	Vector2(1.0, 1.0), Vector2(0.815, 1.010), Vector2(0.631, 1.020),
	Vector2(0.447, 1.031), Vector2(0.263, 1.042),
]

## 原版逻辑帧率：`mAnimTicksPerFrame` 是「每动画帧占几个逻辑 tick」
const LOGIC_TICKS_PER_SECOND := 100.0
## R2GA 转出来的动画按 reanim 的 12 fps 生成（`.tres` 的 `step = 1/12`）：
## 原版 `mAnimRate` 是「每秒动画帧数」，换算成播放倍率要除以它。
const REANIM_FPS := 12.0
## 原版 `UpdateAnimSpeed()`：普通僵尸吃的时候 `ApplyAnimRate(36.0)`
const EAT_ANIM_RATE := 36.0
## 原版走路 `mAnimTicksPerFrame`：`mVelX < 0.3` 时 12 tick/帧，否则 15
const WALK_TICKS_PER_FRAME_SLOW := 12.0
const WALK_TICKS_PER_FRAME_FAST := 15.0
## 原版 `Zombie::UpdateDamageStates()` / `GetBodyDamageIndex()` 的两档阈值：
## 掉胳膊 `< 2/3`、掉头 `< 1/3`，都是整数除法口径（判阈走 `is_body_below()`）

## 原版 `Zombie::ApplyChill(true)`：`mChilledCounter = 1000` tick = 10 秒
const CHILL_SECONDS := 10.0
## 原版 `Zombie::GetZombieRect()` 的默认框（相对僵尸原点；其余僵尸类型共用这一份）
const ZOMBIE_RECT := Rect2(36.0, 0.0, 42.0, 115.0)
## 伤害数字的层级偏移：压在本行僵尸之上、下一行实体之下（行步长 50）
const DAMAGE_NUMBER_Z_OFFSET := 2
## 掉胳膊：原版 `SetupReanimForLostArm()` 按类型分支 —— 只藏**下臂和手**，
## 大臂留着并把贴图换成断口（同函数 `SetImageOverride(..., IMAGE_REANIM_ZOMBIE_*_UPPER2)`）。
## 表字段：`hidden` 要藏的前缀 / `upper` 留下的大臂 track / `upper_broken` 断口贴图 /
## `particle` 手臂粒子出生点 track（原版 `GetTrackPosition()`）。
const LOST_ARM_DEFAULT := {
	"hidden": [&"Zombie_outerarm_lower", &"Zombie_outerarm_hand"],
	"upper": &"Zombie_outerarm_upper",
	"upper_broken": "res://pak/reanim/Zombie_outerarm_upper2.png",
	"particle": &"Zombie_outerarm_lower",
}
## 撑杆跳僵尸的掉胳膊分支（节点名带 `polevaulter` 前缀）
const LOST_ARM_POLE_VAULTER := {
	"hidden": [&"Zombie_polevaulter_outerarm_lower", &"Zombie_outerarm_hand"],
	"upper": &"Zombie_polevaulter_outerarm_upper",
	"upper_broken": "res://pak/reanim/Zombie_polevaulter_outerarm_upper2.png",
	"particle": &"Zombie_polevaulter_outerarm_lower",
}
## 掉头：原版 `SetupReanimForLostHead()` 的 `anim_head` / `anim_hair` / `anim_tongue`
const LOST_HEAD_PREFIXES: Array[StringName] = [
	&"Anim_head",
	&"Anim_hair",
	&"Anim_tongue",
]
## 头盔 / 护盾部件：原版 `AttachHelmet()` / `AttachShield()` 的 track 名
const GEAR_TRACKS := {
	&"cone": &"Anim_cone",
	&"bucket": &"Anim_bucket",
	&"door": &"Anim_screendoor",
}
## 铁网门掉了要藏的门 / 门手臂（原版 `DetachShield()` → `ShowDoorArms(false)`）
const DOOR_HIDDEN: Array[StringName] = [
	&"Anim_screendoor", &"Zombie_innerarm_screendoor",
	&"Zombie_outerarm_screendoor", &"Zombie_innerarm_screendoor_hand",
]
## 门掉了要放出来的普通手臂（原版 `ShowDoorArms(false)`）
const DOOR_NORMAL_ARMS: Array[StringName] = [
	&"Zombie_outerarm_hand", &"Zombie_outerarm_lower",
	&"Zombie_outerarm_upper", &"Anim_innerarm",
]
## 旗帜僵尸的旗杆（原版 `AttachReanim` 到 `Zombie_flaghand`）
const FLAG_POLE_SCENE := "res://assets/reanim/zombies/zombie_flagpole/Zombie_flagpole.tscn"
const FLAG_HAND_TRACK := &"Zombie_flaghand"
## 撑杆跳落地后要藏掉的杆（原版 post-vault 不再画 `mHasObject`）
const VAULT_POLE_TRACKS: Array[StringName] = [
	&"Zombie_polevaulter_pole", &"Zombie_polevaulter_pole2",
]
## 撑杆跳起跳动画倍率（原版 `ApplyAnimRate(24.0)` → 24 / 12 fps）
const JUMP_ANIM_SPEED := 2.0

## 烧死的阈值（原版 `Zombie::ApplyBurn()`）：**总血量**（本体 + 头盔 + 护盾 + 飞行）
## ≥ 1800 的僵尸只吃 1800 点伤害，其余无视剩余血量直接烧死
const BURN_DAMAGE := 1800
## 烧死后的炭黑尸体（原版 `Zombie::ApplyBurn()` 的 `REANIM_ZOMBIE_CHARRED*` 分支）
const CHARRED_SCENE := "res://assets/reanim/zombies/zombie_charred/Zombie_charred.tscn"
const CHARRED_SCENES := {
	&"pvz:imp": "res://assets/reanim/zombies/zombie_charred_imp/Zombie_charred_imp.tscn",
	&"pvz:digger": "res://assets/reanim/zombies/zombie_charred_digger/Zombie_charred_digger.tscn",
	&"pvz:zamboni": "res://assets/reanim/zombies/zombie_charred_zamboni/Zombie_charred_zamboni.tscn",
	&"pvz:catapult": "res://assets/reanim/zombies/zombie_charred_catapult/Zombie_charred_catapult.tscn",
	&"pvz:gargantuar": "res://assets/reanim/zombies/zombie_charred_gargantuar/Zombie_charred_gargantuar.tscn",
	&"pvz:redeye_gargantuar": "res://assets/reanim/zombies/zombie_charred_gargantuar/Zombie_charred_gargantuar.tscn",
}
## 炭黑尸体的基准落点（原版 `mPosX + 22, mPosY - 10`）与按类型的修正
const CHARRED_OFFSET := Vector2(22.0, -10.0)
const CHARRED_OFFSETS := {
	&"pvz:imp": Vector2(-6.0, 0.0),
	&"pvz:zamboni": Vector2(61.0, -16.0),
	&"pvz:catapult": Vector2(-36.0, -20.0),
	&"pvz:gargantuar": Vector2(-15.0, -10.0),
	&"pvz:redeye_gargantuar": Vector2(-15.0, -10.0),
}
## R2GA 场景里「整条 reanim 时间轴」的内联动画名（碎落 / 眨眼都在里面）
const CHARRED_ANIMATION := &"ALL_ANIMS"
## 炭黑尸体播完后的停留 / 淡出秒数：原版不主动淡出，这里避免残渣一直堆在草坪上
const CHARRED_HOLD_SECONDS := 1.2
const CHARRED_FADE_SECONDS := 0.5

## 僵尸的当前行为状态（动画与互斥口径；位移 / 啃食由组件推进）
enum State {
	WALK,
	EAT,
	VAULT,
	MOWERED,
	DIE,
}

## 动画状态名（`Entity.anim_state` 的键）：与行为 `State` 同名，但维度不同 ——
## 这里只决定「画面播哪一段」，行为状态仍归上面的 `state`（红线 6）
const ANIM_WALK := &"walk"
const ANIM_EAT := &"eat"
const ANIM_VAULT := &"vault"
const ANIM_DIE := &"die"

## 本只在注册表里的定义（`setup()` 成功后才有）
var definition: ZombieDef = null
## 这只出自第几波（原版 `mFromWave`；1 起，0 = 非波次生成 / 未知）
##
## 原版拿它算「本波还剩多少血」（`Board::TotalZombiesHealthInWave()`），
## 波次提前发波的判据读这个数（见 `BattleFlow._apply_wave_skip()`）。
var from_wave: int = 0
## 当前行为状态
var state: State = State.WALK
## 行走组件（速度 / 进屋）
var walk: ZombieWalkComponent = null
## 啃食组件（找目标 / 咬 / 切动画）
var eat: ZombieEatComponent = null
## 撑杆跳组件（只有 `pvz:pole_vaulter` 会建）
var vault: ZombieVaultComponent = null
## 受击闪白 / 护甲回弹组件（三层计时器，状态只存组件里）
var hit_flash: ZombieHitFlashComponent = null
## 临界值组件（本体血量 < 1/3 掉头后的残血流失；阈值 / 进入状态只存组件里）
var critical: ZombieCriticalValueComponent = null

## 头盔 / 护盾的血量与上限（原版 `mHelmHealth` / `mShieldHealth`；0 = 已经掉了或本来没有）
var helmet_health := 0
var helmet_max_health := 0
var shield_health := 0
var shield_max_health := 0

## 冰冻剩余秒数（原版 `mChilledCounter`；> 0 时走路 / 啃食 / 动画都砍半）
var _chill_left := 0.0

## 是否已经进屋（信号只发一次）
var _house_reached := false
## 是否还留着胳膊 / 头（原版 `mHasArm` / `mHasHead`；掉过就不再掉）
var _has_arm := true
var _has_head := true
## 撑杆跳是否已跳过一次（原版 `PHASE_POLEVAULTER_POST_VAULT`）
var _vaulted := false
## 是否已被推车碾到（状态单独存一份，避免同一帧多次 `mow_down()`）
var _mowed := false
## 是否已经被烧过（原版 `mZombieBurnt`：同一只只烧一次，活下来的也不再变炭黑）
var _burned := false
## 倒地动画播完后的尸体淡出（原版 `mZombieFade`）：剩余 tick 数
var _death_fade_left := 0.0
## 淡出是否已经开始（`_dispose()` 只放行一次由 `Entity` 保证，这里只管别重复开）
var _death_fade_started := false
var _mow_elapsed := 0.0
var _mow_start_pos := Vector2.ZERO
var _mow_start_scale := Vector2.ONE
## 走路动作的 `_ground` 轨道数据缓存（角色 → `{distance, frames}`；空字典 = 没有这条轨道）
var _ground_metrics_cache: Dictionary = {}


## 装配：`ZombieDef` → 身份 / 血量（`ZombieDef.body_health`，不含头盔护盾）+ 动画
func setup(def: ZombieDef) -> bool:
	if def == null:
		Log.error("Zombie：僵尸定义为空，无法装配实体")
		return false
	if def.id == &"":
		Log.error("Zombie：僵尸定义缺 id（%s），装配被拒绝" % def.display_name)
		return false
	definition = def
	## 护盾 / 头盔是本体之外的两条血条（原版 `TakeDamage()` 的扣除顺序：盾 → 盔 → 本体）
	shield_health = def.shield_health
	shield_max_health = def.shield_health
	helmet_health = def.helmet_health
	helmet_max_health = def.helmet_health
	var ok := _setup_entity(def.id, def.display_name, def.body_health)
	if ok:
		set_faction(Entity.Faction.ZOMBIE)
		_setup_behavior()
	return ok


## 建行为组件（行走 / 啃食）：只创建、不入树由 `setup()` 的 `add_child()` 完成
##
## 状态仍只存本类（`state`）：组件负责推进与判定，动画切换走 `play_walk()` / `play_eat()`，
## 免得「宿主一套状态 + 组件一套状态」（红线 6）。
func _setup_behavior() -> void:
	walk = ZombieWalkComponent.new()
	walk.name = "WalkComponent"
	add_child(walk)
	walk.setup(self, definition)

	eat = ZombieEatComponent.new()
	eat.name = "EatComponent"
	add_child(eat)
	eat.setup(self)

	if definition.is_pole_vaulter():
		vault = ZombieVaultComponent.new()
		vault.name = "VaultComponent"
		add_child(vault)
		vault.setup(self)

	## 动画已经在 `_setup_entity()` 里挂好，这里只接计时器；它排在 Animator 之后，
	## 每帧由它的 `_process()` 在播放器推进完再写闪白 / 回弹参数
	hit_flash = ZombieHitFlashComponent.new()
	hit_flash.name = "HitFlashComponent"
	add_child(hit_flash)
	hit_flash.setup(self)

	## 临界值与掉头同一刻开始：组件只按血量判阈并推进残血流失，
	## 掉部件的贴图 / 粒子仍归 `_update_damage_states()`
	critical = ZombieCriticalValueComponent.new()
	critical.name = "CriticalValueComponent"
	add_child(critical)
	critical.setup(self)


## 登记僵尸动画状态：走 / 啃 / 跳 / 倒地（`Entity._setup_entity()` 调，此时播放器已就绪）
##
## 走路角色（撑杆跳 `run` → 落地 `walk`）与倍率（`_ground` 轨道 / 冰冻）都写 `Callable`：
## 状态机在每次真正切过去时现算。倒地是终态，播完停在末帧，不许普通切换盖掉。
func _setup_animation_states() -> void:
	if anim_state == null:
		return
	anim_state.register(ANIM_WALK, Callable(self, "_state_walk_role"), true,
			Callable(self, "_walk_anim_speed"))
	anim_state.register(ANIM_EAT, ZombieDef.ROLE_EAT, true,
			Callable(self, "_eat_anim_speed"))
	anim_state.register(ANIM_VAULT, ZombieDef.ROLE_JUMP, false, JUMP_ANIM_SPEED)
	anim_state.register(ANIM_DIE, ZombieDef.ROLE_DIE, false,
			Callable(self, "_die_anim_speed"), &"", true)


## 状态机要的走路角色（撑杆跳过之前 `run`）
func _state_walk_role() -> StringName:
	return get_walk_role()


## 僵尸播放器：`ZombieAnimator`（角色别名走 `ZombieDef` + 部件遮罩 + 手动推进）
func _create_animator() -> ReanimAnimator:
	var zombie_animator := ZombieAnimator.new()
	if not zombie_animator.setup(definition):
		zombie_animator.free()
		return null
	return zombie_animator


## 影子参数：原版 `Zombie::DrawShadow()` / `HasShadow()` 的偏移、缩放与无影子类型，
## 见 `ShadowProfile`；冰车 / 投石车 / 僵王本来就没有影子。
func _shadow_profile() -> ShadowProfile:
	return ShadowProfile.for_zombie(id)


## 僵尸原画朝左：`facing = -1` 时不镜像，掉头朝右才翻
func _native_facing() -> int:
	return -1


## 同一行内僵尸压在植物(10)之上、小推车(40)之下（Dream：`row * 50 + 30`）
func _z_index_offset() -> int:
	return 30


func _ready() -> void:
	super()
	set_facing(-1)
	if definition != null:
		play_walk()
		_install_flag_pole()


## 旗帜僵尸：把旗杆场景挂到 `Zombie_flaghand` 上（原版 `AttachReanim`，偏移 0,0）
func _install_flag_pole() -> void:
	if not definition.has_flag_pole() or animator == null:
		return
	var pole := AssetRegistry.instantiate(FLAG_POLE_SCENE)
	if pole is Node2D:
		(animator as ZombieAnimator).attach_to_track(pole as Node2D, FLAG_HAND_TRACK)
	else:
		Log.warn("Zombie：旗杆场景不是 Node2D（%s）" % FLAG_POLE_SCENE)


## 冰冻只做计时：速度 / 动画倍率由各组件与 `_walk_anim_speed()` / `_eat_anim_speed()` 现算
func _process(delta: float) -> void:
	if state == State.MOWERED:
		_advance_mowed(delta)
		return
	if state == State.DIE:
		_advance_death_fade(delta)
		return
	if _chill_left <= 0.0:
		return
	_chill_left = maxf(_chill_left - delta, 0.0)
	if _chill_left <= 0.0 and state != State.DIE:
		_refresh_anim_speed()


#region 动画 / 状态
## 行走（循环）：默认状态，出场就播；播放倍率按原版走路帧率换算
func play_walk() -> bool:
	if state == State.DIE:
		return false
	state = State.WALK
	return play_state(ANIM_WALK)


## 现在走路该播哪个角色：撑杆跳过之前是 `run`（原版 `ZombieInitialize()` 的 `anim_run`），
## 落地后 `_vaulted = true`，改播不带杆的 `walk`
func get_walk_role() -> StringName:
	if definition != null and definition.is_pole_vaulter() and not _vaulted:
		return ZombieDef.ROLE_RUN
	return ZombieDef.ROLE_WALK


## 某个走路角色的 `_ground` 轨道数据：`{distance, frames}`，没有这条轨道时是空字典
##
## 原版 `Reanimation::GetTrackVelocity("_ground")` 与 `UpdateAnimSpeed()` 的 ground 分支
## 读的是同一条轨道：行走速度（`ZombieWalkComponent`）与走路动画帧率（`_walk_anim_speed()`）
## 必须用同一份数据，脚才踩得住草地。按角色缓存，动画资源是共享的、算一次就够。
func get_ground_metrics(role: StringName) -> Dictionary:
	if _ground_metrics_cache.has(role):
		return _ground_metrics_cache[role]
	var metrics: Dictionary = {}
	if animator != null and definition != null:
		metrics = animator.get_ground_metrics(definition.get_animation_name(role))
	_ground_metrics_cache[role] = metrics
	return metrics


## 啃食（循环）：啃植物时切过去；伤害结算由 `ZombieEatComponent` 每 4 tick 结一次
func play_eat() -> bool:
	if state == State.DIE:
		return false
	state = State.EAT
	return play_state(ANIM_EAT)


## 开始啃（已在啃或已死时忽略）
func start_eating() -> void:
	if state == State.WALK:
		play_eat()


## 目标没了 / 走开：切回走路（已在走或已死时忽略）
func stop_eating() -> void:
	if state == State.EAT:
		play_walk()


func is_eating() -> bool:
	return state == State.EAT


## 现在能不能被行走组件推进：活着、不啃、不在撑杆跳腾空（原版 `ZombieNotWalking()`）
func can_walk() -> bool:
	return is_alive() and state != State.EAT and state != State.VAULT \
			and state != State.MOWERED


## 撑杆跳起跳（由 `ZombieVaultComponent` 调）：宿主只切状态 + 播跳跃动画
func start_vault() -> void:
	if state == State.DIE or _vaulted:
		return
	state = State.VAULT
	play_state(ANIM_VAULT)


## 撑杆跳落地：掉杆、藏杆、收回普通攻击框，回到走路
func finish_vault() -> void:
	if _vaulted:
		return
	_vaulted = true
	var zombie_animator := animator as ZombieAnimator
	if zombie_animator != null:
		zombie_animator.add_hidden_prefixes(VAULT_POLE_TRACKS)
	ZombieParticles.drop_pole(self)
	play_walk()


func has_vaulted() -> bool:
	return _vaulted


## 撑杆跳起跳前用宽框 `Rect(-29, 0, 70, 115)`，落地后与普通僵尸一样
func get_attack_rect() -> Rect2:
	if definition != null and definition.is_pole_vaulter() and not _vaulted:
		return definition.vault_rect
	return ZombieEatComponent.ATTACK_RECT


## 走路动画倍率：原版 `Zombie::UpdateAnimSpeed()`
##
## 走路动画带 `_ground` 轨道时（普通 / 旗帜 / 撑杆跳…全部都是），帧率由 `mVelX` 反算
## （`ZombieWalkComponent.get_anim_rate()`），和行走速度吃同一份轨道数据；没有轨道时才退回
## `mAnimTicksPerFrame`（数据表给了就用，没给走 `PickRandomSpeed()` 的默认分支：
## `mVelX < 0.3` 走 12 tick/帧，否则 15）。冰冻再砍半。
func _walk_anim_speed() -> float:
	var rate := walk.get_anim_rate() if walk != null else 0.0
	if rate <= 0.0:
		var mvelx := walk.speed if walk != null else ZombieDef.DEFAULT_WALK_SPEED_MIN
		var ticks_per_frame := WALK_TICKS_PER_FRAME_SLOW
		if definition != null and definition.ticks_per_frame > 0:
			ticks_per_frame = float(definition.ticks_per_frame)
		elif mvelx >= 0.3:
			ticks_per_frame = WALK_TICKS_PER_FRAME_FAST
		rate = LOGIC_TICKS_PER_SECOND / ticks_per_frame
	if is_chilled():
		rate *= 0.5
	return rate / REANIM_FPS


## 啃食动画倍率：原版普通僵尸吃的时候是固定 36 fps（冰冻减半）
func _eat_anim_speed() -> float:
	return EAT_ANIM_RATE * (0.5 if is_chilled() else 1.0) / REANIM_FPS


## 倒地动画倍率：原版 `PlayDeathAnim()` 的 `aDeathAnimRate`（默认 24~30 fps）
func _die_anim_speed() -> float:
	return get_death_anim_rate() / REANIM_FPS


## 这次倒地该用多少 fps：数据表给了按类型，没给就照原版在 24~30 里随机抽
func get_death_anim_rate() -> float:
	if definition != null and definition.death_rate > 0.0:
		return definition.death_rate
	return randf_range(DEATH_ANIM_RATE_MIN, DEATH_ANIM_RATE_MAX)


## 动画倍率变了（冰冻开始 / 结束）：按当前状态重播一遍，让新倍率生效
##
## 走 `replay()` 而不是 `play_walk()/play_eat()`：状态名没变，只需要重新解析 Callable 倍率，
## 不该触发「状态变了」的信号。只动走 / 吃两段：跳跃与倒地中途重播会重新计动画。
func _refresh_anim_speed() -> void:
	if anim_state == null:
		return
	if not (anim_state.is_in_state(ANIM_WALK) or anim_state.is_in_state(ANIM_EAT)):
		return
	anim_state.replay()
#endregion


#region 被推车碾
## 被小推车碾到（原版 `Zombie::MowDown()`）：停行为 → 打飞盾 / 盔 → 播完 8 帧翻滚再 `die()`。
##
## 原版把 `REANIM_LAWN_MOWERED_ZOMBIE` 的空 locator 轨道叠在本体动画上，
## 这里直接用同一组关键帧插值本体 transform（见文件头常量），演出口径一致、不改贴图。
##
## 影子不藏：原版 `HasShadow()` 没有排除 `PHASE_ZOMBIE_MOWERED`，影子要留在原地到
## `DieWithLoot()` 整只消失（`DrawShadow()` 只挡了 ZOMBIES_WON 与烧死）。
func mow_down() -> bool:
	if _death_started or _mowed or is_boss():
		return false
	_mowed = true
	state = State.MOWERED
	set_death_cause(&"mower")
	if walk != null:
		walk.passive = true
	if eat != null:
		eat.set_process(false)
	if vault != null:
		vault.set_process(false)
	if hit_flash != null:
		hit_flash.set_process(false)
	_drop_gear_for_mow()
	_freeze_shadow_in_place()
	_mow_elapsed = 0.0
	_mow_start_pos = position
	_mow_start_scale = scale
	return true


## 原版翻滚只改本体 reanim 的 overlay，`mPosX` 不动 —— 影子（`DrawShadow()` 按 `mPosX` 画）
## 留在被碾的位置，不跟着身体滚。本作翻滚改的是节点 transform，影子是子节点会被一起带走，
## 所以这里把它提到世界坐标定住（`top_level`：位置 / 旋转 / 缩放都不再跟父节点）。
func _freeze_shadow_in_place() -> void:
	if shadow == null:
		return
	var world := shadow.global_transform
	shadow.top_level = true
	shadow.global_transform = world


## 原版 `MowDown()` 在起翻滚前先 `DropShield(0)` / `DropHelm(0)`：盾和头盔带粒子飞出去落地，
## 不跟身体一起翻。只对**真戴着**的那层调，`_drop_shield()` 会无条件改门手臂的显隐。
##
## 原版这句里还有 `DropFlag()`（旗杆飞出去）与 `PogoBreak(0)`；本作旗杆是挂在
## `Zombie_flaghand` 上的子场景、没有落地演出，撑杆跳也没有弹簧杆，都还没接。
func _drop_gear_for_mow() -> void:
	if definition == null:
		return
	if shield_health > 0 and definition.shield_kind != &"":
		var shield_index := _damage_index(shield_health, shield_max_health)
		shield_health = 0
		_drop_shield(shield_index)
	if helmet_health > 0 and definition.helmet_kind != &"":
		var helm_index := _damage_index(helmet_health, helmet_max_health)
		helmet_health = 0
		_drop_helm(helm_index)


func _advance_mowed(delta: float) -> void:
	_mow_elapsed += delta
	var progress := clampf(_mow_elapsed / MOW_FRAME_SECONDS, 0.0,
			float(MOW_OFFSETS.size() - 1))
	var index := floori(progress)
	var next_index := mini(index + 1, MOW_OFFSETS.size() - 1)
	var weight := progress - float(index)
	position = _mow_start_pos + MOW_OFFSETS[index].lerp(MOW_OFFSETS[next_index], weight)
	rotation = lerpf(MOW_ROTATIONS[index], MOW_ROTATIONS[next_index], weight)
	var from_scale := MOW_SCALES[index]
	var to_scale := MOW_SCALES[next_index]
	scale = Vector2(
		_mow_start_scale.x * lerpf(from_scale.x, to_scale.x, weight),
		_mow_start_scale.y * lerpf(from_scale.y, to_scale.y, weight),
	)
	## 原版是 `REANIM_PLAY_ONCE_AND_HOLD`：8 帧按 8 fps 走满 1.0 秒，末帧一直停到
	## `mLoopCount > 0` 才 `DieWithLoot()`（`UpdateMowered()`）。所以这里按**帧数**收尾，
	## 不是按「最后一帧的起点」——最后 1/8 秒是定格，别提前把僵尸抹掉。
	if _mow_elapsed >= MOW_FRAME_SECONDS * float(MOW_OFFSETS.size()):
		die()


func is_mowed() -> bool:
	return _mowed
#endregion


#region 冰冻
## 冰冻（原版 `ApplyChill(true)`）：走路 / 啃食速度与动画都砍半，持续 10 秒，重复命中刷新时长
func apply_chill(seconds: float = CHILL_SECONDS) -> void:
	var was_chilled := is_chilled()
	_chill_left = maxf(_chill_left, maxf(seconds, 0.0))
	if not was_chilled:
		## 原版 `ApplyChill(true)` 首次命中把三层受击计数都写成 25
		if hit_flash != null:
			hit_flash.flash_all()
		_refresh_anim_speed()


func is_chilled() -> bool:
	return _chill_left > 0.0


## 冰冻减速倍率（走路 / 啃食间隔都乘它）
func get_chill_speed_factor() -> float:
	return 0.5 if is_chilled() else 1.0


## 碰撞用的僵尸矩形（原版 `mZombieRect`）：圆心 / 矩形判定都问这里，别在组件里各写一份
func get_zombie_rect() -> Rect2:
	return Rect2(position + ZOMBIE_RECT.position, ZOMBIE_RECT.size)
#endregion


#region 燃烧
## 原版 `Zombie::ApplyBurn()`：樱桃炸弹 / 火爆辣椒 / 火焰豌豆的「烧死」口径
##
## 和普通扣血的差别（这是伤害语义，不是数值）：
##   · 总血量（本体 + 头盔 + 护盾）≥ 1800 → 只吃 1800 点（巨人剩 1200），不换尸体；
##   · 其余**无视剩余血量直接烧死**，先掉头盔 / 护盾，再以炭黑尸体替换本体。
## 返回是否「烧死」——少血的死法只可能是 `take_damage()` 打死，不算烧死（成就计数用）。
## [param source] 伤害来源（放火的植物），会进 `entity.damage` payload。
func apply_burn(source: Node = null) -> bool:
	if not is_alive() or _burned:
		return false
	var total := get_health() + helmet_health + shield_health
	## 原版这一支**不置** `mZombieBurnt`：巨人这类活下来的，下一颗樱桃照样再吃 1800
	if is_boss() or total >= BURN_DAMAGE:
		## 原版 `TakeDamage(1800, 18U)`：护盾与本体各吃满额；位 4（不留尸体）还没接
		return take_damage(DamageKeys.create(BURN_DAMAGE, source,
				Entity.DamageFlag.HITS_SHIELD_AND_BODY, DamageKeys.TYPE_BURN)) <= 0
	_burned = true
	## 原版先 `DropHelm(0)` / `DropShield(0)`：按「完好」贴图掉，炭黑尸体上不留盔甲
	if helmet_health > 0:
		helmet_health = 0
		_drop_helm(0)
	if shield_health > 0:
		shield_health = 0
		_drop_shield(0)
	## 烧死顺带清掉冰冻（原版 `RemoveIceTrap()` 一类）
	_chill_left = 0.0
	_refresh_anim_speed()
	## 原版换尸体的同时本体不再画：影子 / 行走 / 啃食 / 受击反馈都停
	if shadow != null:
		shadow.visible = false
	if walk != null:
		walk.passive = true
	if eat != null:
		eat.set_process(false)
	if vault != null:
		vault.set_process(false)
	if hit_flash != null:
		hit_flash.set_process(false)
	if animator != null:
		animator.visible = false
	_spawn_charred()
	die()
	return true


## 原版 `AddReanimation(aCharredPosX, aCharredPosY, mRenderOrder, REANIM_ZOMBIE_CHARRED*)`
##
## 用 R2GA 场景里内联的 `ALL_ANIMS`（眨眼 + 碎落整条时间轴）：单独导出的
## `Zombie_charred_crumble.tres` 是坏的（R2GA 把 43 帧压成了 1 帧），别再引它。
func _spawn_charred() -> void:
	var parent := get_parent()
	if parent == null:
		return
	var scene_path := String(CHARRED_SCENES.get(id, CHARRED_SCENE))
	var body := AssetRegistry.instantiate(scene_path) as Node2D
	if body == null:
		Log.warn("Zombie：炭黑尸体 %s 建不起来，跳过" % scene_path)
		return
	body.name = "ZombieCharred"
	body.position = position + CHARRED_OFFSET + (CHARRED_OFFSETS.get(id, Vector2.ZERO) as Vector2)
	body.z_index = z_index
	parent.add_child(body)
	var player := _find_all_anims_player(body)
	if player == null:
		Log.warn("Zombie：炭黑尸体 %s 没有 %s 动画" % [scene_path, String(CHARRED_ANIMATION)])
		_schedule_charred_fade(body, CHARRED_HOLD_SECONDS)
		return
	## 原版 `mAnimRate *= RandRangeFloat(0.9, 1.1)`
	player.speed_scale = randf_range(0.9, 1.1)
	player.play(CHARRED_ANIMATION)
	var length := player.get_animation(CHARRED_ANIMATION).length / player.speed_scale
	_schedule_charred_fade(body, length + CHARRED_HOLD_SECONDS)


## R2GA 场景的整条时间轴挂在 `AnimLib` 上（动画名 `ALL_ANIMS`）
static func _find_all_anims_player(root: Node) -> AnimationPlayer:
	var direct := root.get_node_or_null("AnimLib") as AnimationPlayer
	if direct != null and direct.has_animation(CHARRED_ANIMATION):
		return direct
	for node in root.find_children("*", "AnimationPlayer", true, false):
		var player := node as AnimationPlayer
		if player != null and player.has_animation(CHARRED_ANIMATION):
			return player
	return null


## 炭黑尸体播完（停在碎渣末帧）等一会儿再淡出，别留一地节点
static func _schedule_charred_fade(body: Node2D, delay: float) -> void:
	var tree := body.get_tree()
	if tree == null:
		return
	tree.create_timer(maxf(delay, 0.0)).timeout.connect(_fade_charred.bind(body))


static func _fade_charred(body: Node2D) -> void:
	if not is_instance_valid(body) or not body.is_inside_tree():
		return
	var tween := body.create_tween()
	tween.set_parallel(true)
	for node in body.find_children("*", "Sprite2D", true, false):
		var sprite := node as Sprite2D
		if sprite != null:
			tween.tween_property(sprite, "modulate:a", 0.0, CHARRED_FADE_SECONDS)
	tween.set_parallel(false)
	tween.tween_callback(body.queue_free)
#endregion


#region 数据转发
## 原版 `mZombieValue`（出怪价值）
func get_value() -> int:
	return definition.value if definition != null else 0


## 本体血量上限（不含头盔 / 护盾）
func get_body_health() -> int:
	return definition.body_health if definition != null else 0


func is_boss() -> bool:
	return definition != null and definition.is_boss()


func is_aquatic() -> bool:
	return definition != null and definition.is_aquatic()


func is_flying() -> bool:
	return definition != null and definition.is_flying()
#endregion


#region 受伤 / 掉部件
## 本体血量是否低于临界值（满血的 1/3；状态由 `ZombieCriticalValueComponent` 维护）
func is_below_critical() -> bool:
	return critical != null and critical.is_below_critical()


## 是否还有头（原版 `mHasHead`）：掉头后 false —— 不触发待命推车、不判进屋负、开始残血流失
func has_head() -> bool:
	return _has_head


## 本体直伤（原版 `TakeDamage(..., 9)` = `DAMAGE_BYPASSES_SHIELD | DAMAGE_DOESNT_CAUSE_FLASH`）
##
## 残血流失 / 无头僵尸撞线走这条：不经护盾 / 头盔、不闪白；打完仍按 `UpdateDamageStates()` 判掉部件。
func take_body_damage(amount: int, damage_type: StringName = DamageKeys.TYPE_LOSS) -> int:
	return take_damage(DamageKeys.create(amount, null,
			Entity.DamageFlag.BYPASSES_SHIELD | Entity.DamageFlag.NO_FLASH, damage_type))


## 受伤修饰（继承钩子）：护盾 → 头盔 → 本体，返回真正打到本体血量的量
##
## 原版 `Zombie::TakeDamage()` 的扣除顺序；`BYPASSES_SHIELD` 直接打本体，
## `HITS_SHIELD_AND_BODY` 让护盾与本体各吃满额（铁网门 / 烧死的 18U）。飞行血还没接。
## 护甲把这一发吃干净（返回 0）时本体血量不动，也不会掉胳膊 / 掉头 —— 那在 `_on_damaged()` 里判。
func _modify_damage(damage: Dictionary) -> int:
	var amount := DamageKeys.amount(damage)
	if DamageKeys.has_flag(damage, Entity.DamageFlag.BYPASSES_SHIELD):
		return amount
	var remaining := amount
	if shield_health > 0:
		var shield_before := shield_health
		remaining = _take_shield_damage(remaining)
		if shield_health < shield_before:
			DamageKeys.add_hit_layer(damage, &"shield")
		if DamageKeys.has_flag(damage, Entity.DamageFlag.HITS_SHIELD_AND_BODY):
			remaining = amount
	if remaining > 0 and helmet_health > 0:
		var helmet_before := helmet_health
		remaining = _take_helm_damage(remaining)
		if helmet_health < helmet_before:
			DamageKeys.add_hit_layer(damage, &"helm")
	return remaining


## 扣血后的宿主反应（继承钩子）：按实际吃伤害的层闪白、认领附加效果、本体掉血再判掉部件
##
## 顺序照原版：`TakeDamage()` 里先亮受击层，`Projectile::DoImpact()` 之后才 `ApplyChill()`
## （首次冰冻的 `flash_all()` 要压在我们的受击闪白之后）。
func _on_damaged(damage: Dictionary) -> void:
	var applied := int(damage.get(DamageKeys.APPLIED, 0))
	if not DamageKeys.has_flag(damage, Entity.DamageFlag.NO_FLASH):
		_play_hit_flash(DamageKeys.has_hit_layer(damage, &"shield"),
				DamageKeys.has_hit_layer(damage, &"helm"), applied > 0)
	## 伤害数字：残血流失（每 0.05 秒一发）不弹，避免掉头后刷屏
	if StringName(damage.get(DamageKeys.TYPE, DamageKeys.TYPE_NORMAL)) != DamageKeys.TYPE_LOSS:
		_show_damage_number(DamageKeys.amount(damage))
	if applied > 0:
		_update_damage_states()
	## 附加效果：减速骑在伤害上（寒冰豌豆），是字典的顶层键 `pvz:chill`；
	## 护甲吃干净也照样减速（原版 chill 与扣血分开结算）
	if damage.has(DamageKeys.CHILL):
		var seconds := DamageKeys.effect_seconds(damage, DamageKeys.CHILL)
		apply_chill(seconds if seconds > 0.0 else CHILL_SECONDS)


## 坚果保龄球命中（原版 `Plant::UpdateBowling()` 的 `FindTargetZombie` 分支）：
##   · 铁网门 → 1800（直接穿门打本体，门和本体一起扣）；
##   · 其他护盾（报纸 / 梯子）→ 只扣护盾 400；
##   · 有头盔 → 只扣头盔 900（铁桶 1100 要撞两下才掉，第三次才死）；
##   · 都没有 → 本体 1800。
## [param source] 伤害来源（滚过来的坚果），会进 `entity.damage` payload。
func take_bowling_hit(source: Node = null) -> void:
	if shield_health > 0:
		if definition != null and definition.shield_kind == &"door":
			take_damage(DamageKeys.create(1800, source,
					Entity.DamageFlag.HITS_SHIELD_AND_BODY, DamageKeys.TYPE_EXPLOSION))
		else:
			var overflow := _take_shield_damage(400)
			_play_hit_flash(true, false, false)
			_show_damage_number(400 - overflow)
		return
	if helmet_health > 0:
		var overflow := _take_helm_damage(900)
		_play_hit_flash(false, true, false)
		_show_damage_number(900 - overflow)
		return
	take_damage(DamageKeys.create(1800, source, 0, DamageKeys.TYPE_EXPLOSION))


## 受伤时弹一个红色伤害数字（设置「显示僵尸受伤」开启才画）
##
## 挂在草坪层而不是僵尸下面：数字不跟着僵尸走，散开后留在原地淡出。
## 数值用 `pvz:amount`（含护盾 / 头盔吃掉的量），所以打铁桶 / 铁网门也能看到数字。
func _show_damage_number(amount: int) -> void:
	if not GameplaySettings.is_show_damage() or amount <= 0 or not is_inside_tree():
		return
	DamageNumber.spawn(get_parent(), get_zombie_rect().get_center(),
			z_index + DAMAGE_NUMBER_Z_OFFSET, amount)


## 按实际吃伤害的那一层点亮受击反馈（护甲吃干净时本体不亮）
func _play_hit_flash(shield_hit: bool, helmet_hit: bool, body_hit: bool) -> void:
	if hit_flash == null:
		return
	if shield_hit:
		hit_flash.flash_shield()
	elif helmet_hit:
		hit_flash.flash_helmet()
	elif body_hit:
		hit_flash.flash_body()


## 护盾先挨打（铁网门 1100）：破损分档换贴图，归零藏盾和门手臂、露出普通手臂
func _take_shield_damage(amount: int) -> int:
	var before := _damage_index(shield_health, shield_max_health)
	var actual := mini(shield_health, amount)
	shield_health -= actual
	if shield_health == 0:
		_drop_shield(before)
	elif definition != null:
		var after := _damage_index(shield_health, shield_max_health)
		if after != before:
			_apply_gear_texture(StringName(GEAR_TRACKS.get(definition.shield_kind, &"")),
					ZombieParticles.get_gear_texture(definition.shield_kind, after))
	return amount - actual


## 头盔挨打（路障 370 / 铁桶 1100）：破损分档换贴图，归零藏头盔、把头发放出来
func _take_helm_damage(amount: int) -> int:
	var before := _damage_index(helmet_health, helmet_max_health)
	var actual := mini(helmet_health, amount)
	helmet_health -= actual
	if helmet_health == 0:
		_drop_helm(before)
	elif definition != null:
		var after := _damage_index(helmet_health, helmet_max_health)
		if after != before:
			_apply_gear_texture(StringName(GEAR_TRACKS.get(definition.helmet_kind, &"")),
					ZombieParticles.get_gear_texture(definition.helmet_kind, after))
	return amount - actual


## 原版 `GetHelmDamageIndex()` / `GetShieldDamageIndex()`：血量 < 1/3 → 2、< 2/3 → 1
func _damage_index(current: int, maximum: int) -> int:
	if maximum <= 0:
		return 0
	if float(current) < float(maximum) / 3.0:
		return 2
	if float(current) < float(maximum) * 2.0 / 3.0:
		return 1
	return 0


## 头盔掉落（原版 `DropHelm()`）：藏 `Anim_cone` / `Anim_bucket`，露出 `Anim_hair`，喷掉落粒子
func _drop_helm(damage_index: int) -> void:
	if definition == null:
		return
	var kind := definition.helmet_kind
	var track := StringName(GEAR_TRACKS.get(kind, &""))
	var zombie_animator := animator as ZombieAnimator
	if zombie_animator != null:
		if track != &"":
			var hidden: Array[StringName] = [track]
			zombie_animator.remove_shown_prefix(track)
			zombie_animator.add_hidden_prefixes(hidden)
			zombie_animator.set_texture_override(track, null)
		zombie_animator.remove_hidden_prefix(&"Anim_hair")
	ZombieParticles.drop_gear(self, kind, damage_index)


## 铁网门掉落（原版 `DetachShield()` + `DropShield()`）：恢复普通手臂，喷门粒子
func _drop_shield(damage_index: int) -> void:
	if definition == null:
		return
	var kind := definition.shield_kind
	var zombie_animator := animator as ZombieAnimator
	if zombie_animator != null:
		zombie_animator.remove_shown_prefix(&"Anim_screendoor")
		zombie_animator.add_hidden_prefixes(DOOR_HIDDEN)
		for prefix: StringName in DOOR_NORMAL_ARMS:
			zombie_animator.remove_hidden_prefix(prefix)
		zombie_animator.set_texture_override(&"Anim_screendoor", null)
	ZombieParticles.drop_gear(self, kind, damage_index)


## 破损贴图覆盖：走 `AssetRegistry`，每帧由 `ZombieAnimator` 按回 track
func _apply_gear_texture(track: StringName, path: String) -> void:
	var zombie_animator := animator as ZombieAnimator
	if zombie_animator == null or track == &"":
		return
	zombie_animator.set_texture_override(track,
			AssetRegistry.get_texture(path) if path != "" else null)


func get_helmet_health() -> int:
	return helmet_health


func get_shield_health() -> int:
	return shield_health


func _update_damage_states() -> void:
	if health == null or not health.is_alive():
		return
	## 原版 `CanLoseBodyParts()`：冰车 / 蹦极 / 投石车 / 巨人 / 僵王 / 飞行 / 雪橇队不掉部件
	if definition != null and not definition.can_lose_body_parts():
		return
	if _has_arm and is_body_below(2, 3):
		_drop_arm()
	if _has_head and critical != null and critical.is_below_critical():
		_drop_head()


## 原版整数除法口径：`mBodyHealth < mBodyMaxHealth * 分子 / 分母`
## （`270 * 2 / 3 = 180` 时 180 不掉、179 才掉，与 `ratio < 2/3` 差一血的部分对齐）
func is_body_below(numerator: int, denominator: int) -> bool:
	if health == null or denominator <= 0:
		return false
	@warning_ignore("integer_division")
	var threshold := health.maximum * numerator / denominator
	return health.current < threshold


## 掉胳膊：藏**下臂 + 手**、大臂留着换断口贴图（原版 `SetupReanimForLostArm()`），
## 同时喷手臂粒子 + `limbs_pop`（原版同函数尾部 + `DropArm()` 的 `FOLEY_LIMBS_POP`）
func _drop_arm() -> void:
	_has_arm = false
	var parts := _lost_arm_parts()
	var hidden: Array[StringName] = []
	for prefix: StringName in parts["hidden"]:
		hidden.append(prefix)
	_add_hidden_prefixes(hidden)
	## 大臂不藏，只把贴图换成断口（原版同函数的 `SetImageOverride`）
	_apply_gear_texture(StringName(parts["upper"]), String(parts["upper_broken"]))
	ZombieParticles.drop_arm(self, StringName(parts["particle"]))


## 本类型的掉胳膊部件表：原版 `SetupReanimForLostArm()` 的 switch；
## 目前只接共用 `Zombie.reanim` 的 default 分支与撑杆跳，其余特殊种等各自行为移植
func _lost_arm_parts() -> Dictionary:
	if definition != null and definition.is_pole_vaulter():
		return LOST_ARM_POLE_VAULTER
	return LOST_ARM_DEFAULT


## 掉头：藏 `anim_head` / `anim_hair` / `anim_tongue`（原版 `SetupReanimForLostHead()`），
## 同时喷头部粒子 + `limbs_pop`（原版 `DropHead()` 末尾）
func _drop_head() -> void:
	_has_head = false
	_add_hidden_prefixes(LOST_HEAD_PREFIXES)
	ZombieParticles.drop_head(self)


## 给部件遮罩追加隐藏前缀（掉头 / 掉胳膊这类运行时变化；静态遮罩仍归 `ZombieDef`）
func _add_hidden_prefixes(prefixes: Array[StringName]) -> void:
	var zombie_animator := animator as ZombieAnimator
	if zombie_animator == null:
		return
	zombie_animator.add_hidden_prefixes(prefixes)
#endregion


#region 进屋
## 走到棋盘边缘（原版 `CheckForBoardEdge()` → `Board::ZombiesWon()`）：信号只发一次
##
## 停掉行走与啃食组件，剩下的交给宿主（`BattleManager` 订阅 `reached_house` 判负）。
func on_reached_house() -> void:
	if _house_reached:
		return
	_house_reached = true
	if walk != null:
		walk.passive = true
	if eat != null:
		eat.set_process(false)
	if vault != null:
		vault.set_process(false)
	reached_house.emit()
#endregion


#region 收场
## 倒地：按原版 `PlayDeathAnim()` 切 `death`（24~30 fps、混 20 帧），播完停在末帧，
## 再按 `UpdateDeath()` 让尸体停 0.9 秒、最后 0.1 秒淡出才移除
func _on_died() -> void:
	state = State.DIE
	## 被碾 / 被烧：原版 `DieWithLoot()` 是整只立刻消失（尸体已经换成炭黑的那具了）
	if _mowed or _burned:
		_dispose()
		return
	## 原版 `Zombie::HasShadow()`：进入倒地阶段就不再画影子
	if shadow != null:
		shadow.visible = false
	## 倒地是动画状态机的终态（`locked`）：播完停在末帧，普通切换打不动
	var rate := get_death_anim_rate()
	var speed := rate / REANIM_FPS
	if not play_state(ANIM_DIE, false, false, speed, DEATH_BLEND_FRAMES / rate):
		_dispose()
		return
	var zombie_animator := animator as ZombieAnimator
	if zombie_animator != null:
		zombie_animator.set_attachments_visible(false)
	if anim_state != null:
		anim_state.state_finished.connect(_on_animation_state_finished)
	## 动画信号兜底：播放器停着 / 场景里没有 death 时不会来信号，到点直接清
	if is_inside_tree():
		get_tree().create_timer(_death_sequence_seconds(speed)).timeout.connect(_dispose)


## 从切倒地到实体消失的秒数：倒地动画本身 + 尸体停留淡出 + 余量（兜底计时用）
func _death_sequence_seconds(speed: float) -> float:
	var length := 0.0
	if animator is ZombieAnimator:
		length = (animator as ZombieAnimator).get_current_animation_length()
	return length / maxf(speed, 0.01) + DEATH_FADE_SECONDS + DIE_FALLBACK_MARGIN


## 状态机报「一次性状态播完」：只有倒地该收场（跳跃由 `ZombieVaultComponent` 接力）
func _on_animation_state_finished(finished_state: StringName) -> void:
	if finished_state == ANIM_DIE:
		_start_death_fade()


## 原版 `UpdateDeath()` 的 `mZombieFade = 100`：尸体按倒地末帧停住，最后一小段才淡出
func _start_death_fade() -> void:
	if _death_fade_started:
		return
	_death_fade_started = true
	_death_fade_left = DEATH_FADE_SECONDS
	_apply_death_fade()


## 每帧递减尸体停留计数：1 秒 → 0，计数到 0 才 `DieNoLoot()`（= `_dispose()`）
func _advance_death_fade(delta: float) -> void:
	if not _death_fade_started or _death_fade_left <= 0.0:
		return
	_death_fade_left = maxf(_death_fade_left - delta, 0.0)
	_apply_death_fade()
	if _death_fade_left <= 0.0:
		_dispose()


## 原版 `DrawReanim()`：`alpha = ClampInt(255 * mZombieFade / 10, 0, 255)`
## → 前 0.9 秒整只不透明，最后 0.1 秒线性淡到 0
func _apply_death_fade() -> void:
	var zombie_animator := animator as ZombieAnimator
	if zombie_animator == null:
		return
	zombie_animator.set_body_alpha(_death_fade_left / DEATH_FADE_ALPHA_SECONDS)


func _log_tag() -> String:
	return "Zombie"
#endregion
