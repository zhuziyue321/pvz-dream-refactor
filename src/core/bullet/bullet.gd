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
## 投手抛物线的飞行时长（原版 `Fire()` 用 120 tick 反推水平速度，即 1.2 秒）
const LOB_FLIGHT_SECONDS := 1.2
## 原版抛物线的初速修正 `mVelZ = aRangeY / 120 - 7`（px/tick）
const LOB_VZ_BIAS := 7.0
## 抛物线落到这条高度以下就算砸地（原版 `if (mPosZ > 80) Die()`）
const LOB_GROUND_Z := 80.0
## 抛物线出生后至少飞这么久才允许命中（原版 `if (mProjectileAge < 20) return`）
const LOB_HIT_MIN_AGE := 0.2
## 落点相对目标僵尸的提前量（原版 `aPosX = 目标 x + 50 - 出膛 x - 30`）
const LOB_LEAD_X := 50.0
const LOB_TRAIL_X := 30.0
## 最近也要飞这么远（原版 `ClampFloat(aVelX, 40.0f, ...)` 的下限）
const LOB_MIN_RANGE_X := 40.0
## 玉米加农炮：爆炸半径 / 行扩 / 伤害（原版 `KillAllZombiesInRadius(..., 115, 1, ..., 1800)`）
const COB_RADIUS := 115.0
const COB_ROW_RANGE := 1
const COB_DAMAGE := 1800
## 玉米炮飞行弧的抬升高度（本作近似，原版是直接飞出屏幕）
const COB_ARC_HEIGHT := 180.0
## 子弹影子的贴图（原版 `IMAGE_PEA_SHADOWS`：42x9，两列 = 白天 / 夜晚，每格 21x9）
const SHADOW_TEXTURE := "res://pak/images/pea_shadows.png"
## 影子贴图的列数（0 = 白天，1 = 夜晚）
const SHADOW_COLUMNS := 2
## 影子落点：原版 `mShadowY = GridToPixelY(gridX, row) + 67`（贴图左上角）
const SHADOW_GROUND_OFFSET := 67.0
## 每类弹的光影偏移 / 缩放（原版 `Projectile::DrawShadow()` 的 switch；
## 没列到的弹种走默认 `偏移 (0, 0) / 缩放 1`，原版同样如此）
const SHADOW_STYLES: Dictionary = {
	&"pvz:pea": {"x": 3.0, "scale": 1.0},
	&"pvz:zombie_pea": {"x": 3.0, "scale": 1.0},
	&"pvz:snowpea": {"x": -1.0, "scale": 1.3},
	&"pvz:star": {"x": 7.0, "scale": 1.0},
	&"pvz:cabbage": {"x": 3.0, "y": 10.0, "scale": 1.6},
	&"pvz:kernel": {"x": 3.0, "y": 10.0, "scale": 1.6},
	&"pvz:butter": {"x": 3.0, "y": 10.0, "scale": 1.6},
	&"pvz:melon": {"x": 3.0, "y": 10.0, "scale": 1.6},
	&"pvz:wintermelon": {"x": 3.0, "y": 10.0, "scale": 1.6},
	&"pvz:fireball": {"x": 0.0, "scale": 1.4},
}
## 原版不画 pea 影子的弹种：孢子直接 return；玉米炮另有 `CobCannon_target_shadow`（本作未接）
const SHADOW_EXCLUDED: Array[StringName] = [&"pvz:puff", &"pvz:cobbig"]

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
## 地面影子（原版 `Projectile::DrawShadow()`）；`shadow_y` 是贴图左上角的行地面 y
var _bullet_shadow: Sprite2D = null
## 影子落点（由发射方按行算，`NAN` = 不画；见 `Plant.get_bullet_shadow_y()`）
var shadow_y := NAN
## 抛物线影子的坡度基准：`launch_lobbed()` 记下出膛点的 `ground_delta`
var _lob_ground_origin := 0.0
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
## 投手抛物线：是否按「目标点」起算（`launch_lobbed()` 打开）
var _lob_aimed := false
## 抛物线高度（相对出膛点，px；负数 = 在空中，`mPosZ`）
var _lob_pos_z := 0.0
## 抛物线竖直速度（px/s，`mVelZ`）
var _lob_vel_z := 0.0
## 允许撞僵尸的高度门限（`mPosZ > 它`；原版卷心菜 -30 / 西瓜 -35 / 黄油 -32）
var _lob_min_z := -30.0
## 落到多深算「已经入地」直接收场（原版 80；篮球这种大落差弹种单独放宽）
var _lob_ground_z := 80.0
## 出膛点的 y（`mPosY` 的初值）
var _lob_origin_y := 0.0
## 屋顶坡度补偿：给 x，返回这段水平位移对应的行高度变化（`mPosY` 跟着走、`mPosZ` 反补）
var _lob_ground_delta: Callable = Callable()
## 已经落到「可命中高度」以下（`mPosZ > mMinCollisionZ`），才允许结算命中
var _lob_hittable := false
## 玉米加农炮：出膛点 / 落点 / 飞行时长（`MOTION_COB`）
var _cob_from := Vector2.ZERO
var _cob_to := Vector2.ZERO
var _cob_flight := 1.2
## 玉米炮已经落地结算过（避免同帧重复爆）
var _cob_arrived := false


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
		_setup_bullet_shadow()
		return true
	if definition.reanim_path != "":
		if animator == null:
			Log.error("Bullet：动画建立失败（%s）" % String(definition.id))
			return false
		_setup_bullet_shadow()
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


