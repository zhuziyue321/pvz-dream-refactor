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
##   · 生命周期：`died` / `removed` 两个信号，`die()` → 一次性的 `_on_died()` 收场。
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
##     └─ Animator（ReanimAnimator：内部再挂 R2GA 生成的 `Body`）
##
## 装配流程：`XxxRegistry.create_xxx()` → `setup(def)` → `add_child()` → `_ready()` 领 `entity_id`。
## `setup()` 里已经把动画场景实例化好了（子节点的 `add_child` 不要求入树）。

## 每行给 `z_index` 留的步长（原版按行绘制：行号越大越靠前）
const Z_INDEX_STEP := 10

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
## 动画宿主（`PlantAnimator` / `ZombieAnimator`），由子类 `_create_animator()` 给
var animator: ReanimAnimator = null
## 血量组件（状态本体），由 `_setup_entity()` 建好
var health: HealthComponent = null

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


## 按行刷新 `z_index`：同一行互相之间保持节点顺序，上方的行画在下方之后
func update_z_index() -> void:
	z_index = 0 if lane < 0 else lane * Z_INDEX_STEP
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
	if animator != null:
		animator.set_facing_left(facing != _native_facing())
#endregion


#region 动画
## 按完整动画名播放；`loop = false` 时播完停在末帧
func play_animation(anim_name: StringName, loop: bool = true, speed: float = 1.0) -> bool:
	if animator == null:
		Log.warn("%s：还没有动画宿主，播放 %s 被忽略" % [_log_tag(), String(anim_name)])
		return false
	return animator.play(anim_name, loop, speed)


## 按角色播放（`idle` / `walk` / `eat` …，由子类播放器的别名表解析）
func play_role(role: StringName, loop: bool = true, speed: float = 1.0) -> bool:
	if animator == null:
		Log.warn("%s：还没有动画宿主，角色 %s 被忽略" % [_log_tag(), String(role)])
		return false
	return animator.play_role(role, loop, speed)


func stop_animation() -> void:
	if animator != null:
		animator.stop()


## 当前播放的完整动画名；没在播是空
func get_current_animation() -> StringName:
	return animator.get_current_animation() if animator != null else &""
#endregion


#region 血量
func is_alive() -> bool:
	return health != null and health.is_alive() and not _death_started


func get_health() -> int:
	return health.current if health != null else 0


func get_max_health() -> int:
	return health.maximum if health != null else 0


## 扣血并转发；返回剩余血量。死亡由血量组件的 `died` 信号接管（走 `die()`）
func take_damage(amount: int) -> int:
	if health == null:
		Log.warn("%s：还没有血量组件，扣血 %d 被忽略" % [_log_tag(), amount])
		return 0
	return health.take_damage(amount)


func heal(amount: int) -> int:
	if health == null:
		return 0
	return health.heal(amount)


## 处决 / 主动死亡：把血量一并归零（不留「实体死了但血量还有」），再发实体死亡信号
func die() -> void:
	if _death_started:
		return
	_death_started = true
	if health != null and health.is_alive():
		health.kill()
	died.emit()
	_on_died()


## 死亡收场（子类覆盖）：默认直接移除；僵尸要先把倒地动画播完
func _on_died() -> void:
	_dispose()


## 从场上移除：发 `removed` 后 `queue_free()`（幂等，重复调用只生效一次）
func _dispose() -> void:
	if _disposed:
		return
	_disposed = true
	removed.emit()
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
	var created := _create_animator()
	if created == null:
		Log.error("%s：动画建立失败（%s）" % [_log_tag(), String(entity_key)])
		return false
	animator = created
	animator.name = "Animator"
	add_child(animator)
	_apply_facing()
	return true


## 子类必须覆盖：建好具体播放器（要已经 `setup(def)` 过），失败返回 null
func _create_animator() -> ReanimAnimator:
	return null


## 日志前缀（子类覆盖成 "Plant" / "Zombie"，日志里才分得清是谁）
func _log_tag() -> String:
	return "Entity"
#endregion
