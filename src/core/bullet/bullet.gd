class_name Bullet
extends Entity
## 一颗子弹 / 投掷物实体：外观 + 原版弹道 + 阵营 + 伤害 + 命中收场，**整套逻辑都在这一个类里**。
##
## 数据来自 `BulletDef`（`bullet` 注册表，见 `BulletData`），实例由 `BulletRegistry.create()` /
## `spawn()` 按每颗子弹自己的 `.tscn` 建：场景里预置 `Sprite`（静态贴图）或 `Animator`
## （`ReanimAnimator`，火豌豆 / 孢子）。
##
## 本类收口：
##   · 身份 / 阵营（`Entity`）/ 发射者（`source`）/ 伤害（`damage`）；
##   · 外观：静态贴图（旋转 / 缩放照原版）或 R2GA 动画（偏移照原版）；
##   · 运动：`straight` / `lobbed` / `threepeater` / `puff` / `backwards` / `star` / `homing`
##     （照原版 `ProjectileMotion`，表里是每 tick 口径，运行时 × `TICKS_PER_SECOND`）；
##   · 生命周期：`lifetime` 到期 / 命中后按穿透决定收场；
##   · 命中：阵营自检 → 扣血（伤害带类型 / 来源 / 附加效果）→ `hit_target` → `_after_hit()` → 穿透 / `die()`。
##
## 效果：`chills` 这类**数据标记**不在这里结算 —— 它们随伤害字典（`DamageKeys`）交给受伤实体
## （僵尸的 `_on_damaged()` 认 `chill`），模组因此能在 `entity.damage` 里增删效果。
## 溅射（`is_splash()`）在 `_after_hit()` 里按原版 `DoSplashDamage()` 结算（同行 1/3 伤害、火球上限 40）；
## 眩晕等还没接的效果、命中演出（`_after_hit()`）与收场（`_play_default_death()`）留给子类覆盖。
## **本类不认识任何具体子弹**。
##
## 建法：
##   var bullet := BulletRegistry.spawn(ModLoader.registries, &"pvz:pea", global_position,
##           Entity.Faction.PLANT, peashooter)
##   add_child(bullet)
## 也可以 `Bullet.new()` + `setup(def, faction, source)` + `launch(...)`（探针 / 测试用）。
##
## 血量：子弹恒为 1（`Entity` 的通用装配要求），**不要**拿 `take_damage()` 打子弹；
## 要它消失一律走 `die()` / `hit()` / 过期，那是唯一的收场通道。

## 命中一个敌对目标时发（扣血之后、收场之前）
signal hit_target(target: Entity)

## 原版逻辑帧率（100 tick/s）：数据表里的速度 / 自转 / 抛物线加速度都是每 tick 口径
const TICKS_PER_SECOND := 100.0
## 溅射框在原弹体框基础上向右加宽的量（原版 `DoSplashDamage()`：`aDamageRect.mWidth += 100`）
const SPLASH_EXTRA_WIDTH := 100.0
## 火球单目标溅射伤害上限（原版 `if (fireball && aSplashDamage > 40) aSplashDamage = 40`）
const FIREBALL_SPLASH_CAP := 40

## 定义（`setup()` 成功后才有）
var definition: BulletDef = null
## 发射者（可为空：关卡 / 测试直接生成；只作「谁打的」依据，不参与结算）
var source: Entity = null
## 伤害（默认取 `BulletDef.damage`，允许调用方覆盖）
var damage: int = 0
## 当前速度（px/s）
var velocity: Vector2 = Vector2.ZERO
## 已存活秒数（配合 `BulletDef.lifetime`）
var age: float = 0.0
## 还能再打穿几个目标：0 = 命中即收场；-1 = 无限穿透（原版星星）
var pierce_left: int = 0
## 单颗子弹的伤害范围位覆盖；-1 = 用 `definition.damage_flags`。
## 仙人掌同一颗「尖刺」数据要在低姿态只打地面、高姿态只打空中，靠这个分叉（原版同一份数据、
## 两个 `GetDamageRangeFlags()` 返回值）。
var damage_flags_override: int = -1

