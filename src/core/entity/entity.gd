class_name Entity
extends Node2D
## 战斗实体基类：场上一切「有位置、有朝向、有血量、会消失」的东西，植物 / 僵尸都继承它。
##
## 管什么（共性）：
##   · 身份：`entity_id`（进程内自增编号，跨进程稳定标识）/ `id`（注册表 id）/ `display_name`；
##   · 落位：`lane` / `col` 与按行给的 `z_index`；
##   · 朝向：`facing`（1 右 / -1 左）→ 镜像动画（原画朝向由子类的 `_native_facing()` 声明）；
##   · 动画：持有 `animator`（具体播放器由子类给），`play_role()` / `play_animation()` 转发；
##   · 血量：状态本体在 `HealthComponent` 子节点，本类只转发（红线 6）；
##   · 伤害：唯一入口 `take_damage()`，管线 = 事件总线（模组）→ `_modify_damage()`（宿主继承）
##     → 扣血 → 事件总线 `entity.damaged` → `_on_damaged()`；整次伤害装在一个字典里（键见 `DamageKeys`）；
##   · 生命周期：`died` / `removed` 两个信号，`die(death_method)` → 一次性的 `_on_died()`
##     → 查 `death_method` 注册表 → 调本类的 `_play_*_death()` 收场（默认 `pvz:default`）。
##
## 不做什么：行走 / 啃食 / 开火 / 产阳光 / 爆炸 / 睡眠判定一律不在这里 ——
## 那是各角色子类与组件的事，基类不认识任何具体玩法。
##
## 像素坐标还没接：草坪几何（`BattleSceneSetting` 只给行数与地形）还没有关卡层，
## `lane` / `col` 先当**格子坐标**存着；未来的草坪层按它换算 `position`，本类不越权。
##
## 场景结构约定（子类 `setup()` 之后）：
##   Entity
##     ├─ HealthComponent（血量）
##     ├─ Shadow（`ShadowSprite`，原版 DrawShadow；子弹这类没有）
##     └─ Animator（ReanimAnimator：内部再挂 R2GA 生成的 `Body`）
##
## 装配流程：`XxxRegistry.create_xxx()` → `setup(def)` → `add_child()` → `_ready()` 领 `entity_id`。
## `setup()` 里已经把动画场景实例化好了（子节点的 `add_child` 不要求入树）。

## 每行给 `z_index` 留的步长（Dream：原版按行绘制，行号越大越靠前；每行 50）
const Z_INDEX_STEP := 50

## 死亡（血量归零 / 被 `die()` 处决）时发一次
signal died()
## 从场上移除时发一次（`_dispose()` 里发，随后 `queue_free()`）
signal removed()

## 下一个待分配的实体编号（静态：全场一份编号器，与具体实体无关）
static var _next_entity_id: int = 1

## 实体编号（0 = 未分配；出战实体在 `_ready()` 自动领，展示 / 预览态可以不领）
var entity_id: int = 0
## 带命名空间的注册表 id（`pvz:peashooter` / `pvz:cone`）
var id: StringName = &""
## 界面显示名（中文，来自定义数据）
var display_name: String = ""
## 所在行（-1 = 未落位；原版 `mRow`）
var lane: int = -1
## 所在列（-1 = 未落位 / 不适用：僵尸只占行，列恒为 -1）
var col: int = -1
## 朝向：1 = 右，-1 = 左（原版默认朝右，僵尸覆盖成朝左）
var facing: int = 1
## 阵营：植物 / 僵尸 / 未指定（子弹按发射方给；魅惑这类「换边」直接改它）
var faction: Faction = Faction.NONE
## 动画宿主（`PlantAnimator` / `ZombieAnimator`），由子类 `_create_animator()` 给
var animator: ReanimAnimator = null
## 动画状态机：有播放器时自动建，记「画面在播哪一段」（角色 / 循环 / 回退 / 终态锁）
var anim_state: AnimationStateMachine = null
## 血量组件（状态本体），由 `_setup_entity()` 建好
var health: HealthComponent = null
## 影子（原版 `Plant::DrawShadow` / `Zombie::DrawShadow`）；`_shadow_profile()` 返回 null 时为 null
var shadow: ShadowSprite = null

## 本场是否夜晚（影子贴图用）；宿主建好实体后调 `set_shadow_night()`
var _shadow_night := false

