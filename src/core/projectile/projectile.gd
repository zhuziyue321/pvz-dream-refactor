extends Node2D
class_name Projectile
## 一颗子弹 / 投掷物实例：按 `ProjectileDef` 建外观、按原版 `ProjectileMotion` 跑位移。
##
## 只负责**表现与运动**：碰撞 / 伤害结算归未来的战斗系统，这里只暴露 `damage` 与效果标记。
## 原版是 100 tick/s，表里的 `speed` / `spin` / 抛物线加速度都是「每 tick」口径，
## 本节点统一乘 `TICKS_PER_SECOND` 换成 px/s。

## 到达 `lifetime`（孢子）或主动 `kill()` 时发出
signal expired

const TICKS_PER_SECOND := 100.0

## 定义（`setup()` 成功后才有）
var definition: ProjectileDef = null
## 逻辑原点（原版 `mPosX/mPosY`，贴图左上角；本节点 `position` 就是它）
var origin: Vector2 = Vector2.ZERO
## 速度（px/s）
var velocity: Vector2 = Vector2.ZERO
## 已存活秒数
var age: float = 0.0
## 过期 / 命中后由调用方置 true（本节点只停止运动并隐藏）
var dead: bool = false

var _sprite: Sprite2D = null
var _animator: ReanimAnimator = null
var _base_size: Vector2 = Vector2.ZERO
var _spin_deg: float = 0.0
var _spin_rate_deg: float = 0.0
var _accel_y: float = 0.0
var _target: Node2D = null


## 建外观：静态贴图（豌豆 / 西瓜 …）或 R2GA 动画场景（火豌豆 / 孢子）
##
## 每颗子弹都有自己的 `.tscn`，场景里预先放好 `Sprite`（静态）或 `Animator`
## （`ReanimAnimator`，动画）；这里只负责把 `ProjectileDef` 的参数灌进去。
## 若场景里没放节点（旧式 `Projectile.new()`），就按老路径补建，保证探针仍可用。
func setup(def: ProjectileDef) -> bool:
	if def == null:
		Log.error("Projectile：子弹定义为空，无法建立")
		return false
	if def.texture_path != "":
		var texture := AssetRegistry.get_texture(def.texture_path)
		if texture == null:
			Log.error("Projectile：取不到贴图 %s（%s）" % [def.texture_path, String(def.id)])
			return false
		_sprite = get_node_or_null(^"Sprite") as Sprite2D
		if _sprite == null:
			_sprite = Sprite2D.new()
			_sprite.name = &"Sprite"
			add_child(_sprite)
		_sprite.texture = texture
		_sprite.centered = true
		_sprite.scale = Vector2(def.scale_factor, def.scale_factor)
		_base_size = texture.get_size() * def.scale_factor
	elif def.reanim_path != "":
		_animator = get_node_or_null(^"Animator") as ReanimAnimator
		if _animator == null:
			_animator = ReanimAnimator.new()
			_animator.name = &"Animator"
			add_child(_animator)
		if not _animator.setup_scene(def.reanim_path, "Projectile"):
			return false
		if not _animator.play(def.animation, true):
			Log.warn("Projectile：动画场景里没有 %s（%s）" % [String(def.animation), String(def.id)])
	else:
		Log.error("Projectile：%s 既没有贴图也没有动画场景" % String(def.id))
		return false
	definition = def
	return true


## 从 `from` 发射。`direction_index` 给杨桃选 5 个方向中的一个；`target` 给追踪弹用
func launch(from: Vector2, direction_index: int = 0, target: Node2D = null) -> void:
	if definition == null:
		Log.warn("Projectile：还没 setup，launch 被忽略")
		return
	origin = from
	age = 0.0
	dead = false
	visible = true
	var speed := definition.speed_per_tick * TICKS_PER_SECOND
	_accel_y = definition.lob_acc * TICKS_PER_SECOND * TICKS_PER_SECOND
	_spin_deg = definition.rotation_deg
	_spin_rate_deg = definition.spin_per_tick() * TICKS_PER_SECOND
	_target = target
	var backwards := false
	match definition.motion:
		ProjectileDef.MOTION_STRAIGHT, ProjectileDef.MOTION_PUFF:
			velocity = Vector2(speed, 0.0)
		ProjectileDef.MOTION_BACKWARDS:
			velocity = Vector2(-speed, 0.0)
			backwards = true
		ProjectileDef.MOTION_STAR:
			var angle := 0.0
			if definition.star_angles.size() > 0:
				angle = definition.star_angles[direction_index % definition.star_angles.size()]
			velocity = Vector2.from_angle(deg_to_rad(angle)) * speed
		ProjectileDef.MOTION_LOBBED:
			velocity = Vector2(speed, definition.lob_vz * TICKS_PER_SECOND)
		ProjectileDef.MOTION_THREEPEATER:
			var side := -1.0 if direction_index % 2 == 0 else 1.0
			velocity = Vector2(speed, side * 3.0 * TICKS_PER_SECOND)
		ProjectileDef.MOTION_HOMING:
			velocity = Vector2(speed, 0.0)
		_:
			velocity = Vector2(speed, 0.0)
	if _sprite != null:
		_sprite.flip_h = backwards
	if _animator != null:
		## 原版火豌豆倒飞时 OverrideScale(-1, 1)
		_animator.set_facing_left(backwards)
	_update_visual()


## 推进一帧；宿主也可以关掉 `_process` 自己每 tick 调
func advance(delta: float) -> void:
	if definition == null or dead:
		return
	age += delta
	var ticks := delta * TICKS_PER_SECOND
	match definition.motion:
		ProjectileDef.MOTION_LOBBED:
			velocity.y += _accel_y * delta
			origin += velocity * delta
		ProjectileDef.MOTION_THREEPEATER:
			origin += velocity * delta
			velocity.y *= pow(0.97, ticks)
		ProjectileDef.MOTION_HOMING:
			_steer(delta)
			origin += velocity * delta
			_spin_deg = rad_to_deg(velocity.angle())
		_:
			origin += velocity * delta
	_spin_deg += _spin_rate_deg * delta
	if definition.lifetime > 0.0 and age >= definition.lifetime:
		kill()
		return
	_update_visual()


func kill() -> void:
	if dead:
		return
	dead = true
	visible = false
	expired.emit()


func _process(delta: float) -> void:
	advance(delta)


func _steer(delta: float) -> void:
	if _target == null or not is_instance_valid(_target):
		return
	var to_target: Vector2 = _target.global_position - origin
	if to_target.length_squared() < 1.0:
		return
	var desired := to_target.normalized() * definition.speed_per_tick * TICKS_PER_SECOND
	velocity = velocity.lerp(desired, clampf(delta * 3.0, 0.0, 1.0))


func _update_visual() -> void:
	position = origin
	if _sprite != null:
		_sprite.position = _base_size * 0.5
		_sprite.rotation = deg_to_rad(_spin_deg)
	if _animator != null:
		_animator.position = definition.reanim_offset
