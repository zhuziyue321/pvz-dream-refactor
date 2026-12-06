class_name TodParticle
extends Node2D
## 一次性原版粒子系统（`Sexy.TodLib::TodParticleSystem` 的简化版）：播完自己 `queue_free()`。
##
## 与 `PlantingEffect`（`src/battle/plant/planting_effect.gd`）同一套口径 —— 参数逐项照原版
## `.xml`，**原版 tick 100 次/秒**。`.xml` 里的量都是「每 tick」口径（原版 `SpawnParticle()` 拿到
## 后统一 ×0.01 写进 `mVelocity` / `mSpinPosition`），折成本作的「每秒」单位是：
##   · `LaunchSpeed` → px/秒（数值不变：0.01 px/tick × 100 tick/秒）；
##   · `ParticleSpinSpeed` → 度/秒（同前，数值不变）；
##   · `Acceleration` → px/秒²，**×100**（每 tick 加 0.01a px/tick = 每 tick 加 a px/秒 = a × 100 px/秒²）。
##     漏掉这个 ×100 重力会小两个数量级，掉头 / 掉胳膊 / 掉头盔的粒子会一路往上飘出屏幕；
##   · `LaunchAngle` 单位是度，`0` = 正下方（方向 = `(sin θ, cos θ)`，180° 即正上方）；
##   · `Friction` 每 tick 先把速度乘 `1 - f`，再加速度；
##   · `SystemAlpha "1,95 0,100"` → 前 95% 全不透明，最后 5% 线性淡到 0；
##   · 每颗粒子开局随机定格一帧（原版没开 `Animated`）。
##
## 命中溅射那批 emitter 还用到四个可选键（旧调用方不给时行为不变）：
##   · `random_angle`：原版 `LaunchAngle` 恒 0 时按圆发射器随机取 0~360°；
##   · `count_min` / `count_max`：`SpawnMinActive [6 10]` 这种区间撒点；
##   · `scale_start_min/max` + `scale_ramp_ticks`：`ParticleScale [.4 .6] [.8 1.2]`
##     这类从起始区间长到 `scale_min/max` 的轨道（`scale_ramp_ticks` 省略时按整段寿命）；
##   · `alpha`：`ParticleAlpha .9,70 0` 这类**恒定**不透明度（寿命短于轨道起点时不会淡出），
##     与 `alpha_fade_from`（`SystemAlpha` 轨道）相乘。
##
## 比种植特效多出来的两样（`ZombieHead.xml` / `ZombieArm.xml` 用到）：
##   · `ground_y`（原版 `GroundConstraint`）：粒子掉到这个本地 y 就停在地面；
##   · `bounce` / `collision_spin_min/max`（原版 `CollisionReflect` / `CollisionSpin`）：
##     落地反弹系数与落地后的自转（度/秒，同样 ×0.01 转弧度/tick）。
##
## 铺草皮粒子（`SodRoll.xml`）再补四样持续发射器的键（旧调用方不给时行为不变）：
##   · `spawn_rate` / `spawn_rate_end`：`SpawnRate 200 100` = 每秒 200→100 个，按 0.01 积到每 tick；
##   · `box_x` / `box_y`：`EmitterBoxX` / `EmitterBoxY`，[min,max] 或
##     [起点min,起点max,终点min,终点max]，按系统进度插值后随机取点；
##   · `system_position_x` / `system_position_y`：`SystemPosition` 的 [起点,终点]，
##     整个系统随铺草皮向前移动；
##   · `particle_alpha_fade_from`：`ParticleAlpha 1,70 0` 的每颗粒子淡出起点。
##
## 发光类（`Starburst.xml` 那种）再加两个键：
##   · `additive`：原版 `Additive`，走加色混合；
##   · `tint`：原版 `ParticleRed/Green/Blue` 折成一个恒色（缺省白）。
##
## 战利品光芒那支（`Award.xml`）早期补了四样：
##   · `spawn_min_active`：`SpawnMinActive 15,0 30,20 45,40` 这种「时间轴保底数量」，
##     每个 tick 把存活数补到当前档位（原版就是一直补，不是一次性撒一把）；**按 tick 的简化写法**，
##     原版轨道是百分比，新代码用下面的 `spawn_min_active_track`；
##   · `even_spacing`：原版 `EmitterType CircleEvenSpacing`，按槽位均匀分角度、再抖一点；
##   · `particle_alpha_fade_in`：`ParticleAlpha 0 1,20 1,90 0` 开头的「淡入」段；
##   · `spin_start`：`ParticleSpinAngle 270` 这种固定初始角度（`RandomLaunchSpin 0` 时用）。
##
## 上面那套「按 tick 数」的键是早期简写，跟原版轨道语义不完全等价。所以补三条**原版轨道原语**
## （`Definition.cpp::DefinitionReadFloatTrackField` / `FloatTrackEvaluate`）：
##   · `scale_track`：`[[值, 进度, 曲线]]`，进度 = **该粒子寿命的百分比**（0~1），
##     曲线 `ease_in`（= t²）/ `ease_out`（= 2t-t²）/ `linear` / `constant`；
##     `ParticleScale .4 EaseIn 10,10` 就是 `[[0.4, 0.0, "ease_in"], [10.0, 0.1]]`；
##   · `alpha_track`：同上语义，作用在 `ParticleAlpha` 上（`alpha` / 两个 fade 键的替代品）；
##   · `spawn_min_active_track`：同上语义，但进度是 **系统寿命的百分比**，
##     值是小数（原版取整），所以「1→4 在 20% 里长开」会一档一档补出来。
##   三者在场时优先于对应的旧键；旧键不动，别处的发射器照旧。
##
## 还有一个键 `follow`：一个返回 `Vector2` 的 `Callable`，每帧把整个系统挪到那个点
## （原版 `AttachParticle()` —— 战利品被点开后飞向棋盘中心，光芒得跟着走）。
##
## 绘制：`draw_set_transform()` + `draw_texture_rect_region()`，挂在实体层（原版板坐标），
## `z_index` 默认压在植物 / 僵尸之上（原版 `RENDER_LAYER_TOP`）。