## 从 `from` 发射。`direction_index` 给杨桃选 5 个方向之一；`target` 给追踪弹用；
## `shadow_y_arg` 是影子落点（见 `Plant.get_bullet_shadow_y()`；不传就在入场后按所在行现算）
func launch(from: Vector2, direction_index: int = 0, target: Node2D = null,
		shadow_y_arg: float = NAN) -> void:
	if definition == null:
		Log.warn("Bullet：还没 setup，launch 被忽略")
		return
	position = from
	age = 0.0
	_hit_targets.clear()
	_target = target
	shadow_y = shadow_y_arg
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
		BulletDef.MOTION_COB:
			velocity = Vector2.ZERO
		_:
			velocity = Vector2(speed, 0.0)
	## 倒飞（僵尸豌豆 / 火豌豆反向）镜像贴图与动画
	set_facing(-1 if backwards else 1)
	if _sprite != null:
		_sprite.flip_h = backwards
	_update_visual()


## 投手抛物线：按目标框中心反解「下落到该高度的时刻」，再反推水平 / 竖直初速。
##
## [param from] 出膛点（已经含当前茎轨姿势）；
## [param target_rect] 目标僵尸的判定框（原版 `aZombieRect`）；
## [param ground_delta] 屋顶坡度：给 x 返回 `GetPosYBasedOnRow(x)` 相对出膛点的变化，平地传空。
##
## 原版先用 `ZombieTargetLeadX(50) - 30` 估水平落点、再按 120 tick 反推两轴速度；
## 本项目屋顶格高 85 / 斜坡 20 一格，两套近似会错开，这里改成同一组方程的解（见函数体）。
func launch_lobbed(from: Vector2, target_rect: Rect2,
		ground_delta: Callable = Callable(), shadow_y_arg: float = NAN) -> void:
	if definition == null:
		Log.warn("Bullet：还没 setup，launch_lobbed 被忽略")
		return
	position = from
	age = 0.0
	_hit_targets.clear()
	_lob_aimed = true
	_lob_origin_y = from.y
	_lob_ground_delta = ground_delta
	## 影子也要跟着屋顶坡度走：记下出膛点的坡度，每帧只补差值
	_lob_ground_origin = float(ground_delta.call(from.x)) if ground_delta.is_valid() else 0.0
	shadow_y = shadow_y_arg
	_lob_pos_z = 0.0
	_lob_hittable = false
	_lob_min_z = definition.lob_min_z
	_lob_ground_z = definition.lob_ground_z
	_accel_y = definition.lob_acc * TICKS_PER_SECOND * TICKS_PER_SECOND
	## 落点直接取目标框中心：原版先按「僵尸中心 + 50 - 出膛 - 30」估，再把竖直速度
	## 按 120 tick 反推；本项目屋顶格子高 85、斜坡 20/格，按原版两个独立近似会左右错开，
	## 所以这里解同一组抛物线：给定落点高度，求出「下落到该高度的时刻」，水平速度按这个时刻反推。
	##
	##   z(t) = v0·t + 0.5·a·t²，落点高度 zTarget = 目标中心 y - 出膛 y - 坡度差
	##   v0 = zTarget / 1.2 - 7（原版 `mVelZ = aRangeY/120 - 7`，换成秒）
	var target_center := target_rect.get_center()
	var ground_at_target := 0.0
	if ground_delta.is_valid():
		ground_at_target = float(ground_delta.call(target_center.x))
	var z_target := target_center.y - from.y - ground_at_target
	_lob_vel_z = z_target / LOB_FLIGHT_SECONDS - LOB_VZ_BIAS * TICKS_PER_SECOND
	var flight := LOB_FLIGHT_SECONDS
	if _accel_y > 0.0:
		var discriminant := _lob_vel_z * _lob_vel_z + 2.0 * _accel_y * z_target
		if discriminant >= 0.0:
			flight = (-_lob_vel_z + sqrt(discriminant)) / _accel_y
	flight = clampf(flight, 0.5, 2.5)
	## 水平速度带方向：植物投手目标在右、僵尸投石车目标在左（篮球）
	var dx := target_center.x - from.x
	var direction := 1.0 if dx >= 0.0 else -1.0
	velocity = Vector2(direction * maxf(absf(dx), LOB_MIN_RANGE_X) / flight, 0.0)
	_spin_deg = definition.rotation_deg
	_spin_rate_deg = 0.0
	set_facing(1 if direction > 0.0 else -1)
	if _sprite != null:
		_sprite.flip_h = direction < 0.0
	_update_lob_rotation()
	_update_visual()


