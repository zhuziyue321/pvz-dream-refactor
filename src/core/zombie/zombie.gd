class_name Zombie
extends Entity
## 一只僵尸：`ZombieDef`（`zombie` 表里的 `pvz:<类型>`）+ `ZombieAnimator` + 本体血量。
##
## 建法（不要 `Zombie.new()` 之后自己接动画）：
##   var zombie := ZombieRegistry.create_zombie(ModLoader.registries, &"pvz:cone")
##   add_child(zombie)          ## 入树后自动朝左、播 `walk`
##   zombie.set_cell(2)         ## 僵尸只占行（列恒为 -1）
##
## 行为边界（普通僵尸已接完）：走路（`ZombieWalkComponent`）/ 啃食（`ZombieEatComponent`）/
## 动画切换 / 血量与掉部件 / 进屋判负 / 倒地演出后消失 归这里；
## 护甲（路障 / 铁桶 / 铁门）、冰车 / 巨人等特殊种的行为还没移植。
##
## 朝向：僵尸原画朝左（`_native_facing() = -1`），所以默认 `facing = -1` 是**不镜像**；
## `set_facing(1)`（掉头往右跑）才翻。与植物正好相反，别按植物那套写。

## 走进房子（原版 `Board::ZombiesWon()` 的触发点）：由行走组件到 `BOARD_EDGE` 时发一次
signal reached_house()

## 倒地动画播完后多久兜底移除（动画信号丢失时不至于留个不动的死僵尸）
const DIE_FALLBACK_SECONDS := 3.0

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
## 原版 `Zombie::UpdateDamageStates()` 的两档阈值（按本体血量上限的比例）
const ARM_LOST_HEALTH_RATIO := 2.0 / 3.0
const HEAD_LOST_HEALTH_RATIO := 1.0 / 3.0
## 掉胳膊：原版 `SetupReanimForLostArm()` 的 default 分支（`Zombie_outerarm_*`）
const LOST_ARM_PREFIXES: Array[StringName] = [
	&"Zombie_outerarm_lower",
	&"Zombie_outerarm_upper",
	&"Zombie_outerarm_hand",
]
## 掉头：原版 `SetupReanimForLostHead()` 的 `anim_head` / `anim_hair` / `anim_tongue`
const LOST_HEAD_PREFIXES: Array[StringName] = [
	&"Anim_head",
	&"Anim_hair",
	&"Anim_tongue",
]

## 僵尸的当前行为状态（动画与互斥口径；位移 / 啃食由组件推进）
enum State {
	WALK,
	EAT,
	DIE,
}

## 本只在注册表里的定义（`setup()` 成功后才有）
var definition: ZombieDef = null
## 当前行为状态
var state: State = State.WALK
## 行走组件（速度 / 进屋）
var walk: ZombieWalkComponent = null
## 啃食组件（找目标 / 咬 / 切动画）
var eat: ZombieEatComponent = null

## 是否已经进屋（信号只发一次）
var _house_reached := false
## 是否还留着胳膊 / 头（原版 `mHasArm` / `mHasHead`；掉过就不再掉）
var _has_arm := true
var _has_head := true


## 装配：`ZombieDef` → 身份 / 血量（`ZombieDef.body_health`，不含头盔护盾）+ 动画
func setup(def: ZombieDef) -> bool:
	if def == null:
		Log.error("Zombie：僵尸定义为空，无法装配实体")
		return false
	if def.id == &"":
		Log.error("Zombie：僵尸定义缺 id（%s），装配被拒绝" % def.display_name)
		return false
	definition = def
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


func _ready() -> void:
	super()
	set_facing(-1)
	if definition != null:
		play_walk()


#region 动画 / 状态
## 行走（循环）：默认状态，出场就播；播放倍率按原版走路帧率换算
func play_walk() -> bool:
	if state == State.DIE:
		return false
	state = State.WALK
	return play_role(ZombieDef.ROLE_WALK, true, _walk_anim_speed())


## 啃食（循环）：啃植物时切过去；伤害结算由 `ZombieEatComponent` 每 4 tick 结一次
func play_eat() -> bool:
	if state == State.DIE:
		return false
	state = State.EAT
	return play_role(ZombieDef.ROLE_EAT, true, _eat_anim_speed())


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


## 现在能不能被行走组件推进：活着且不在啃食（原版 `ZombieNotWalking()` 的 `mIsEating` 分支）
func can_walk() -> bool:
	return is_alive() and not is_eating()


## 走路动画倍率：原版 `mAnimTicksPerFrame` 决定每秒几帧（`mVelX < 0.3` 走 12，否则 15）
func _walk_anim_speed() -> float:
	var speed := walk.speed if walk != null else ZombieDef.DEFAULT_WALK_SPEED_MIN
	var ticks_per_frame := WALK_TICKS_PER_FRAME_SLOW if speed < 0.3 else WALK_TICKS_PER_FRAME_FAST
	return (LOGIC_TICKS_PER_SECOND / ticks_per_frame) / REANIM_FPS


## 啃食动画倍率：原版普通僵尸吃的时候是固定 36 fps
func _eat_anim_speed() -> float:
	return EAT_ANIM_RATE / REANIM_FPS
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
## 扣血后按原版 `Zombie::UpdateDamageStates()` 判掉胳膊 / 掉头
##
## 阈值按本体血量上限算：< 2/3 掉胳膊、< 1/3 掉头；掉头后僵尸还会继续走
## （原版要等 `HasLevelAwardDropped()` 才立刻播死亡，这里没接奖励掉落，血量归零才走死亡流程）。
func take_damage(amount: int) -> int:
	var left := super.take_damage(amount)
	_update_damage_states()
	return left


func _update_damage_states() -> void:
	if health == null or not health.is_alive():
		return
	var ratio := health.get_ratio()
	if _has_arm and ratio < ARM_LOST_HEALTH_RATIO:
		_drop_arm()
	if _has_head and ratio < HEAD_LOST_HEALTH_RATIO:
		_drop_head()


## 掉胳膊：藏 `Zombie_outerarm_*`（原版 `SetupReanimForLostArm()` 的 default 分支），
## 同时喷手臂粒子 + `limbs_pop`（原版同函数尾部 + `DropArm()` 的 `FOLEY_LIMBS_POP`）
func _drop_arm() -> void:
	_has_arm = false
	_add_hidden_prefixes(LOST_ARM_PREFIXES)
	ZombieParticles.drop_arm(self)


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
	reached_house.emit()
#endregion


#region 收场
## 倒地：播完 `death` 再消失（原版僵尸要留下尸体一段时间，这里先按「播完即清」）
func _on_died() -> void:
	state = State.DIE
	## 原版 `Zombie::HasShadow()`：进入倒地阶段就不再画影子
	if shadow != null:
		shadow.visible = false
	var zombie_animator := animator as ZombieAnimator
	if zombie_animator == null or not zombie_animator.play_role(ZombieDef.ROLE_DIE, false):
		_dispose()
		return
	zombie_animator.animation_finished.connect(_on_death_animation_finished, CONNECT_ONE_SHOT)
	## 动画信号兜底：播放器停着 / 场景里没有 death 时不会来信号，到点直接清
	if is_inside_tree():
		get_tree().create_timer(DIE_FALLBACK_SECONDS).timeout.connect(_dispose)


func _on_death_animation_finished(_anim_name: StringName) -> void:
	_dispose()


func _log_tag() -> String:
	return "Zombie"
#endregion