## 原版粒子系统的刷新率（`TodParticle` 每 tick 更新一次；这里全部换成秒，
## 只在把 `.xml` 的 tick 口径换成秒时用得到）
const TICKS_PER_SECOND := 100.0
## 画在所有行实体之上（`RENDER_LAYER_TOP`，与 `PlantingEffect.Z_INDEX` 同值）。
## 取 4000 是 Dream 的顶层基准：行实体最高 `5 * 50 + 45 = 295`，留足余量。
const DEFAULT_Z_INDEX := 4000

## 一颗粒子（原版 `TodParticle` 的字段子集）
class Particle:
	## 这一帧在贴图上的取图矩形
	var region: Rect2 = Rect2()
	## 相对特效原点的位置，原版 `mPosition`
	var offset: Vector2 = Vector2.ZERO
	## 速度（px/秒），原版 `mVelocity` 是 px/tick
	var velocity: Vector2 = Vector2.ZERO
	## 当前旋转（弧度），原版 `mSpinPosition`
	var spin: float = 0.0
	## 旋转速度（弧度/秒），原版是弧度/tick
	var spin_speed: float = 0.0
	## 等比缩放，原版 `ParticleScale` 当前值
	var scale: float = 1.0
	## 缩放轨道的起点 / 终点 / 爬升秒数（没给轨道时三者相同）
	var scale_start: float = 1.0
	var scale_end: float = 1.0
	var scale_ramp: float = 0.01
	## 原版 `mParticleTimeValue` = age / (duration - 1 tick)，轨道求值都用它
	var time_value: float = 0.0
	## 已经活了多少秒
	var age: float = 0.0
	## 总共能活多少秒（`ParticleDuration` 折成秒）
	var duration: float = 0.01
	## 落地自转系数（原版 `CollisionSpin` 轨道的每颗粒子插值）：整条命里不变，落地时乘上速度 y
	var collision_spin := 0.0