## 死亡原因（`&"shovel"` = 被铲 / 主动拔掉；空 = 被吃 / 被打死 / 清场）
##
## 只用于事件区分，不参与玩法判定：宿主在 `die()` 之前用 `set_death_cause()` 标记。
var death_cause: StringName = &""

## 死亡方法（`death_method` 注册表的 id，默认 `pvz:default`）：决定收场演哪一套
##
## 结算 / 信号与它无关，只有「怎么消失」看它：`die(DeathMethods.ASH)` 可直接覆盖；
## 需要先标记再统一 `die()` 的地方用 `set_death_method()`（同 `set_death_cause()` 的用法）。
var death_method: StringName = DeathMethods.DEFAULT

## 死亡流程是否已经开始（`die()` 只放行一次）
var _death_started := false
## 是否已经从场上移除（`_dispose()` 只放行一次）
var _disposed := false


func _ready() -> void:
	if entity_id == 0:
		entity_id = take_next_entity_id()
	update_z_index()


#region 编号
## 领下一个实体编号（自增）
static func take_next_entity_id() -> int:
	var value := _next_entity_id
	_next_entity_id += 1
	return value


## 重置编号器（新的一局 / 回放开始时调，让两端从同一个号开始）
static func reset_entity_id_allocator(start_id: int = 1) -> void:
	_next_entity_id = maxi(start_id, 1)
#endregion


#region 落位
## 设置格子坐标（列不适用时传 -1）并刷新层级
func set_cell(lane_: int, col_: int = -1) -> void:
	lane = lane_
	col = col_
	update_z_index()


## 是否已经落到格子上
func has_cell() -> bool:
	return lane >= 0


## 同一行内的层级偏移（原版植物 10 / 僵尸 30 / 子弹 45；钉耙 20 / 小推车 40 由各自类给）
##
## 基类默认 0；`Entity` 的子类按类型覆盖，行与行之间靠 `Z_INDEX_STEP` 拉开。
func _z_index_offset() -> int:
	return 0


## 按行刷新 `z_index`：`行 * 50 + 类型偏移`，同一行互相之间保持节点顺序，上方的行画在下方之后
func update_z_index() -> void:
	z_index = _z_index_offset() if lane < 0 else lane * Z_INDEX_STEP + _z_index_offset()
#endregion


#region 朝向
## 设置朝向并应用镜像（1 = 右，其余按左处理）
func set_facing(direction: int) -> void:
	facing = -1 if direction < 0 else 1
	_apply_facing()


## 原画朝向：1 = 原画朝右（植物），-1 = 原画朝左（僵尸，`Zombie` 覆盖）
func _native_facing() -> int:
	return 1


## 按原画朝向决定要不要镜像（朝向与原画一致时不翻）
func _apply_facing() -> void:
	var mirrored := facing != _native_facing()
	if animator != null:
		animator.set_facing_left(mirrored)
	if shadow != null:
		## 影子不挂在 Body 下，镜像得跟着走一遍（植物被魅惑 / 僵尸掉头）
		shadow.set_mirrored(mirrored)
#endregion


#region 影子
## 子类覆盖：影子参数；null = 这个实体不画影子（子弹 / 展示物）
func _shadow_profile() -> ShadowProfile:
	return null


## 夜晚场景换夜影（原版 `StageIsNight()` → `IMAGE_PLANTSHADOW2`）；建好实体后、入树前调
func set_shadow_night(night: bool) -> void:
	_shadow_night = night
	if shadow != null:
		shadow.set_night(night)


## 建影子并排在动画之前：原版先画影子再画身体，同层兄弟按子节点顺序绘制
func _setup_shadow() -> void:
	var profile := _shadow_profile()
	if profile == null or not profile.visible:
		return
	shadow = ShadowSprite.new()
	shadow.name = "Shadow"
	add_child(shadow)
	shadow.apply(profile)
	shadow.set_night(_shadow_night)
#endregion


#region 阵营
## 阵营。`NONE` = 未指定（展示物 / 还没初始化的实体），**不参与敌我判定**：
## `is_hostile_to()` 遇到 `NONE` 一律返回 false，免得中立物互相追着打。
##
## 为什么放在基类而不是各角色自己存：子弹要问「我该打谁」、植物要问「这只僵尸是不是同阵营」，
## 双方都只认这一个字段（红线 6：状态只存一份，谁都不复制）。
enum Faction {
	NONE,
	PLANT,
	ZOMBIE,
}