## 静态贴图子弹的 `Sprite` 子节点（与 `Animator` 二选一）
var _sprite: Sprite2D = null
## 贴图原始尺寸（未乘缩放）：`centered` 精灵按它补到中心
var _cel_size: Vector2 = Vector2.ZERO
var _base_size: Vector2 = Vector2.ZERO
## 拖尾粒子（原版 `AttachParticle()`）：跟着弹体走，播完自毁
var _trail: TodParticle = null
var _spin_deg: float = 0.0
var _spin_rate_deg: float = 0.0
var _accel_y: float = 0.0
## 追踪弹的目标（`MOTION_HOMING`）
var _target: Node2D = null
## 本次飞行已结算过的目标（实例 id；带穿透的子弹不能对同一个目标打两次）
var _hit_targets: Array[int] = []
## 单发弹道覆盖（三重射手的上下两颗是 `MOTION_THREEPEATER`，中间那颗照豌豆直线）
var _motion_override: StringName = &""
## 杨桃星星的换行口径：原版 `UpdateStarMotion()` 每帧用像素 y 反算 `mRow`
## （`PixelToGridYKeepOnBoard()`），斜飞的星星因此能打到别的行
var _star_grid_top := 0.0
var _star_row_height := 0.0
var _star_rows := 0


#region 装配
## 装配：定义 → 身份 / 阵营 / 血量 / 外观；失败返回 false（已打日志）
##
## [param faction_] 阵营；传 `NONE` 且给了 `source_` 时取发射者阵营
func setup(def: BulletDef, faction_: Entity.Faction = Entity.Faction.NONE,
		source_: Entity = null) -> bool:
	if def == null:
		Log.error("Bullet：子弹定义为空，无法装配")
		return false
	if def.id == &"":
		Log.error("Bullet：子弹定义缺 id（%s），装配被拒绝" % def.display_name)
		return false
	definition = def
	source = source_
	damage = def.damage
	if faction_ == Entity.Faction.NONE and source_ != null:
		faction_ = source_.faction
	if not _setup_entity(def.id, def.display_name, 1):
		return false
	set_faction(faction_)
	pierce_left = -1 if def.pierces() else 0
	return _setup_visual()


## 外观：静态贴图（场景里预置或补建 `Sprite`）或 R2GA 动画（`_create_animator()` 已挂好）
func _setup_visual() -> bool:
	if definition.texture_path != "":
		var texture := AssetRegistry.get_texture(definition.texture_path)
		if texture == null:
			Log.error("Bullet：取不到贴图 %s（%s）"
				% [definition.texture_path, String(definition.id)])
			return false
		_sprite = get_node_or_null(^"Sprite") as Sprite2D
		if _sprite == null:
			_sprite = Sprite2D.new()
			_sprite.name = &"Sprite"
			add_child(_sprite)
		_sprite.texture = texture
		_sprite.centered = true
		_sprite.scale = Vector2(definition.scale_factor, definition.scale_factor)
		_cel_size = texture.get_size()
		_base_size = _cel_size * definition.scale_factor
		return true
	if definition.reanim_path != "":
		if animator == null:
			Log.error("Bullet：动画建立失败（%s）" % String(definition.id))
			return false
		return true
	Log.error("Bullet：%s 既没有贴图也没有动画场景" % String(definition.id))
	return false


## 子弹不强制要有动画：没有 reanim 的子弹返回 null，`_requires_animator()` 放行
func _create_animator() -> ReanimAnimator:
	if definition == null or definition.reanim_path == "":
		return null
	var animator_node := get_node_or_null(^"Animator") as ReanimAnimator
	if animator_node == null:
		animator_node = ReanimAnimator.new()
	if not animator_node.setup_scene(definition.reanim_path, "Bullet"):
		if animator_node.get_parent() == null:
			animator_node.free()
		return null
	if not animator_node.play(definition.animation, true):
		Log.warn("Bullet：动画场景里没有 %s（%s）"
			% [String(definition.animation), String(definition.id)])
	return animator_node


func _requires_animator() -> bool:
	return false


## 子弹原画朝右（植物子弹的方向）；倒飞 / 僵尸子弹靠 `launch()` 镜像
func _native_facing() -> int:
	return 1


func _log_tag() -> String:
	return "Bullet"
#endregion


## 子弹压在同一行的僵尸(30) / 小推车(40)之上（Dream：`lane * 50 + 45`）
func _z_index_offset() -> int:
	return 45


#region 发射 / 运动
## 单发覆盖弹道（三重射手）：在 `launch()` 之前设，空 = 照定义
func set_motion_override(motion: StringName) -> void:
	_motion_override = motion


## 本颗子弹实际用的弹道
func get_motion() -> StringName:
	if _motion_override != &"":
		return _motion_override
	return definition.motion if definition != null else &""


## 杨桃星星的换行口径（`BattleMap` 的格高 / 行数）：斜飞时按 y 重算 `lane`
func set_star_grid(top: float, row_height: float, rows: int) -> void:
	_star_grid_top = top
	_star_row_height = row_height
	_star_rows = rows