## 参数表（调用方给的 `.xml` 翻译结果）
var _definition: Dictionary = {}
## 本次播的音效路径（空 = 不播）
var _foley := ""
var _texture: Texture2D = null
var _cel_size := Vector2.ONE
var _regions: Array[Rect2] = []
var _particles: Array[Particle] = []
## 系统已经活了多少秒（原版 `mSystemAge`）
var _system_age := 0.0
var _alpha := 1.0
## 发射器原点（SystemPosition 在其上加偏移）
var _origin := Vector2.ZERO
## 跟着谁走（原版 `AttachParticle()`）：每帧返回一个 `Vector2`
var _follow := Callable()
## SpawnRate 的未取整余量
var _spawn_accum := 0.0
## 均匀分角度已经用到第几个槽位（原版 `CircleEvenSpacing`）
var _spawn_serial := 0


#region 对外入口
## 在原地播一次粒子（节点立即入树，播完自毁）
##
## [param parent] 挂哪：草坪层（`BattleMap.get_lawn()`，坐标 = 原版 800x600 板坐标）
## [param at] 粒子系统中心（相对 `parent`）
## [param definition] `TodParticle` 参数表（键见文件头；缺省键按原版默认值兜底）
## [param foley] 同一时刻播的音效路径（`res://pak/sounds/...`；空 = 不播）
static func spawn(parent: Node, at: Vector2, definition: Dictionary,
		foley: String = "") -> TodParticle:
	if parent == null or definition.is_empty():
		return null
	var effect := TodParticle.new()
	effect.name = "TodParticle"
	effect._definition = definition
	effect._foley = foley
	effect._origin = at
	effect._follow = definition.get("follow", Callable())
	effect.position = at
	parent.add_child(effect)
	return effect
#endregion


func _ready() -> void:
	z_index = int(_definition.get("z_index", DEFAULT_Z_INDEX))
	## `Additive`：原版发光粒子（星爆 / 光线）走加色混合
	if bool(_definition.get("additive", false)):
		var additive := CanvasItemMaterial.new()
		additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		material = additive
	_play_foley()
	if not _setup_particles():
		queue_free()
		return
	set_process(true)


#region 装配
## 取贴图、切帧、撒第一批粒子；取不到贴图返回 false（已打日志）
func _setup_particles() -> bool:
	var path := String(_definition.get("texture", ""))
	_texture = AssetRegistry.get_texture(path)
	if _texture == null:
		Log.error("粒子：取不到贴图 %s" % path)
		return false
	var cols := maxi(int(_definition.get("cols", 1)), 1)
	var rows := maxi(int(_definition.get("rows", 1)), 1)
	var texture_size := _texture.get_size()
	_cel_size = Vector2(texture_size.x / float(cols), texture_size.y / float(rows))
	var frames := mini(int(_definition.get("frames", cols)), cols)
	var row := clampi(int(_definition.get("row", 0)), 0, rows - 1)
	_regions.clear()
	for frame in frames:
		_regions.append(Rect2(Vector2(float(frame) * _cel_size.x, float(row) * _cel_size.y),
			_cel_size))
	if _regions.is_empty():
		Log.error("粒子：帧表为空（%s）" % path)
		return false
	## 原版一次「补足到 SpawnMinActive 个」，这批粒子同时出生；
	## SodRoll.xml 只有 SpawnRate，没有 SpawnMinActive，所以初始批次数为 0
	var count := int(_definition.get("count", 0))
	if _definition.has("count_min") or _definition.has("count_max"):
		count = randi_range(int(_definition.get("count_min", count)),
				int(_definition.get("count_max", count)))
	if _definition.has("spawn_min_active") or _definition.has("spawn_min_active_track"):
		## 有时间轴的那支从 0 起，交给 `_spawn_min_active()` 逐 tick 补
		count = 0
	for _i in count:
		_particles.append(_make_particle())
	queue_redraw()
	return true