## 玉米加农炮：从炮口飞到落点（`MOTION_COB`），到点结算 115 半径 / 1800 伤害
##
## 原版 `CobCannonFire()` 是「先向上飞出屏幕 → 传送到 `mTargetX/mTargetY` 上方 → 竖直落下」，
## 本作没有越屏这一步，换成 1.2 秒的抛物线弧，落点与伤害圈照原版。
func launch_cob(from: Vector2, target_center: Vector2, flight_seconds: float = 1.2) -> void:
	if definition == null:
		Log.warn("Bullet：还没 setup，launch_cob 被忽略")
		return
	position = from
	age = 0.0
	_hit_targets.clear()
	_cob_from = from
	_cob_to = target_center
	_cob_flight = maxf(flight_seconds, 0.1)
	_cob_arrived = false
	_lob_aimed = false
	_spin_deg = 0.0
	_spin_rate_deg = 0.0
	set_facing(1)
	_update_visual()


## 推进一帧；宿主也可以关掉 `_process` 自己每 tick 调
func advance(delta: float) -> void:
	if definition == null or not is_alive():
		return
	age += delta
	_drive(delta)
	if not _lob_aimed:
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
			if _lob_aimed:
				_drive_lobbed(delta)
			else:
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
		BulletDef.MOTION_COB:
			_drive_cob(delta)
		_:
			position += velocity * delta


## 玉米炮的一帧：按飞行进度在出膛点 / 落点之间插值，并抬一条弧；到点就炸
func _drive_cob(delta: float) -> void:
	var t := clampf(age / _cob_flight, 0.0, 1.0)
	var from_center := _cob_from + _base_size * 0.5
	var center := from_center.lerp(_cob_to, t) - Vector2(0.0, sin(PI * t) * COB_ARC_HEIGHT)
	position = center - _base_size * 0.5
	_spin_deg += 540.0 * delta
	if t >= 1.0 and not _cob_arrived:
		_explode_cob()


## 玉米炮落地：半径 115、上下各扩一行、每只 1800（原版 `KillAllZombiesInRadius`）
func _explode_cob() -> void:
	_cob_arrived = true
	var parent := get_parent()
	var center := _cob_to
	if parent != null:
		for child: Node in parent.get_children():
			var zombie := child as Zombie
			if zombie == null or not zombie.is_alive():
				continue
			if not zombie.is_boss() and absi(zombie.lane - lane) > COB_ROW_RANGE:
				continue
			if not zombie.effected_by_damage(get_damage_flags()):
				continue
			if _distance_to_rect(center, zombie.get_zombie_rect()) > COB_RADIUS:
				continue
			zombie.take_damage(DamageKeys.create(COB_DAMAGE, self, 0,
					DamageKeys.TYPE_EXPLOSION, {}))
	die()


## 点到矩形的最短距离（玉米炮圆形伤害圈用）
static func _distance_to_rect(point: Vector2, rect: Rect2) -> float:
	var closest := Vector2(
			clampf(point.x, rect.position.x, rect.position.x + rect.size.x),
			clampf(point.y, rect.position.y, rect.position.y + rect.size.y))
	return point.distance_to(closest)