## 从 `from` 发射。`direction_index` 给杨桃选 5 个方向之一；`target` 给追踪弹用
func launch(from: Vector2, direction_index: int = 0, target: Node2D = null) -> void:
	if definition == null:
		Log.warn("Bullet：还没 setup，launch 被忽略")
		return
	position = from
	age = 0.0
	_hit_targets.clear()
	_target = target
	var speed := definition.speed_per_tick * TICKS_PER_SECOND
	_accel_y = definition.lob_acc * TICKS_PER_SECOND * TICKS_PER_SECOND
	_spin_deg = definition.rotation_deg
	_spin_rate_deg = definition.spin_per_tick() * TICKS_PER_SECOND
	var backwards := false
	match get_motion():
		BulletDef.MOTION_STRAIGHT, BulletDef.MOTION_PUFF:
			velocity = Vector2(speed, 0.0)
		BulletDef.MOTION_BACKWARDS:
			velocity = Vector2(-speed, 0.0)
			backwards = true
		BulletDef.MOTION_STAR:
			var angle := 0.0
			if definition.star_angles.size() > 0:
				angle = definition.star_angles[direction_index % definition.star_angles.size()]
			velocity = Vector2.from_angle(deg_to_rad(angle)) * speed
		BulletDef.MOTION_LOBBED:
			velocity = Vector2(speed, definition.lob_vz * TICKS_PER_SECOND)
		BulletDef.MOTION_THREEPEATER:
			var side := -1.0 if direction_index % 2 == 0 else 1.0
			velocity = Vector2(speed, side * 3.0 * TICKS_PER_SECOND)
		BulletDef.MOTION_HOMING:
			velocity = Vector2(speed, 0.0)
		_:
			velocity = Vector2(speed, 0.0)
	## 倒飞（僵尸豌豆 / 火豌豆反向）镜像贴图与动画
	set_facing(-1 if backwards else 1)
	if _sprite != null:
		_sprite.flip_h = backwards
	_update_visual()


## 推进一帧；宿主也可以关掉 `_process` 自己每 tick 调
func advance(delta: float) -> void:
	if definition == null or not is_alive():
		return
	age += delta
	_drive(delta)
	_spin_deg += _spin_rate_deg * delta
	if definition.lifetime > 0.0 and age >= definition.lifetime:
		die()
		return
	_update_visual()


## 弹道：默认按 `BulletDef.motion` 推进；新运动类型覆盖它
func _drive(delta: float) -> void:
	var ticks := delta * TICKS_PER_SECOND
	match get_motion():
		BulletDef.MOTION_LOBBED:
			velocity.y += _accel_y * delta
			position += velocity * delta
		BulletDef.MOTION_THREEPEATER:
			position += velocity * delta
			velocity.y *= pow(0.97, ticks)
		BulletDef.MOTION_HOMING:
			_steer(delta)
			position += velocity * delta
			_spin_deg = rad_to_deg(velocity.angle())
		BulletDef.MOTION_STAR:
			position += velocity * delta
			_sync_star_lane()
		_:
			position += velocity * delta


## 星星换行：原版 `PixelToGridYKeepOnBoard()`；飞出上下边界就收场（原版 `mPosY > 600 || < 0`）
func _sync_star_lane() -> void:
	if _star_rows <= 0 or _star_row_height <= 0.0:
		return
	if position.y < -40.0 or position.y > _star_grid_top + _star_rows * _star_row_height:
		die()
		return
	var new_lane := clampi(int(floor((position.y - _star_grid_top) / _star_row_height)),
			0, _star_rows - 1)
	if new_lane != lane:
		set_cell(new_lane)


func _process(delta: float) -> void:
	advance(delta)


## 追踪：朝目标转（原版 `UpdateHomingMotion` 的近似实现）
func _steer(delta: float) -> void:
	if _target == null or not is_instance_valid(_target):
		return
	var to_target := _target.global_position - position
	if to_target.length_squared() < 1.0:
		return
	var desired := to_target.normalized() * definition.speed_per_tick * TICKS_PER_SECOND
	velocity = velocity.lerp(desired, clampf(delta * 3.0, 0.0, 1.0))