## 造一颗粒子：随机帧 / 缩放 / 发射角与初速 / 自转；建完当帧先走一步
## （原版 `SpawnParticle()` 末尾也调一次 `UpdateParticle()`）
func _make_particle() -> Particle:
	var particle := Particle.new()
	## 原版 `FloatTrackIsConstantZero(mLaunchAngle)` 时圆发射器随机取角度
	var angle := deg_to_rad(randf_range(
		float(_definition.get("angle_min", 0.0)), float(_definition.get("angle_max", 0.0))))
	if bool(_definition.get("random_angle", false)):
		angle = randf() * TAU
	## 原版 `EmitterType CircleEvenSpacing`：按槽位均分一圈，每颗只抖一点点
	var spacing := int(_definition.get("even_spacing", 0))
	if spacing > 0:
		angle = TAU * float(_spawn_serial % spacing) / float(spacing) \
			+ randf_range(-0.08, 0.08)
		_spawn_serial += 1
	var direction := Vector2(sin(angle), cos(angle))
	var radius := randf_range(
		float(_definition.get("radius_min", 0.0)), float(_definition.get("radius_max", 0.0)))
	## `.xml` 的 `LaunchSpeed` 是「px/0.01 秒」：直接就是 px/秒
	var speed := randf_range(
		float(_definition.get("speed_min", 0.0)), float(_definition.get("speed_max", 0.0)))
	particle.region = _regions[randi() % _regions.size()]
	if _definition.has("box_x") or _definition.has("box_y"):
		particle.offset = _random_box_offset()
	else:
		particle.offset = direction * radius
	particle.velocity = direction * speed
	particle.scale_end = randf_range(
		float(_definition.get("scale_min", 1.0)), float(_definition.get("scale_max", 1.0)))
	if _definition.has("scale_start_min") or _definition.has("scale_start_max"):
		particle.scale_start = randf_range(
			float(_definition.get("scale_start_min", 1.0)),
			float(_definition.get("scale_start_max", 1.0)))
	else:
		particle.scale_start = particle.scale_end
	var duration_base := float(_definition.get("duration",
		_definition.get("system_duration", 1)))
	var duration_min := float(_definition.get("duration_min", duration_base))
	var duration_max := float(_definition.get("duration_max", duration_min))
	var duration_ticks := randf_range(duration_min, duration_max)
	particle.duration = maxf(duration_ticks, 1.0) / TICKS_PER_SECOND
	particle.scale_ramp = maxf(
		float(_definition.get("scale_ramp_ticks", duration_ticks)), 1.0) / TICKS_PER_SECOND
	particle.scale = particle.scale_start
	if _definition.has("scale_track"):
		particle.scale = _track_eval(_definition["scale_track"], 0.0)
	if bool(_definition.get("random_launch_spin", false)):
		particle.spin = randf() * TAU
	elif _definition.has("spin_start"):
		particle.spin = deg_to_rad(float(_definition.get("spin_start", 0.0)))
	particle.spin_speed = _random_spin_speed(
		float(_definition.get("spin_min", 0.0)), float(_definition.get("spin_max", 0.0)))
	## 原版 `CollisionSpin` 轨道按 `mParticleInterp` 每颗粒子取一个固定随机值，
	## 落地那一下才用；这里同样整条命只抽一次
	particle.collision_spin = randf_range(
		float(_definition.get("collision_spin_min", 0.0)),
		float(_definition.get("collision_spin_max", 0.0)))
	## 原版 `SpawnParticle()` 末尾也调一次更新，这里按一个 tick 的量先走一步
	_advance(particle, 1.0 / TICKS_PER_SECOND)
	return particle


## 播一条 foley（走 `AssetRegistry` 缓存 + 音效池）
func _play_foley() -> void:
	if _foley.is_empty():
		return
	SoundManager.play_sfx_with_pool(AssetRegistry.get_audio(_foley))


## `.xml` 里的角速度是「度/秒」，这里直接换成弧度/秒
func _random_spin_speed(min_deg: float, max_deg: float) -> float:
	return deg_to_rad(randf_range(min_deg, max_deg))
#endregion


#region 推进
func _process(delta: float) -> void:
	if delta <= 0.0:
		return
	_sync_follow()
	_system_age += delta
	## 原版系统活到 `SystemDuration` 就整个删掉（此时 `SystemAlpha` 一般已淡到 0）
	if _system_age >= _system_duration():
		queue_free()
		return
	_alpha = _evaluate_alpha()
	_apply_system_position()
	var alive: Array[Particle] = []
	for particle: Particle in _particles:
		if _advance(particle, delta):
			alive.append(particle)
	_particles = alive
	_spawn_by_rate(delta)
	_spawn_min_active()
	## 还有「按时间轴要补」的发射器（比如第 0.1 秒才出第一颗）不能因为一时空着就自毁
	if _particles.is_empty() and not _has_pending_spawn():
		queue_free()
		return
	queue_redraw()


