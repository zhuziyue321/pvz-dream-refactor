class_name Zombie
extends Entity
## 一只僵尸：`ZombieDef`（`zombie` 表里的 `pvz:<类型>`）+ `ZombieAnimator` + 本体血量。
##
## 建法（不要 `Zombie.new()` 之后自己接动画）：
##   var zombie := ZombieRegistry.create_zombie(ModLoader.registries, &"pvz:cone")
##   add_child(zombie)          ## 入树后自动朝左、播 `walk`
##   zombie.set_cell(2)         ## 僵尸只占行（列恒为 -1）
##
## 行为边界：走路 / 啃食 / 倒地动画切换、本体血量、死亡演出后消失 归这里；
## 移动速度、检测啃食目标、护甲（路障 / 铁桶 / 铁门）、掉头掉胳膊都还没移植
## （移动与攻击归组件，护甲归血量组件的扩展）。
##
## 朝向：僵尸原画朝左（`_native_facing() = -1`），所以默认 `facing = -1` 是**不镜像**；
## `set_facing(1)`（掉头往右跑）才翻。与植物正好相反，别按植物那套写。

## 倒地动画播完后多久兜底移除（动画信号丢失时不至于留个不动的死僵尸）
const DIE_FALLBACK_SECONDS := 3.0

## 僵尸的当前行为状态（只描述动画口径；走路位移 / 啃食结算未接）
enum State {
	WALK,
	EAT,
	DIE,
}

## 本只在注册表里的定义（`setup()` 成功后才有）
var definition: ZombieDef = null
## 当前行为状态
var state: State = State.WALK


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
	return ok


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
## 行走（循环）：默认状态，出场就播
func play_walk() -> bool:
	if state == State.DIE:
		return false
	state = State.WALK
	return play_role(ZombieDef.ROLE_WALK, true)


## 啃食（循环）：啃植物时切过去；伤害结算与啃食节奏还没接
func play_eat() -> bool:
	if state == State.DIE:
		return false
	state = State.EAT
	return play_role(ZombieDef.ROLE_EAT, true)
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