## 设置阵营（魅惑 / 召唤 / 关卡剧本直接改边都走这里）
func set_faction(value: Faction) -> void:
	faction = value


## 双方是否敌对：两边都指定了阵营且不同。`other` 为空 / 同阵营 / 任一方 `NONE` → false
func is_hostile_to(other: Entity) -> bool:
	return other != null and faction != Faction.NONE \
			and other.faction != Faction.NONE and faction != other.faction


## 是否同阵营（`NONE` 不与任何东西同盟，包括另一个 `NONE`）
func is_friend_of(other: Entity) -> bool:
	return other != null and faction != Faction.NONE and faction == other.faction


func is_plant_side() -> bool:
	return faction == Faction.PLANT


func is_zombie_side() -> bool:
	return faction == Faction.ZOMBIE
#endregion


#region 动画
## 按完整动画名播放；`loop = false` 时播完停在末帧
##
## 这是**绕过状态机**的直通口（大嘴花这类自带行为状态机的地方）：播完记得切回状态，
## 状态机会因为「播的不是它记的那一段」而正常重播。
## [param blend_seconds] > 0 时把切换前那一帧的姿势混到新动画上（原版
## `PlayBodyReanim()` 的 `theBlendTime`；硬切会让整株在一帧内挪十几像素）。
func play_animation(anim_name: StringName, loop: bool = true, speed: float = 1.0,
		blend_seconds: float = 0.0) -> bool:
	if animator == null:
		Log.warn("%s：还没有动画宿主，播放 %s 被忽略" % [_log_tag(), String(anim_name)])
		return false
	if anim_state != null:
		anim_state.mark_external()
	return animator.play(anim_name, loop, speed, 0.0, blend_seconds)


## 按角色直接播放（不走状态机；状态机内部也是这个口径）
func play_role(role: StringName, loop: bool = true, speed: float = 1.0) -> bool:
	if animator == null:
		Log.warn("%s：还没有动画宿主，角色 %s 被忽略" % [_log_tag(), String(role)])
		return false
	return animator.play_role(role, loop, speed)


## 按动画状态播放（子类在 `_setup_animation_states()` 里登记状态）
##
## [param force] 越过终态锁；[param restart] 同状态也重播；[param speed] >= 0 覆盖登记倍率
## [param blend_seconds] > 0 时从当前姿势混过去（原版换动作的 `theBlendTime`）
func play_state(state: StringName, force: bool = false, restart: bool = false,
		speed: float = AnimationStateMachine.NO_SPEED,
		blend_seconds: float = 0.0) -> bool:
	if anim_state == null:
		Log.warn("%s：还没有动画状态机，状态 %s 被忽略" % [_log_tag(), String(state)])
		return false
	return anim_state.play(state, force, restart, speed, blend_seconds)


func stop_animation() -> void:
	if anim_state != null:
		anim_state.reset()
	if animator != null:
		animator.stop()


## 当前播放的完整动画名；没在播是空
func get_current_animation() -> StringName:
	return animator.get_current_animation() if animator != null else &""


## 当前动画状态名（空 = 不在任何状态）
func get_current_state() -> StringName:
	return anim_state.get_current_state() if anim_state != null else &""
#endregion


#region 血量
## 伤害标记：位号照原版 `DamageFlags`（`ConstEnums.h`），未接的位先空着
##
## 伤害类型不在这个枚举里：`pvz:type` 是 `pvz:` 命名空间的 id，注册表见 `DamageKeys.TYPES`。
enum DamageFlag {
	BYPASSES_SHIELD = 1 << 0,        ## 原版 `DAMAGE_BYPASSES_SHIELD`：跳过护盾 / 头盔，直接打本体
	HITS_SHIELD_AND_BODY = 1 << 1,   ## 原版 `DAMAGE_HITS_SHIELD_AND_BODY`：护盾与本体各吃满额
	ARMOR_ONLY = 1 << 2,             ## 只吃护甲：护盾 / 头盔扣完即止，余量不落到本体（保龄球）
	NO_FLASH = 1 << 3,               ## 原版 `DAMAGE_DOESNT_CAUSE_FLASH`：不触发受击闪白
}


func is_alive() -> bool:
	return health != null and health.is_alive() and not _death_started


func get_health() -> int:
	return health.current if health != null else 0


func get_max_health() -> int:
	return health.maximum if health != null else 0