## 系统寿命（秒）
func _system_duration() -> float:
	return maxf(float(_definition.get("system_duration", 1)), 1.0) / TICKS_PER_SECOND


## 原版 `AttachParticle()`：整个系统跟着某个点走（战利品点开后飞向棋盘中心，光芒得跟着）
##
## 跟随者自己必须扛住「被跟随对象先没」：Lambda 里别直接捕获那个节点（节点释放后捕获值变
## null，每帧报 `Lambda capture at index 0 was freed`），要么捕获 `WeakRef`、要么捕获一个
## 记最后位置的数组（`Bullet._spawn_trail()` / `BattleScreen._follow_anchor()` 就是这套）。
## 这里是第二道闸：绑定的对象已经释放的 Callable 直接丢掉，停在最后位置。
func _sync_follow() -> void:
	if not _follow.is_valid():
		return
	var bound: Object = _follow.get_object()
	if bound != null and not is_instance_valid(bound):
		_follow = Callable()
		return
	var point: Variant = _follow.call()
	if point is Vector2:
		_origin = point
		position = _origin


## 系统还没到寿命、且后面还有粒子要补
func _has_pending_spawn() -> bool:
	if not _definition.has("spawn_rate") and not _definition.has("spawn_min_active") \
			and not _definition.has("spawn_min_active_track"):
		return false
	return _system_age < _system_duration()


## 推进一颗粒子（顺序照原版 `TodParticleEmitter::UpdateParticle()`）；
## 返回 false = 这一颗到此为止
func _advance(particle: Particle, delta: float) -> bool:
	if particle.age >= particle.duration:
		return false
	## 原版先算 `mParticleTimeValue = age / (duration - 1)`，再更新场、最后 age++
	## ——所以「画出来的这一帧」用的是加一之前的年龄
	particle.time_value = clampf(
		particle.age / maxf(particle.duration - 1.0 / TICKS_PER_SECOND, 1.0 / TICKS_PER_SECOND),
		0.0, 1.0)
	## 粒子场：先摩擦（速度 ×(1-f)），后加速度（原版每 tick `mVelocity += 0.01a`）
	## 摩擦是「每 tick 乘一次」，折成秒就是 `(1-f)^(delta*100)`
	var friction_x := clampf(float(_definition.get("friction_x", 0.0)), 0.0, 1.0)
	var friction_y := clampf(float(_definition.get("friction_y", 0.0)), 0.0, 1.0)
	var tick_step := delta * TICKS_PER_SECOND
	particle.velocity = Vector2(
		particle.velocity.x * pow(1.0 - friction_x, tick_step),
		particle.velocity.y * pow(1.0 - friction_y, tick_step))
	## 加速度的「每 tick」口径折成 px/秒² 要 ×100（见文件头）：
	## 少了它重力小 100 倍，掉头喷出来的头会一直往上飞、飞出屏幕
	particle.velocity += Vector2(
		float(_definition.get("accel_x", 0.0)),
		float(_definition.get("accel_y", 0.0))) * TICKS_PER_SECOND * delta
	particle.offset += particle.velocity * delta
	particle.spin += particle.spin_speed * delta
	particle.age += delta
	if _definition.has("scale_track"):
		particle.scale = _track_eval(_definition["scale_track"], particle.time_value)
	elif not is_equal_approx(particle.scale_start, particle.scale_end):
		var t := clampf(particle.age / particle.scale_ramp, 0.0, 1.0)
		particle.scale = lerpf(particle.scale_start, particle.scale_end, t)
	_apply_ground_constraint(particle)
	return true