## 投手抛物线的一帧：`mPosZ` 积高度、`mPosY` 跟地面（屋顶坡）、
## 落到 `mMinCollisionZ` 以下才允许命中，砸到 `mPosZ > 80` 就收场。
##
## 原版 `Projectile::UpdateLobMotion()` + `UpdateMotion()` 的坡度补偿：
##   · `mPosZ += mVelZ + 0.5 * mAccZ`、`mVelZ += mAccZ`；
##   · `mPosX += mVelX`；
##   · `mPosY += 新地面 - 旧地面`，同时 `mPosZ -= 同样的差`，画面 y 保持连续。
func _drive_lobbed(delta: float) -> void:
	var ticks := delta * TICKS_PER_SECOND
	_lob_vel_z += _accel_y * delta
	_lob_pos_z += _lob_vel_z * delta
	position.x += velocity.x * delta
	var ground_delta := 0.0
	if _lob_ground_delta.is_valid():
		ground_delta = float(_lob_ground_delta.call(position.x))
	position.y = _lob_origin_y + _lob_pos_z + ground_delta
	_update_lob_rotation()
	if age >= LOB_HIT_MIN_AGE and _lob_vel_z > 0.0:
		_lob_hittable = true
	if _lob_pos_z > _lob_ground_z:
		die()


## 原版 `mRotation = 0.3f - 0.7f * mVelZ * PI * 0.25f`：投手弹按竖直速度翻跟头
func _update_lob_rotation() -> void:
	var vel_z_per_tick := _lob_vel_z / TICKS_PER_SECOND
	_spin_deg = rad_to_deg(0.3 - 0.7 * vel_z_per_tick * PI * 0.25)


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
	_update_bullet_shadow()


## 地面影子（原版 `Projectile::DrawShadow()`）：贴在所在行地面上，跟着弹体 x 走、按飞行高度缩小
func _setup_bullet_shadow() -> void:
	if definition == null or definition.id in SHADOW_EXCLUDED or _bullet_shadow != null:
		return
	var texture := AssetRegistry.get_texture(SHADOW_TEXTURE)
	if texture == null:
		Log.warn("Bullet：影子贴图取不到（%s）" % SHADOW_TEXTURE)
		return
	_bullet_shadow = Sprite2D.new()
	_bullet_shadow.name = "BulletShadow"
	_bullet_shadow.texture = texture
	_bullet_shadow.hframes = SHADOW_COLUMNS
	_bullet_shadow.centered = false
	_bullet_shadow.z_index = -1
	_bullet_shadow.visible = false
	add_child(_bullet_shadow)
	move_child(_bullet_shadow, 0)


## 白天 / 夜晚两张影子（原版 `IMAGE_PEA_SHADOWS` 的帧 0 / 1）
func _sync_bullet_shadow_frame() -> void:
	if _bullet_shadow == null:
		return
	var map := _find_battle_map()
	_bullet_shadow.frame = 1 if map != null and map.is_night() else 0


func _update_bullet_shadow() -> void:
	if _bullet_shadow == null or definition == null:
		return
	if is_nan(shadow_y):
		shadow_y = _compute_shadow_y()
	if is_nan(shadow_y):
		_bullet_shadow.visible = false
		return
	var style: Dictionary = SHADOW_STYLES.get(definition.id, {})
	var factor := float(style.get("scale", 1.0))
	if _lob_aimed:
		## 抛物线按「离地高度」缩小（原版 200 / (clamp(-mPosZ, 0, 200) + 200)）
		factor *= 200.0 / (clampf(-_lob_pos_z, 0.0, 200.0) + 200.0)
	var offset := Vector2(float(style.get("x", 0.0)), float(style.get("y", 0.0)))
	var ground := shadow_y
	if _lob_ground_delta.is_valid():
		ground += float(_lob_ground_delta.call(position.x)) - _lob_ground_origin
	_bullet_shadow.position = Vector2(offset.x, ground - position.y + offset.y)
	_bullet_shadow.scale = Vector2(factor, factor)
	_bullet_shadow.visible = true


## 没显式传落点时按自己所在行现算（平地格高 100：行顶 + 67 就是原版 `mShadowY`）
func _compute_shadow_y() -> float:
	var map := _find_battle_map()
	if map == null or lane < 0:
		return NAN
	return map.grid_to_pixel(0, lane).y + SHADOW_GROUND_OFFSET