## 扣血（唯一入口）：所有伤害都从这里过，管线的唯一实现（见 `模块/伤害.md` §2）
##
## [param damage] 就是那本伤害字典（`DamageKeys.create()` 或模组自建；核心键会自动补齐），
## 也是 `entity.damage` / `entity.damaged` 的 payload —— 没有第二份上下文对象。
## ① 模组：`entity.damage`（可取消 / 改 `pvz:amount`、`pvz:flags`、`pvz:type` 与效果键如 `pvz:chill`，
##    也可以往里面加自己命名空间的键）
## ② 宿主：`_modify_damage(damage)`（继承钩子：护盾 / 无敌 / 减伤，返回真正打到血量的量）
## ③ 扣血：`HealthComponent.apply_damage()`（纯血量，不再发事件）
## ④ `entity.damaged`（同一本字典，已写入 `pvz:absorbed` / `pvz:applied` / `pvz:health` /
##    `pvz:maximum`）+ `_on_damaged(damage)`（受击反应 / 附加效果）
##
## 返回剩余血量；死亡由血量组件的 `died` 信号接管（走 `die()`）。
func take_damage(damage: Dictionary) -> int:
	if health == null:
		Log.warn("%s：还没有血量组件，扣血被忽略" % _log_tag())
		return 0
	DamageKeys.normalize(damage, self)
	if DamageKeys.amount(damage) <= 0 or not is_alive():
		return get_health()
	## ① 模组：事件总线。payload 就是这本字典，监听可在原地增删改
	CoreEvents.emit(CoreEvents.ENTITY_DAMAGE, damage)
	if CoreEvents.is_cancelled(damage):
		return get_health()
	if DamageKeys.amount(damage) <= 0:
		return get_health()
	## ② 宿主：继承钩子。护甲 / 无敌在这里扣，剩下的才落到血量
	var body_damage := maxi(_modify_damage(damage), 0)
	damage[DamageKeys.ABSORBED] = maxi(DamageKeys.amount(damage) - body_damage, 0)
	## ③ 扣血（纯血量，不发事件）
	var before := health.current
	var left := health.apply_damage(body_damage) if body_damage > 0 else before
	damage[DamageKeys.APPLIED] = before - left
	damage[DamageKeys.HEALTH] = left
	damage[DamageKeys.MAXIMUM] = health.maximum
	## ④ 扣血之后：事件 + 宿主反应。死亡流程可能已在 apply 里跑完，两个回调都允许碰到已死实体
	CoreEvents.emit(CoreEvents.ENTITY_DAMAGED, damage)
	_on_damaged(damage)
	return left


## 受伤修饰（继承钩子）：模组事件之后、扣血之前，受伤实体自己决定「这一发实际吃多少」
##
## 默认原样放行。护甲 / 无敌 / 比例减伤在这里扣，返回真正打到血量的量（<= 0 = 全被吃掉）。
## **不要覆盖 `take_damage()`**：那会跳过事件总线与结算结果，模组就看不到这一发了。
func _modify_damage(damage: Dictionary) -> int:
	return DamageKeys.amount(damage)


## 扣血之后的宿主反应（继承钩子）：受击闪白 / 掉部件 / 状态变化 / 认领附加效果
##
## 无论打了多少都会调：护甲吃干净时 `pvz:applied == 0`，但仍是「挨了一下」。
func _on_damaged(damage: Dictionary) -> void:
	pass


func heal(amount: int) -> int:
	if health == null:
		return 0
	return health.heal(amount)


## 标记这次死亡的来源（要在 `die()` 之前调；铲子 = `&"shovel"`）
func set_death_cause(cause: StringName) -> void:
	death_cause = cause


## 标记死亡方法（要在 `die()` 之前调；不传参的 `die()` 会用它）
func set_death_method(method: StringName) -> void:
	if method != &"":
		death_method = method


## 处决 / 主动死亡：把血量一并归零（不留「实体死了但血量还有」），再按死亡方法收场
##
## [param method] 省略时用 `death_method`（默认 `pvz:default`）；传了就覆盖它。
## 结算 / 信号与死亡方法无关，只有 `_on_died()` 之后的收场演出看它。
func die(method: StringName = &"") -> void:
	if _death_started:
		return
	if method != &"":
		death_method = method
	_death_started = true
	if health != null and health.is_alive():
		health.kill()
	died.emit()
	CoreEvents.emit(CoreEvents.ENTITY_DIED, {
		"entity": self,
		"cause": death_cause,
		"death_method": death_method,
	})
	_on_died()