## 原版 `GroundConstraint` + `CollisionReflect` / `CollisionSpin`：掉到地面就夹住，
## 按系数反弹并把自转换成「落地自转」。原版这个场**每个 tick 都判一次**（`mPosition.y`
## 一旦又低于地面就再弹），所以头会在地面上越弹越低，而不是贴住不动、也不会再飞回去。
func _apply_ground_constraint(particle: Particle) -> void:
	if not _definition.has("ground_y"):
		return
	var ground_y := float(_definition.get("ground_y", 0.0))
	if particle.offset.y <= ground_y:
		return
	particle.offset.y = ground_y
	var bounce := clampf(float(_definition.get("bounce", 0.0)), 0.0, 1.0)
	## 原版 `mSpinVelocity = mVelocity.y * (CollisionSpin / 1000)`（px/tick × 弧度/tick）；
	## 本作速度是 px/秒、自转是弧度/秒，两边各差 100 倍正好抵消，公式数值不变
	particle.spin_speed = particle.velocity.y * particle.collision_spin / 1000.0
	particle.velocity = Vector2(particle.velocity.x * bounce, -particle.velocity.y * bounce)


## 原版 `SystemAlpha` 轨道：`alpha_fade_from`（0.95）之前恒 1，之后线性淡到 0
func _evaluate_alpha() -> float:
	var fade_from := clampf(float(_definition.get("alpha_fade_from", 1.0)), 0.0, 1.0)
	var value := _system_progress()
	if value <= fade_from:
		return 1.0
	if fade_from >= 1.0:
		return 1.0
	return 1.0 - (value - fade_from) / (1.0 - fade_from)


## 原版 `SystemDuration` 上的归一化进度（0~1）；给发射器轨道共用
func _system_progress() -> float:
	return clampf(_system_age / maxf(_system_duration() - 1.0 / TICKS_PER_SECOND,
		1.0 / TICKS_PER_SECOND), 0.0, 1.0)


## 原版 `EmitterBox`：两个值 = 固定区间，四个值 = 起点区间→终点区间，按系统进度插值
func _random_box_offset() -> Vector2:
	var t := _system_progress()
	var box_x: Array = _definition.get("box_x", [0.0, 0.0])
	var box_y: Array = _definition.get("box_y", [0.0, 0.0])
	var x_min := lerpf(float(box_x[0]), float(box_x[2]) if box_x.size() > 2 else float(box_x[0]), t)
	var x_max := lerpf(float(box_x[1]), float(box_x[3]) if box_x.size() > 3 else float(box_x[1]), t)
	var y_min := lerpf(float(box_y[0]), float(box_y[2]) if box_y.size() > 2 else float(box_y[0]), t)
	var y_max := lerpf(float(box_y[1]), float(box_y[3]) if box_y.size() > 3 else float(box_y[1]), t)
	return Vector2(randf_range(x_min, x_max), randf_range(y_min, y_max))


## 原版 `SystemPosition` 场：整个发射器随时间平移（铺草皮的泥点跟着草皮卷走）
func _apply_system_position() -> void:
	if not _definition.has("system_position_x") and not _definition.has("system_position_y"):
		return
	var t := _system_progress()
	var pos_x: Array = _definition.get("system_position_x", [0.0, 0.0])
	var pos_y: Array = _definition.get("system_position_y", [0.0, 0.0])
	position = _origin + Vector2(
		lerpf(float(pos_x[0]), float(pos_x[1]), t),
		lerpf(float(pos_y[0]), float(pos_y[1]), t))


## 原版 `SpawnMinActive` 时间轴：`[[15, 0], [30, 20], [45, 40]]` 就是「第 0 秒起存活 15 个，
## 第 0.2 秒起 30 个，第 0.4 秒起 45 个」；每帧把不足的补出来
func _spawn_min_active() -> void:
	if _definition.has("spawn_min_active_track"):
		## 原版 `FloatTrackEvaluate(..., mSystemTimeValue, ...)` → 取整后补到这么多
		var target := int(_track_eval(_definition["spawn_min_active_track"], _system_progress()))
		while _particles.size() < target:
			_particles.append(_make_particle())
		return
	if not _definition.has("spawn_min_active"):
		return
	var track: Array = _definition.get("spawn_min_active", [])
	var step_target := 0
	for entry: Array in track:
		if entry.size() < 2:
			continue
		if _system_age >= float(entry[1]) / TICKS_PER_SECOND:
			step_target = maxi(step_target, int(entry[0]))
	while _particles.size() < step_target:
		_particles.append(_make_particle())