func _update_visual() -> void:
	if _sprite != null:
		## 原版贴图按左上角画在 (mPosX, mPosY)，这里把子节点补到中心
		_sprite.position = _cel_size * 0.5
		_sprite.rotation = deg_to_rad(_spin_deg)
		## 出场缩放：原版孢子 `TodAnimateCurveFloat(0, 30, age, 0.3, 1.0, LINEAR)`
		var factor := definition.scale_factor
		if definition.scale_from > 0.0 and definition.scale_ramp > 0.0:
			factor = lerpf(definition.scale_from, definition.scale_factor,
					clampf(age / definition.scale_ramp, 0.0, 1.0))
		_sprite.scale = Vector2(factor, factor)
	if animator != null:
		animator.position = definition.reanim_offset
#endregion


#region 拖尾
func _ready() -> void:
	super._ready()
	_spawn_trail()


## 拖尾：原版 `Projectile::Projectile()` 里 `AttachParticle(mAttachmentID, ..., 13, 13)`；
## 跟着弹体走，参数表的 `follow` 由这里补（相对草坪层的坐标）
func _spawn_trail() -> void:
	if definition == null or definition.trail.is_empty() or _trail != null:
		return
	var parent := get_parent()
	if parent == null:
		return
	var offset := definition.trail_offset
	## 别直接捕获 `self`：弹体先收场、拖尾粒子还活着的那几帧里，捕获的节点已经被释放，
	## GDScript 每帧报 `Lambda capture at index 0 was freed`，接着取 `.position` 就在 Nil 上崩。
	## 捕获 `WeakRef`（自己是 RefCounted，不跟着弹体死）+ 一个共享的「最后位置」数组：
	## 弹体在就读它，弹体没了就停在最后位置（原版挂点失效后粒子也是原地飘完）。
	var host: WeakRef = weakref(self)
	var anchor: Array[Vector2] = [position]
	var trail_def := definition.trail.duplicate()
	trail_def["follow"] = func() -> Vector2:
		var node: Node2D = host.get_ref() as Node2D
		if node != null and not node.is_queued_for_deletion():
			anchor[0] = node.position
		return anchor[0] + offset
	_trail = TodParticle.spawn(parent, position + offset, trail_def)
#endregion


#region 命中
## 碰撞矩形（原版 `Projectile::GetProjectileRect()`）；位置口径与原版一致：`position` 是 40x40 框左上角
##
## 原版只给几种弹型开特例，其余都是 `Rect(mX, mY, mWidth=40, mHeight=40)`：
##   · 豌豆 / 寒冰 / 僵尸豌豆：`(mX-15, mWidth+15=55)`；
##   · 西瓜 / 冰西瓜：`(mX+20, 60)`；尖刺：`(mX-25, 65)`；火豌豆：`(mWidth-10=30)`
##     （火豌豆的贴图比 40 宽，原版按 40 的框打，别拿贴图尺寸算）；
##   · 玉米炮：以画面中心为心的 `230x230`（原版 `mWidth/mHeight` 是贴图尺寸）；
##   · **孢子（puff）走 default 40x40**，不享受豌豆的加宽。
func get_collision_rect() -> Rect2:
	if definition == null:
		return Rect2(position, Vector2(40.0, 40.0))
	match definition.id:
		&"pvz:pea", &"pvz:snowpea", &"pvz:zombie_pea":
			return Rect2(position + Vector2(-15.0, 0.0), Vector2(55.0, 40.0))
		&"pvz:melon", &"pvz:wintermelon":
			return Rect2(position + Vector2(20.0, 0.0), Vector2(60.0, 40.0))
		&"pvz:spike":
			return Rect2(position + Vector2(-25.0, 0.0), Vector2(65.0, 40.0))
		&"pvz:fireball":
			return Rect2(position, Vector2(30.0, 40.0))
		&"pvz:cobbig":
			return Rect2(position + _base_size * 0.5 - Vector2(115.0, 115.0), Vector2(230.0, 230.0))
		_:
			return Rect2(position, Vector2(40.0, 40.0))


## 本次伤害用哪套范围位：有单颗覆盖就用覆盖，否则取数据表
func get_damage_flags() -> int:
	if damage_flags_override >= 0:
		return damage_flags_override
	return definition.damage_flags if definition != null else 0


## 这个目标现在能不能打：活着 + 敌对 + 本次飞行还没打过 + 伤害范围位放行
func can_hit(target: Entity) -> bool:
	if target == null or not is_alive():
		return false
	if not target.is_alive():
		return false
	if not is_hostile_to(target):
		return false
	if _hit_targets.has(target.get_instance_id()):
		return false
	var zombie := target as Zombie
	if zombie != null and not zombie.effected_by_damage(get_damage_flags()):
		return false
	return true