## 死亡收场：查 `death_method` 注册表并派发到本类的 `_play_*_death()`（子类不要覆盖这里）
##
## 找不到登记 / 钩子没实现时退回默认收场并记一条 warn —— 死亡流程不能因此中断。
func _on_died() -> void:
	var method := DeathMethods.find(ModLoader.registries, death_method)
	if method == null:
		Log.warn("%s：死亡方法 %s 没有登记，按默认收场" % [_log_tag(), String(death_method)])
	elif method.apply(self):
		return
	else:
		Log.warn("%s：死亡方法 %s 的钩子 %s 没有实现，按默认收场"
			% [_log_tag(), String(death_method), String(method.hook)])
	_play_default_death()


## 默认收场：植物 / 子弹立刻消失；僵尸覆盖成倒地动画
func _play_default_death() -> void:
	_dispose()


## 灰烬：默认等同默认收场；僵尸覆盖成炭黑尸体
func _play_ash_death() -> void:
	_play_default_death()


## 吞噬：被一口吞掉，整只立刻不见（不留尸体、不播倒地）
func _play_devour_death() -> void:
	_dispose()


## 爆胎：载具轮胎爆掉（演出未接，先退回默认收场）
func _play_burst_death() -> void:
	_play_default_death()


## 砸击：被重物砸扁（演出未接，先退回默认收场）
func _play_smash_death() -> void:
	_play_default_death()


## 碾压：被小推车碾过；僵尸覆盖成翻滚
func _play_crush_death() -> void:
	_play_default_death()


## 从场上移除：发 `removed` 后 `queue_free()`（幂等，重复调用只生效一次）
func _dispose() -> void:
	if _disposed:
		return
	_disposed = true
	removed.emit()
	CoreEvents.emit(CoreEvents.ENTITY_REMOVED, {"entity": self, "cause": death_cause})
	queue_free()


func _on_health_died() -> void:
	die()
#endregion


#region 装配（子类 setup 用）
## 所有实体共用的装配：身份 + 血量 + 动画；失败返回 false（已打日志）
##
## 子类 `setup()` 里先落下自己的 `definition`，再调这里。
## [param entity_key] 注册表 id，空 id 视为坏数据
## [param max_health] <= 0 时按 1 兜底（宁可看得见的不合理，也不要静默当成不死）
func _setup_entity(entity_key: StringName, name_text: String, max_health: int) -> bool:
	if entity_key == &"":
		Log.error("%s：注册表 id 为空，装配被拒绝" % _log_tag())
		return false
	if health != null or animator != null:
		Log.warn("%s：已经装配过（%s），重复 setup 被忽略" % [_log_tag(), String(id)])
		return true
	id = entity_key
	display_name = name_text
	health = HealthComponent.new()
	health.name = "HealthComponent"
	add_child(health)
	health.setup(max_health)
	health.died.connect(_on_health_died)
	## 影子先建：它要排在 Animator 之前，才会画在身体下面
	_setup_shadow()
	var created := _create_animator()
	if created == null:
		if _requires_animator():
			Log.error("%s：动画建立失败（%s）" % [_log_tag(), String(entity_key)])
			return false
	else:
		animator = created
		if created.get_parent() == null:
			created.name = "Animator"
			add_child(created)
	## 状态机排在 Animator 之后：它只转发布尔值 / 信号，不画东西，顺序只为读代码时顺
	if animator != null:
		anim_state = AnimationStateMachine.new()
		anim_state.name = "AnimationStateMachine"
		add_child(anim_state)
		anim_state.setup(self)
	_setup_animation_states()
	_apply_facing()
	return true


## 子类必须覆盖：建好具体播放器（要已经 `setup(def)` 过），失败返回 null
func _create_animator() -> ReanimAnimator:
	return null


## 子类覆盖：往 `anim_state` 登记本角色的动画状态（此时 `animator` 已就绪）
func _setup_animation_states() -> void:
	pass


## 这个实体是否**必须**有动画：植物 / 僵尸必须；子弹这类可以只有逻辑 / 一张贴图，覆盖成 false
func _requires_animator() -> bool:
	return true


## 日志前缀（子类覆盖成 "Plant" / "Zombie"，日志里才分得清是谁）
func _log_tag() -> String:
	return "Entity"
#endregion