## 原版 `FloatTrackEvaluate`：节点是 `[[值, 时间(0~1), 曲线]]`，时间在该节点的**前一段**上生效；
## 两点同时间就是原版那种「阶跃」写法（`SpawnMinActive 0,18 1,18`）
static func _track_eval(track: Array, t: float) -> float:
	if track.is_empty():
		return 0.0
	var clamped := clampf(t, 0.0, 1.0)
	var first: Array = track[0]
	if clamped < float(first[1]):
		return float(first[0])
	for index in range(1, track.size()):
		var node: Array = track[index]
		var node_time := float(node[1])
		if clamped > node_time:
			continue
		var prev: Array = track[index - 1]
		var prev_time := float(prev[1])
		if is_equal_approx(prev_time, node_time):
			return float(node[0])
		var fraction := (clamped - prev_time) / (node_time - prev_time)
		return _track_curve(prev, fraction, float(prev[0]), float(node[0]))
	return float(track[track.size() - 1][0])


## 原版 `TodCurveEvaluate` 的四种曲线（`EaseIn` = t²、`EaseOut` = 2t-t²）
static func _track_curve(node: Array, t: float, from_value: float, to_value: float) -> float:
	var curve := String(node[2]) if node.size() > 2 else "linear"
	var warped := t
	match curve:
		"ease_in":
			warped = t * t
		"ease_out":
			warped = 2.0 * t - t * t
		"constant":
			warped = 0.0
	return from_value + (to_value - from_value) * warped


## 原版 `SpawnRate`：每秒粒子数，直接按秒积
func _spawn_by_rate(delta: float) -> void:
	if not _definition.has("spawn_rate"):
		return
	if _system_age >= _system_duration():
		return
	var rate := lerpf(float(_definition.get("spawn_rate", 0.0)),
		float(_definition.get("spawn_rate_end", _definition.get("spawn_rate", 0.0))),
		_system_progress())
	_spawn_accum += rate * delta
	var count := int(_spawn_accum)
	_spawn_accum -= float(count)
	for _i in count:
		_particles.append(_make_particle())
#endregion


#region 绘制
## 每颗粒子画一张居中、旋转、缩放的 cel（原版 `RenderParticle()` 的变换）
func _draw() -> void:
	if _texture == null:
		return
	var system_alpha := _alpha * float(_definition.get("alpha", 1.0))
	## 原版 `ParticleRed/Green/Blue` 只做恒色：这里折成一个 `tint`（缺省白）
	var tint: Color = _definition.get("tint", Color.WHITE)
	var particle_fade_from := clampf(
		float(_definition.get("particle_alpha_fade_from", 1.0)), 0.0, 1.0)
	var particle_fade_in := maxi(int(_definition.get("particle_alpha_fade_in", 0)), 0)
	for particle: Particle in _particles:
		var particle_alpha := 1.0
		if _definition.has("alpha_track"):
			## 原版 `ParticleAlpha` 轨道（`ParticleAlpha .7 .9,50`）
			particle_alpha = _track_eval(_definition["alpha_track"], particle.time_value)
		elif particle_fade_from < 1.0:
			var life := clampf(particle.age / maxf(particle.duration, 0.0001), 0.0, 1.0)
			particle_alpha = 1.0 if life <= particle_fade_from else \
				1.0 - (life - particle_fade_from) / (1.0 - particle_fade_from)
		## 原版 `ParticleAlpha 0 1,20 ...`：开头这段从 0 淡进来
		if particle_fade_in > 0:
			particle_alpha *= clampf(particle.age / (float(particle_fade_in) / TICKS_PER_SECOND),
				0.0, 1.0)
		var color := tint
		color.a = system_alpha * particle_alpha
		draw_set_transform(particle.offset, particle.spin,
			Vector2(particle.scale, particle.scale))
		draw_texture_rect_region(_texture,
			Rect2(-_cel_size * 0.5, _cel_size), particle.region, color)
#endregion