func _find_battle_map() -> BattleMap:
	var node := get_parent()
	while node != null:
		if node is BattleMap:
			return node as BattleMap
		node = node.get_parent()
	return null
#endregion


#region 拖尾
func _ready() -> void:
	super._ready()
	_spawn_trail()
	_sync_bullet_shadow_frame()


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


## 这颗弹是不是「按目标点起算的投手抛物线」（命中要连 y 一起判）
func is_lob_aimed() -> bool:
	return _lob_aimed


## 这个目标现在能不能打：活着 + 敌对 + 本次飞行还没打过 + 伤害范围位放行
func can_hit(target: Entity) -> bool:
	if target == null or not is_alive():
		return false
	## 投手弹要等过了最高点、开始下落才允许打（否则会在上升段擦到前面的僵尸）
	if _lob_aimed and not _lob_hittable:
		return false
	## 玉米炮飞行途中不碰任何僵尸，落点才结算
	if get_motion() == BulletDef.MOTION_COB and not _cob_arrived:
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
	if definition.id == &"pvz:cobbig" or definition.is_splash():
		return DamageKeys.TYPE_EXPLOSION
	return DamageKeys.TYPE_NORMAL


## 骑在伤害上的附加效果（受伤实体自己认领，僵尸认 `pvz:chill` / `pvz:butter`）
##
## 效果现在是字典顶层键，不再有 `pvz:effects` 子字典。
func _damage_effects() -> Dictionary:
	if definition == null:
		return {}
	var effects := {}
	if definition.chills():
		effects[DamageKeys.CHILL] = Zombie.CHILL_SECONDS
	if definition.butters():
		effects[DamageKeys.BUTTER] = Zombie.BUTTER_SECONDS
	return effects


## 命中后的表现层效果（溅射 / 撞击音 / 火焰）；伤害本身已经在 `take_damage()` 里结算完
##
## 命中演出照原版 `Projectile::DoImpact()`；受击闪白与冰冻由僵尸的 `_on_damaged()` 负责。
func _after_hit(target: Entity) -> void:
	var zombie := target as Zombie
	if zombie != null:
		ZombieParticles.hit(zombie, self)
	if definition != null and definition.is_splash():
		_apply_splash(target)


## 溅射（原版 `Projectile::DoSplashDamage()`）：主目标之外再算一圈，西瓜 / 冰西瓜允许上下各一行
##
## 判定口径（`IsZombieHitBySplash()`）：
##   · 火球把弹体框改成 100 宽、只溅本行；西瓜 / 冰西瓜用原框（60 宽）、行差 ±1；
##   · 每个副目标吃 1/3 伤害；同时命中的副目标超过 7 个时，按原版把总量压回 `伤害/3*7`；
##   · 冰西瓜的溅射也带减速（`PVZ:CHILL`）。
func _apply_splash(primary: Entity) -> void:
	var parent := get_parent()
	if parent == null or definition == null:
		return
	var rect := get_collision_rect()
	if definition.burns():
		rect.size.x = 100.0
	var splash_damage := damage / 3
	if definition.burns() and splash_damage > FIREBALL_SPLASH_CAP:
		splash_damage = FIREBALL_SPLASH_CAP
	if splash_damage <= 0:
		return
	var row_span := 0 if definition.burns() else 1
	var splash_targets: Array[Zombie] = []
	for child: Node in parent.get_children():
		var zombie := child as Zombie
		if zombie == null or zombie == primary or not zombie.is_alive():
			continue
		if not zombie.is_boss() and absi(zombie.lane - lane) > row_span:
			continue
		if not zombie.effected_by_damage(get_damage_flags()):
			continue
		if rect_overlap_x(rect, zombie.get_zombie_rect()) < 0.0:
			continue
		splash_targets.append(zombie)
	## 原版：同时在溅射里的目标超过 7 个时，把单发伤害压回「7 份 × 1/3」
	var max_total := splash_damage * 7
	if splash_damage * splash_targets.size() > max_total:
		splash_damage = maxi(damage * max_total / (splash_targets.size() * 3), 1)
	var damage_type := DamageKeys.TYPE_FIRE if definition.burns() else DamageKeys.TYPE_EXPLOSION
	var effects := _damage_effects()
	for zombie in splash_targets:
		zombie.take_damage(DamageKeys.create(splash_damage, self, 0, damage_type, effects))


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
