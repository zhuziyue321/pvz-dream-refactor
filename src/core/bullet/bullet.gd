class_name Bullet
extends Entity
## 子弹基类：飞出去、撞到敌对目标、结算一次伤害、按穿透或收场消失。
##
## 本类收口所有子弹的共性：
##   · 身份（`id`）/ 阵营（`faction`，一般取发射者的）/ 发射者（`source`）；
##   · 伤害（`damage`）与命中（`hit()`：阵营自检 → 扣血 → `hit_target` → 穿透 / 消失）；
##   · 飞行方向与速度（`launch()`），默认直线推进（`_advance()`）。
##
## 差异点留给子类：抛物线 / 追踪弹道覆盖 `_advance()`；溅射 / 减速 / 特殊命中覆盖 `_after_hit()`；
## 命中演出覆盖 `_on_died()`。**本类不认识任何具体子弹**。
##
## 建法（装配顺序与其他实体一致：`setup()` → `add_child()` → `launch()`）：
##   var bullet := Bullet.new()
##   bullet.setup(&"pvz:pea", Entity.Faction.PLANT, 20, "", peashooter)
##   bullet.set_cell(2)
##   add_child(bullet)
##   bullet.launch(1, 300.0)      ## 朝右 300 像素/秒
##
## 动画：`setup()` 的 `scene_path` 可空 —— 原版豌豆这类「一张贴图」的子弹不需要 R2GA 场景，
## 留空就是纯逻辑节点（视觉由子类自己挂 `Sprite2D`）；给路径时挂通用 `ReanimAnimator`，
## 播哪个动作由子类点名（`play_animation(完整动画名)`，子弹没有角色别名表）。
##
## 血量：子弹恒为 1（`Entity` 的通用装配要求），**不要**拿 `take_damage()` 打子弹；
## 要它消失一律走 `die()` / `hit()`，那是唯一的收场通道。

## 命中一个敌对目标时发（扣血之后、收场之前）
signal hit_target(target: Entity)

## 伤害（0 也算命中，只是不掉血；留给「只上状态」的子弹）
var damage: int = 0
## 发射者（可为空：关卡 / 测试直接生成；只作「谁打的」依据，不参与结算）
var source: Entity = null
## 飞行方向：1 = 朝右（植物子弹），-1 = 朝左（僵尸子弹）
var direction: int = 1
## 速度（像素/秒；0 = 不自动前进，由子类自己推进）
var speed: float = 0.0
## 还能再打穿几个目标（0 = 命中即消失；> 0 时命中后减一继续飞）
var pierce_left: int = 0

## 动画场景（空 = 无动画；`_create_animator()` 读它）
var animation_scene: String = ""
## 本次飞行已结算过的目标（实例 id；带穿透的子弹不能对同一个目标打两次）
var _hit_targets: Array[int] = []


## 装配：身份 / 阵营 / 伤害 / 可选动画 / 发射者；失败返回 false（已打日志）
##
## [param bullet_id] 带命名空间的子弹 id（`pvz:pea`，只作标识与日志）
## [param faction_] 阵营（一般写 `source.faction`；僵尸子弹是 ZOMBIE）
## [param damage_] 伤害，负数按 0 处理
## [param scene_path] R2GA 动画场景，可空
## [param source_] 发射者，可空
func setup(bullet_id: StringName, faction_: Faction, damage_: int,
		scene_path: String = "", source_: Entity = null) -> bool:
	if bullet_id == &"":
		Log.error("Bullet：子弹 id 为空，装配被拒绝")
		return false
	animation_scene = scene_path
	source = source_
	damage = maxi(damage_, 0)
	var ok := _setup_entity(bullet_id, String(bullet_id), 1)
	if ok:
		set_faction(faction_)
	return ok


## 起飞：方向（1 右 / -1 左）+ 速度（像素/秒，负数按 0 处理）
func launch(dir: int = 1, speed_: float = 0.0) -> void:
	direction = -1 if dir < 0 else 1
	speed = maxf(speed_, 0.0)
	## 子弹原画朝右（`_native_facing() = 1`），朝左时镜像
	set_facing(direction)


#region 飞行
func _physics_process(delta: float) -> void:
	if speed <= 0.0 or not is_alive():
		return
	_advance(delta)


## 推进一帧：默认直线（像素/秒）。抛物线 / 追踪 / 撞地反弹的子类覆盖它
func _advance(delta: float) -> void:
	position.x += float(direction) * speed * delta
#endregion


#region 命中
## 这个目标现在能不能打：活着 + 敌对 + 本次飞行还没打过
func can_hit(target: Entity) -> bool:
	if target == null or not is_alive():
		return false
	if not is_hostile_to(target):
		return false
	return not _hit_targets.has(target.get_instance_id())


## 命中：自检 → 扣血 → `hit_target` → 子类扩展 → 按穿透决定继续飞还是收场
##
## 返回是否真的结算了（同阵营 / 中立 / 重复命中 / 已死不结算，返回 false）。
func hit(target: Entity) -> bool:
	if not can_hit(target):
		return false
	_hit_targets.append(target.get_instance_id())
	target.take_damage(damage)
	hit_target.emit(target)
	_after_hit(target)
	if pierce_left > 0:
		pierce_left -= 1
		return true
	die()
	return true


## 命中后的子类扩展（溅射 / 减速 / 特殊效果；默认什么都不做）
func _after_hit(_target: Entity) -> void:
	pass
#endregion


#region 装配钩子
## 子弹不强制要有动画：`scene_path` 为空返回 null，`_requires_animator()` 放行
func _create_animator() -> ReanimAnimator:
	if animation_scene == "":
		return null
	var bullet_animator := ReanimAnimator.new()
	if not bullet_animator.setup_scene(animation_scene, "Bullet"):
		bullet_animator.free()
		return null
	return bullet_animator


func _requires_animator() -> bool:
	return false


## 子弹原画朝右（植物子弹的方向）；僵尸子弹靠 `launch(-1, …)` 镜像
func _native_facing() -> int:
	return 1


func _log_tag() -> String:
	return "Bullet"
#endregion


#region 收场
## 命中 / 超时收场：先停动画再移除（子类要播命中特效就覆盖这里，播完再 `_dispose()`）
func _on_died() -> void:
	stop_animation()
	_dispose()
#endregion