## 命中：自检 → 扣血（子弹本身是这次伤害的直接来源）→ `hit_target` → 子类扩展 → 按穿透决定继续飞还是收场
##
## 返回是否真的结算了（同阵营 / 中立 / 重复命中 / 已死不结算，返回 false）。
func hit(target: Entity) -> bool:
	if not can_hit(target):
		return false
	_hit_targets.append(target.get_instance_id())
	var damage_type := _damage_type()
	var damage_effects := _damage_effects()
	target.take_damage(DamageKeys.create(damage, self, 0, damage_type, damage_effects))
	hit_target.emit(target)
	CoreEvents.emit(CoreEvents.BULLET_HIT, {
		"bullet": self,
		"target": target,
		"damage": damage,
		"source": source,
		"type": damage_type,
		"effects": damage_effects,
	})
	_after_hit(target)
	if pierce_left < 0:
		return true
	if pierce_left > 0:
		pierce_left -= 1
		return true
	die()
	return true


## 这发子弹的伤害类型（给模组 / 宿主判断用；结算本身不靠它）
func _damage_type() -> StringName:
	if definition == null:
		return DamageKeys.TYPE_NORMAL
	if definition.chills():
		return DamageKeys.TYPE_CHILL
	if definition.burns():
		return DamageKeys.TYPE_FIRE
	if definition.is_splash():
		return DamageKeys.TYPE_EXPLOSION
	return DamageKeys.TYPE_NORMAL


## 骑在伤害上的附加效果（受伤实体自己认领，僵尸认 `pvz:chill`）
##
## 效果现在是字典顶层键，不再有 `pvz:effects` 子字典。目前只有减速；
## 燃烧（`burns`）/ 眩晕（`stuns`）/ 黄油（`butters`）要等僵尸侧状态落地后
## 在这里加键、并在 `Zombie._on_damaged()` 加对应分支 —— 数据标记已经在了，缺的是结算。
func _damage_effects() -> Dictionary:
	if definition != null and definition.chills():
		return {DamageKeys.CHILL: Zombie.CHILL_SECONDS}
	return {}


## 命中后的表现层效果（溅射 / 撞击音 / 火焰）；伤害本身已经在 `take_damage()` 里结算完
##
## 命中演出照原版 `Projectile::DoImpact()`；受击闪白与冰冻由僵尸的 `_on_damaged()` 负责。
func _after_hit(target: Entity) -> void:
	var zombie := target as Zombie
	if zombie != null:
		ZombieParticles.hit(zombie, self)
	if definition != null and definition.is_splash():
		_apply_splash(target)


## 溅射（原版 `Projectile::DoSplashDamage()`）：主目标之外、同一行的僵尸再吃 1/3 伤害
##
## 判定口径：弹体框向**右**加宽 100（原版 `aDamageRect.mWidth += 100`），只算横轴；
## 火球 / 西瓜 / 冰西瓜只溅本行（`IsZombieHitBySplash()` 的行偏差为 0），
## 火球的单目标溅射上限 40（`mDamage / 3`，40 已到顶）。
func _apply_splash(primary: Entity) -> void:
	var parent := get_parent()
	if parent == null or definition == null:
		return
	var rect := get_collision_rect()
	rect.size.x += SPLASH_EXTRA_WIDTH
	var splash_damage := damage / 3
	if definition.burns() and splash_damage > FIREBALL_SPLASH_CAP:
		splash_damage = FIREBALL_SPLASH_CAP
	if splash_damage <= 0:
		return
	var damage_type := DamageKeys.TYPE_FIRE if definition.burns() else DamageKeys.TYPE_EXPLOSION
	for child: Node in parent.get_children():
		var zombie := child as Zombie
		if zombie == null or zombie == primary or not zombie.is_alive():
			continue
		if not zombie.is_boss() and zombie.lane != lane:
			continue
		if not zombie.effected_by_damage(get_damage_flags()):
			continue
		if rect_overlap_x(rect, zombie.get_zombie_rect()) < 0.0:
			continue
		zombie.take_damage(DamageKeys.create(splash_damage, self, 0, damage_type))


## 只算横轴的重叠量（溅射沿用原版 `GetRectOverlap()` 的口径）
static func rect_overlap_x(a: Rect2, b: Rect2) -> float:
	return minf(a.position.x + a.size.x, b.position.x + b.size.x) \
			- maxf(a.position.x, b.position.x)
#endregion


#region 收场
## 命中 / 过期：先隐藏并停动画，再移除（子类要播命中特效就覆盖这里，播完再 `_dispose()`）
##
## 子弹没有别的死法，其它死亡方法也都汇到默认收场。
func _play_default_death() -> void:
	visible = false
	stop_animation()
	_dispose()
#endregion
