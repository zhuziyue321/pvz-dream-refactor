extends ReanimAnimator
class_name PlantAnimator
## 播放一株植物由 R2GA 转换出来的动画场景（`PlantDef.scene_path`）。
##
## 场景结构 / 播放器查找 / 镜像都在 `ReanimAnimator` 里；这里补三件事：
## 角色名走 `PlantDef` 的别名表（`shoot` → `shooting` / `shoot` …）、`play_idle()`，
## 以及**豌豆系的分层播放**。
##
## 两种装法：
##   · `setup()`：一个场景装一株（卡面 / 选卡 / 放置预览，播 `full_idle` 的静态姿势）；
##   · `setup_layered()`：照原版 `Plant::PlantInitialize()` 把一株拆成三层叠播，战斗里的
##     `Plant` 用这个。原版豌豆系是「身体 reanim + 头 reanim + 眨眼 reanim」三个实例：
##       - 身体层：`anim_idle` 循环，`mAnimRate = RandRangeFloat(15, 20)`；
##       - 头层：`anim_head_idle` 循环，倍率跟身体一样、相位跟身体对齐，挂在身体的
##         `anim_stem` 轨道上（原版 `aHeadReanim->AttachToAnotherReanimation(aBodyReanim, "anim_stem")`）；
##       - 眨眼层：`anim_blink` 播一次，挂在头层的 `anim_face` 轨道上（原版
##         `Plant::AttachBlinkAnim()`，`mAnimRate = 15`，`400 + Rand(400)` tick 一次）。
##     开火只动头层（原版 `FindTargetAndFire()` 把 `anim_shooting` 设在 head reanim 上，
##     `mAnimRate = 35`），播完回 `anim_head_idle` 并把相位接回身体；身体层全程不打断。
##
## 挂点的算法照原版 `Reanimation::GetAttachmentOverlayMatrix()`：`轨道当前姿势 × 基准帧姿势⁻¹`
## —— 基准帧是该层起始帧（`mFrameBasePose = mFrameStart`），所以头只跟着茎的呼吸晃，
## 不会被整体平移一次。
##
## 用法：
##   var animator := PlantRegistry.create_animator(ModLoader.registries, &"pvz:peashooter")
##   add_child(animator)
##   animator.play_role(PlantDef.ROLE_SHOOT, false)   ## 打一发，播完回待机
##
## 注意：`loop` 写在 `Animation` 资源上（不是播放器），而动画 `.tres` 由
## `AssetRegistry` 缓存共享 —— 同一株植物的所有实例共用同一份动画，最后调用的
## `loop` 值生效。植物的动作在全局是同一套口径（idle 循环、射击一次性），够用。

## 原版 `Plant::PlantInitialize()`：豌豆系的 `aBodyReanim->mAnimRate = RandRangeFloat(15.0, 20.0)`
const IDLE_RATE_MIN := 15.0
const IDLE_RATE_MAX := 20.0
## 原版 `Plant::DoBlink()`：`mBlinkCountdown = 400 + Rand(400)`（单位 tick，1/100 秒）
const BLINK_TICKS_MIN := 400
const BLINK_TICKS_MAX := 800
## 原版 `Plant::AttachBlinkAnim()`：`aBlinkReanim->mAnimRate = 15.0`
const BLINK_FPS := 15.0
## R2GA 转出的 `.tres` 是 reanim 原始的 12 fps
const REANIM_FPS := 12.0
## 原版 `FindTargetAndFire()`：`aHeadReanim->StartBlend(20)` —— 头层起手射击、
## 射击播完回 `anim_head_idle` 都混 20 tick（0.2 秒），否则头会从待机相位「啪」地跳到第 0 帧
const SHOOT_BLEND_SECONDS := 0.2
## 层节点名（挂在播放器下的三个 `ReanimAnimator`，调试时按名字找）
const BODY_LAYER_NAME := "BodyLayer"
const HEAD_LAYER_NAME := "HeadLayer"
const BLINK_LAYER_NAME := "BlinkLayer"
## 身体上的茎轨道 / 头上的脸轨道：原版挂头、挂眨眼的两个挂点
const STEM_TRACK := &"Anim_stem"
const FACE_TRACK := &"Anim_face"

## 本实例对应的植物定义（`setup()` / `setup_layered()` 成功后才有）
var definition: PlantDef = null

## 是否分层播放（`setup_layered()` 成功）
var _layered := false
## 三头叠播（三重射手）：身体 + 三个头 + 三个眨眼，共 7 层
##
## 原版三重射手是「身体 reanim + 三个头 reanim + 任选一个头挂眨眼」：
## 头挂在身体的 `anim_head1..3` 轨道上，头里的 `anim_face1..3` 再挂眨眼。
var _multi := false
## 双向射手：身体 + 前脑 + 后脑 + 眨眼（前后两个头都挂在身体的 `anim_idle` 上）
var _split_pea := false
## 三层（各是一个单场景实例；场景里每条动画都会写全部部件，只能一层一个实例）
var _body_layer: ReanimAnimator = null
var _head_layer: ReanimAnimator = null
var _blink_layer: ReanimAnimator = null
## 双向射手的后脑层（`anim_splitpea_idle` / `anim_splitpea_shooting`）
var _back_layer: ReanimAnimator = null
## 三重射手的三个头 / 三个眨眼层
var _head_layers: Array[ReanimAnimator] = []
var _blink_layers: Array[ReanimAnimator] = []
var _head_anims: Array[StringName] = []
var _shoot_anims: Array[StringName] = []
var _blink_anims: Array[StringName] = []
## 头挂在身体哪条轨道（`Anim_head1..3`）、眨眼挂在头哪条轨道（`Anim_face1..3`）
var _head_tracks: Array[StringName] = [&"Anim_head1", &"Anim_head2", &"Anim_head3"]
var _face_tracks: Array[StringName] = [&"Anim_face1", &"Anim_face2", &"Anim_face3"]
## 身体 / 头在基准帧的挂点姿势（逐个头的）
var _head_bases: Array[Transform2D] = [Transform2D.IDENTITY, Transform2D.IDENTITY, Transform2D.IDENTITY]
var _head_face_bases: Array[Transform2D] = [Transform2D.IDENTITY, Transform2D.IDENTITY, Transform2D.IDENTITY]
var _head_face_base_ready: Array[bool] = [false, false, false]
## 还剩几个头没播完射击 / 正在眨眼的是哪个头
var _shots_left := 0
var _blink_head := -1
## 三层各播哪一段（完整动画名）
var _body_anim: StringName = &""
var _head_anim: StringName = &""
var _shoot_anim: StringName = &""
var _blink_anim: StringName = &""
## 双向射手的后脑待机 / 后脑射击
var _back_anim: StringName = &""
var _back_shoot_anim: StringName = &""
## 头挂在身体哪条轨道上：豌豆系是 `Anim_stem`，双向射手是 `Anim_idle`（原版两处都挂 `anim_idle`）
var _stem_track: StringName = STEM_TRACK
## 待机倍率（`Rand(15,20) / 12`，身体与头共用）
var _idle_speed := 1.0
## 挂点基准帧姿势（身体茎在 `anim_idle` 第 0 秒 / 头脸在 `anim_head_idle` 第 0 秒）
var _stem_base := Transform2D.IDENTITY
var _face_base := Transform2D.IDENTITY
var _face_base_ready := false
## 头层正在播射击（身体层不受影响）
var _shooting := false
## 后脑层正在播射击（与 `_shooting` 各自独立）
var _back_shooting := false
## 眨眼层正在播
var _blinking := false
## 距下一次眨眼还有多少秒
var _blink_countdown := 0.0
var _rng := RandomNumberGenerator.new()


## 实例化并挂上动画场景；失败返回 false（已打日志，调用方不必判空后再打）
func setup(def: PlantDef) -> bool:
	if def == null:
		Log.error("PlantAnimator：植物定义为空，无法建立动画")
		return false
	if def.scene_path == "":
		Log.error("PlantAnimator：植物 %s 没有动画场景路径" % String(def.id))
		return false
	## 手动推进：单场景射击要靠「可见并集」把身体一起画出来（见 `Plant.play_shoot()`）
	if not _setup_scene(def.scene_path, "PlantAnimator", true):
		return false
	definition = def
	_rng.randomize()
	_idle_speed = _resolve_idle_speed(def)
	## 整株绘制倍率（极少数偏大的植物，见 `PlantDef.draw_scale`）
	set_draw_scale(def.draw_scale)
	return true


## 单场景待机倍率：原版非豌豆系是 `RandRangeFloat(10, 15)`，`params.idle_rate` 可定死
##
## `idle_rate` 写数字 = 定死；写 `[min, max]` = 每株随机（模仿者原版 `RandRangeFloat(25, 30)`）。
## 倍率口径按**这条动画自己的 `step`** 反算（`fps × step`），
## 所以 12 fps 转出的 `.tres` 是 `fps / 12`，30 fps 的樱桃炸弹是 `fps / 30`（12 fps → 0.4），
## 不会因为源帧率不同而整体播快。
func _resolve_idle_speed(def: PlantDef) -> float:
	var raw: Variant = def.get_param(&"idle_rate", 0.0)
	var fps := 0.0
	if raw is Array and (raw as Array).size() >= 2:
		fps = _rng.randf_range(float(raw[0]), float(raw[1]))
	elif raw is float or raw is int:
		fps = float(raw)
	if fps <= 0.0:
		fps = _rng.randf_range(10.0, 15.0)
	return fps * _animation_step(def.get_animation_name(PlantDef.ROLE_IDLE))


## 某条动画的源帧长（秒）；取不到按 12 fps 兜底
func _animation_step(anim_name: StringName) -> float:
	if anim_name == &"":
		return 1.0 / REANIM_FPS
	var animation := get_animation(anim_name)
	if animation == null or animation.step <= 0.0:
		return 1.0 / REANIM_FPS
	return animation.step


## 本实例的待机播放倍率（状态机 `ROLE_IDLE` 的倍率就是它）
func get_idle_speed() -> float:
	return _idle_speed


## 是否分层实例（战斗里的豌豆系）；单场景返回 false
func is_layered() -> bool:
	return _layered


## 豌豆口这类挂在茎上的点，按茎轨**当前**姿势换算（原版 `GetPeaHeadOffset()` 取 `mTransX/mTransY`）
##
## [param point] 是茎轨在基准帧下的坐标（`PEA_MUZZLE` 那个常量）；
## 单场景 / 没有茎轨时原样返回。
func map_through_stem(point: Vector2) -> Vector2:
	if not _layered or _body_layer == null:
		return point
	var stem := _body_layer.get_sprite(_stem_track)
	if stem == null:
		return point
	return stem.transform * _stem_base.affine_inverse() * point


## 分层装法：身体 + 头 + 眨眼三层叠播（原版豌豆系的三个 reanim 实例）
##
## 没有 `idle` / `head_idle` / `shooting` / `blink` 四段动画、或场景里没有 `Anim_stem` /
## `Anim_face` 两个挂点的植物，退回 `setup()` 的单场景播放（其它植物本来就不分层）。
func setup_layered(def: PlantDef) -> bool:
	if def == null:
		Log.error("PlantAnimator：植物定义为空，无法建立分层动画")
		return false
	if def.scene_path == "":
		Log.error("PlantAnimator：植物 %s 没有动画场景路径" % String(def.id))
		return false
	if _layered or _body_layer != null:
		Log.warn("PlantAnimator：%s 已经装过动画，本次 setup_layered 被忽略" % String(def.id))
		return true
	if _is_multi_head(def):
		return _setup_multi_head(def)
	if _is_split_pea(def):
		return _setup_split_pea(def)
	if not _can_layer(def):
		return setup(def)
	definition = def
	_body_anim = StringName(def.reanim_name + "_idle")
	_head_anim = StringName(def.reanim_name + "_head_idle")
	_shoot_anim = StringName(def.reanim_name + "_shooting")
	_blink_anim = StringName(def.reanim_name + "_blink")
	_body_layer = _create_layer(BODY_LAYER_NAME)
	_head_layer = _create_layer(HEAD_LAYER_NAME)
	_blink_layer = _create_layer(BLINK_LAYER_NAME)
	if _body_layer == null or _head_layer == null or _blink_layer == null \
			or _body_layer.get_sprite(STEM_TRACK) == null \
			or _head_layer.get_sprite(FACE_TRACK) == null:
		Log.warn("PlantAnimator：%s 的层挂点不全（Body/Head/Blink 或 Anim_stem/Anim_face 缺），退回单场景播放"
			% String(def.id))
		_drop_layers()
		return setup(def)
	_layered = true
	_rng.randomize()
	_idle_speed = _rng.randf_range(IDLE_RATE_MIN, IDLE_RATE_MAX) / REANIM_FPS
	## 整株绘制倍率：分层实例缩的是三层各自的场景根（本节点只管镜像，见 `set_facing_left()`）
	for layer: ReanimAnimator in [_body_layer, _head_layer, _blink_layer]:
		layer.set_draw_scale(def.draw_scale)
	## 子层先推进（priority 0），本节点后贴头 / 眨眼（见 `_process`）
	process_priority = 10
	_blink_countdown = _roll_blink_delay()
	if not _play_idle_layers():
		Log.error("PlantAnimator：%s 的分层待机播不起来" % String(def.id))
		return false
	return true


## 三重射手这种「一个身体 + 三个头」的装法：
## 身体 `idle`（只画茎叶，静态头由这里按帧藏掉）、三个头 `head_idle1..3`、
## 三个眨眼 `blink1..3`；三个头各挂在身体的 `Anim_head1..3`，眨眼挂在该头的 `Anim_face1..3`。
func _is_multi_head(def: PlantDef) -> bool:
	if not def.animations.has(&"idle"):
		return false
	for index in 3:
		var n := index + 1
		if not def.animations.has(StringName("head_idle%d" % n)) \
				or not def.animations.has(StringName("shooting%d" % n)) \
				or not def.animations.has(StringName("blink%d" % n)):
			return false
	return true


## 装三头分层；挂点不全时退回单场景（整株静态，至少不会缺件）
func _setup_multi_head(def: PlantDef) -> bool:
	definition = def
	_multi = true
	_body_anim = StringName(def.reanim_name + "_idle")
	for index in 3:
		var n := index + 1
		_head_anims.append(StringName(def.reanim_name + "_head_idle%d" % n))
		_shoot_anims.append(StringName(def.reanim_name + "_shooting%d" % n))
		_blink_anims.append(StringName(def.reanim_name + "_blink%d" % n))
	_body_layer = _create_layer(BODY_LAYER_NAME)
	if _body_layer == null:
		_drop_layers()
		_multi = false
		return setup(def)
	for index in 3:
		var head := _create_layer("HeadLayer%d" % (index + 1))
		var blink := _create_layer("BlinkLayer%d" % (index + 1))
		if head == null or blink == null:
			Log.warn("PlantAnimator：%s 的头 / 眨眼层建不起来，退回单场景播放" % String(def.id))
			_drop_layers()
			_multi = false
			return setup(def)
		_head_layers.append(head)
		_blink_layers.append(blink)
	for track: StringName in _head_tracks:
		if _body_layer.get_sprite(track) == null:
			Log.warn("PlantAnimator：%s 的身体上没有 %s 挂点，退回单场景播放"
				% [String(def.id), String(track)])
			_drop_layers()
			_multi = false
			return setup(def)
	_layered = true
	_rng.randomize()
	_idle_speed = _rng.randf_range(IDLE_RATE_MIN, IDLE_RATE_MAX) / REANIM_FPS
	for layer: ReanimAnimator in _all_layers():
		layer.set_draw_scale(def.draw_scale)
	process_priority = 10
	_blink_countdown = _roll_blink_delay()
	if not _play_idle_layers():
		Log.error("PlantAnimator：%s 的三头待机播不起来" % String(def.id))
		return false
	return true


## 双向射手这种「身体 + 前后两个头」的装法：
## 原版 `PlantInitialize()` 的 `SEED_SPLITPEA` 分支建两个头 reanim，**都挂在身体的 `anim_idle`**：
## 前脑 `anim_head_idle` / `anim_shooting`，后脑 `anim_splitpea_idle` / `anim_splitpea_shooting`，
## 眨眼只挂在前脑的 `anim_face`（后脑不眨眼）。
func _is_split_pea(def: PlantDef) -> bool:
	return def.animations.has(&"splitpea_idle") and def.animations.has(&"splitpea_shooting") \
			and _can_layer(def)


## 装双向射手分层；挂点不全时退回单场景（至少不会缺件）
func _setup_split_pea(def: PlantDef) -> bool:
	definition = def
	_split_pea = true
	_stem_track = &"Anim_idle"
	_body_anim = StringName(def.reanim_name + "_idle")
	_head_anim = StringName(def.reanim_name + "_head_idle")
	_shoot_anim = StringName(def.reanim_name + "_shooting")
	_blink_anim = StringName(def.reanim_name + "_blink")
	_back_anim = StringName(def.reanim_name + "_splitpea_idle")
	_back_shoot_anim = StringName(def.reanim_name + "_splitpea_shooting")
	_body_layer = _create_layer(BODY_LAYER_NAME)
	_head_layer = _create_layer(HEAD_LAYER_NAME)
	_back_layer = _create_layer("BackHeadLayer")
	_blink_layer = _create_layer(BLINK_LAYER_NAME)
	if _body_layer == null or _head_layer == null or _back_layer == null or _blink_layer == null \
			or _body_layer.get_sprite(_stem_track) == null \
			or _head_layer.get_sprite(FACE_TRACK) == null \
			or _back_layer.get_sprite(&"Anim_splitpea_idle") == null:
		Log.warn("PlantAnimator：%s 的双向射手挂点不全，退回单场景播放" % String(def.id))
		_drop_layers()
		_split_pea = false
		_stem_track = STEM_TRACK
		return setup(def)
	_layered = true
	_rng.randomize()
	_idle_speed = _rng.randf_range(IDLE_RATE_MIN, IDLE_RATE_MAX) / REANIM_FPS
	for layer: ReanimAnimator in _all_layers():
		layer.set_draw_scale(def.draw_scale)
	process_priority = 10
	_blink_countdown = _roll_blink_delay()
	if not _play_idle_layers():
		Log.error("PlantAnimator：%s 的双向射手待机播不起来" % String(def.id))
		return false
	return true


## 全部层（身体 + 头 + 眨眼 [+ 后脑]），遍历口径统一在这里
func _all_layers() -> Array[ReanimAnimator]:
	var layers: Array[ReanimAnimator] = []
	if _body_layer != null:
		layers.append(_body_layer)
	if _multi:
		layers.append_array(_head_layers)
		layers.append_array(_blink_layers)
	else:
		if _head_layer != null:
			layers.append(_head_layer)
		if _back_layer != null:
			layers.append(_back_layer)
		if _blink_layer != null:
			layers.append(_blink_layer)
	return layers


## 身体基准帧下三条头轨道的姿势（之后每帧用「当前 × 基准⁻¹」贴头）
func _read_head_bases() -> void:
	for index in 3:
		_head_bases[index] = _read_transform(_body_layer, _head_tracks[index])


## 回待机（`idle` 循环）；没有 idle 时返回 false
func play_idle() -> bool:
	return play_role(PlantDef.ROLE_IDLE, true)


func _resolve_role(role: StringName) -> StringName:
	if definition == null:
		return &""
	return definition.get_animation_name(role)


#region 分层播放
## 角色播放：分层实例把角色分给对应的层，其余口径与单场景一致
func play_role(role: StringName, loop: bool = true, speed: float = 1.0,
		blend_seconds: float = 0.0) -> bool:
	if not _layered:
		return super(role, loop, speed, blend_seconds)
	match role:
		PlantDef.ROLE_IDLE:
			return _play_idle_layers()
		PlantDef.ROLE_SHOOT:
			return _play_shoot_layers(speed, blend_seconds)
		PlantDef.ROLE_BLINK:
			return _play_blink_layer()
		_:
			## 豌豆系没有睡眠这类动作；真遇到就只播身体层（头留在待机）
			var anim_name := resolve_role_name(role)
			if anim_name == &"":
				Log.warn("PlantAnimator：%s 没有角色 %s 对应的动画"
					% [String(definition.id), String(role)])
				return false
			return _body_layer.play(anim_name, loop, speed, 0.0, blend_seconds)

## 完整动画名直通：分层实例按「射击 / 眨眼 / 其它」分到对应层
func play(anim_name: StringName, loop: bool = true, speed: float = 1.0,
		start_time: float = 0.0, blend_seconds: float = 0.0) -> bool:
	if not _layered:
		return super(anim_name, loop, speed, start_time, blend_seconds)
	if anim_name == _shoot_anim or (_multi and _shoot_anims.has(anim_name)):
		return _play_shoot_layers(speed, blend_seconds)
	if _split_pea and anim_name == _back_shoot_anim:
		return play_back_shoot(speed, blend_seconds)
	if _split_pea and anim_name == _back_anim:
		var body_pos := _body_layer.get_playback_position(_body_anim)
		return _play_back_idle(body_pos if body_pos >= 0.0 else 0.0, blend_seconds)
	if anim_name == _blink_anim or (_multi and _blink_anims.has(anim_name)):
		return _play_blink_layer()
	if anim_name == &"":
		return false
	return _body_layer.play(anim_name, loop, speed, start_time, blend_seconds)


## 卡面这类静态姿势只走单场景（`setup()`）；分层实例不提供
func play_static(anim_name: StringName) -> bool:
	if not _layered:
		return super(anim_name)
	Log.warn("PlantAnimator：分层实例不支持静态卡面，请用 setup() 建预览用播放器")
	return false


func stop() -> void:
	if not _layered:
		super()
		return
	for layer: ReanimAnimator in _all_layers():
		if layer != null:
			layer.stop()
	_current_name = &""
	_shooting = false
	_back_shooting = false
	_blinking = false
	_blink_head = -1


func is_playing() -> bool:
	if not _layered:
		return super()
	if _multi:
		return _body_layer.is_playing() or (_head_layers.size() > 0 and _head_layers[0].is_playing())
	if _split_pea:
		return _body_layer.is_playing() or _head_layer.is_playing() or _back_layer.is_playing()
	return _body_layer.is_playing() or _head_layer.is_playing()


func get_current_animation() -> StringName:
	if not _layered:
		return super()
	return _current_name


func get_animation_names() -> Array[StringName]:
	if not _layered:
		return super()
	return _body_layer.get_animation_names()


## 朝左 / 朝右：分层实例翻整个播放器（三层一起镜像），不翻单层
func set_facing_left(face_left: bool) -> void:
	if not _layered:
		super(face_left)
		return
	scale.x = -1.0 if face_left else 1.0


## 白闪：分层实例要三层一起亮（原版只有身体一份 `mExtraAdditiveColor`，头 / 眨眼是挂在它上面的）
func set_flash(amount: float) -> void:
	super(amount)
	if not _layered:
		return
	for layer: ReanimAnimator in _all_layers():
		if layer != null:
			layer.set_flash(amount)


## 被啃定身：原版只把**身体** reanim 的 `mAnimRate` 归零，头照常（射击不受影响）
func set_frozen(frozen: bool) -> void:
	if not _layered:
		super(frozen)
		return
	if _body_layer != null:
		_body_layer.set_frozen(frozen)
	if _multi:
		for layer: ReanimAnimator in _blink_layers:
			layer.set_frozen(frozen)
	elif _blink_layer != null:
		_blink_layer.set_frozen(frozen)
#endregion


#region 层内部
## 身体待机 + 头待机；身体已经在待机就不重启（开火播完回 idle 不能把身体相位打回 0）
func _play_idle_layers() -> bool:
	if _shooting:
		return true
	var body_pos := _body_layer.get_playback_position(_body_anim)
	if body_pos < 0.0:
		if not _body_layer.play(_body_anim, true, _idle_speed):
			return false
		_body_layer.seek_animation(_body_anim, 0.0)
		if _multi:
			_read_head_bases()
		else:
			_stem_base = _read_transform(_body_layer, _stem_track)
		body_pos = 0.0
	if _split_pea:
		if _head_layer.get_playback_position(_head_anim) < 0.0 \
				and not _play_head_idle(body_pos, SHOOT_BLEND_SECONDS):
			return false
		if not _back_shooting and _back_layer.get_playback_position(_back_anim) < 0.0 \
				and not _play_back_idle(body_pos, SHOOT_BLEND_SECONDS):
			return false
		_current_name = _body_anim
		return true
	if _multi:
		for index in _head_layers.size():
			if _head_layers[index].get_playback_position(_head_anims[index]) < 0.0 \
					and not _play_head_idle_at(index, body_pos, SHOOT_BLEND_SECONDS):
				return false
		_current_name = _body_anim
		return true
	if _head_layer.get_playback_position(_head_anim) < 0.0 \
			and not _play_head_idle(body_pos, SHOOT_BLEND_SECONDS):
		return false
	_current_name = _body_anim
	return true


## 头层回待机：`at_seconds` 接身体层的相位（原版 `aHeadReanim->mAnimTime = aBodyReanim->mAnimTime`）
##
## [param blend_seconds] 射击播完回待机时传 0.2（原版同一处先 `StartBlend(20)`）。
## 定位相位走 `start_time` 而不是播完再 `seek_animation()`：**seek 会重写一遍姿势，
## 把混合首帧（停在上一个动作的姿势上）冲掉**，画面就变成「先跳过去、再弹回来」。
func _play_head_idle(at_seconds: float, blend_seconds: float = 0.0) -> bool:
	if _head_layer == null:
		return false
	if not _face_base_ready:
		## 首次：必须先停在第 0 帧读挂点基准姿势，之后才谈得上切相位（这趟也没有上一段可混）
		if not _head_layer.play(_head_anim, true, _idle_speed):
			return false
		_head_layer.seek_animation(_head_anim, 0.0)
		_face_base = _read_transform(_head_layer, FACE_TRACK)
		_face_base_ready = true
		if at_seconds > 0.0:
			_head_layer.seek_animation(_head_anim, at_seconds)
		return true
	return _head_layer.play(_head_anim, true, _idle_speed, at_seconds, blend_seconds)


## 双向射手后脑回待机：相位同样接身体 `anim_idle`
func _play_back_idle(at_seconds: float, blend_seconds: float = 0.0) -> bool:
	if _back_layer == null:
		return false
	return _back_layer.play(_back_anim, true, _idle_speed, at_seconds, blend_seconds)


## 后脑开火（原版 `mHeadReanimID2` 播 `anim_splitpea_shooting`，45 fps、一次性）
func play_back_shoot(speed: float = 1.0, blend_seconds: float = SHOOT_BLEND_SECONDS) -> bool:
	if not _split_pea or _back_layer == null:
		return false
	if not _back_layer.play(_back_shoot_anim, false, speed, 0.0, blend_seconds):
		Log.warn("PlantAnimator：%s 没有后脑射击动画 %s"
			% [String(definition.id), String(_back_shoot_anim)])
		return false
	_back_shooting = true
	return true


## 三头版本的头待机：每个头各有一层、各接身体相位、各自记 `Anim_faceN` 基准
func _play_head_idle_at(index: int, at_seconds: float, blend_seconds: float = 0.0) -> bool:
	var layer := _head_layers[index]
	if layer == null:
		return false
	var anim_name := _head_anims[index]
	if not _head_face_base_ready[index]:
		if not layer.play(anim_name, true, _idle_speed):
			return false
		layer.seek_animation(anim_name, 0.0)
		_head_face_bases[index] = _read_transform(layer, _face_tracks[index])
		_head_face_base_ready[index] = true
		if at_seconds > 0.0:
			layer.seek_animation(anim_name, at_seconds)
		return true
	return layer.play(anim_name, true, _idle_speed, at_seconds, blend_seconds)


## 头层播射击（原版 `mAnimRate = 35`，一次性）；身体层不动
##
## 原版 `FindTargetAndFire()` 起手先 `EndBlink()`：正在眨眼的闭眼层要当场收掉，
## 否则闭眼会叠在射击动作上（眨眼只 3 帧，但正好卡在开火那一拍很显眼）。
func _play_shoot_layers(speed: float, blend_seconds: float = SHOOT_BLEND_SECONDS) -> bool:
	if _multi:
		return _play_shoot_heads(speed, blend_seconds)
	if _head_layer == null:
		return false
	if _blinking:
		_blinking = false
		_blink_layer.stop()
		_blink_layer.hide_sprites()
	if not _head_layer.play(_shoot_anim, false, speed, 0.0, blend_seconds):
		Log.warn("PlantAnimator：%s 没有射击动画 %s"
			% [String(definition.id), String(_shoot_anim)])
		return false
	_shooting = true
	_current_name = _shoot_anim
	return true


## 三个头一起播射击（原版 `mShootingCounter = 35` 时三颗豌豆同一拍出去）
func _play_shoot_heads(speed: float, blend_seconds: float) -> bool:
	_end_blink_layers()
	_shots_left = 0
	for index in _head_layers.size():
		if _head_layers[index].play(_shoot_anims[index], false, speed, 0.0, blend_seconds):
			_shots_left += 1
	if _shots_left <= 0:
		Log.warn("PlantAnimator：%s 三个头都没有射击动画" % String(definition.id))
		return false
	_shooting = true
	_current_name = _shoot_anims[0]
	return true


## 眨眼层播一次（原版 15 fps，3 帧）
func _play_blink_layer() -> bool:
	if _multi:
		return _play_blink_head()
	if _blink_layer == null:
		return false
	if _blinking:
		return true
	if not _blink_layer.play(_blink_anim, false, BLINK_FPS / REANIM_FPS):
		return false
	_blink_layer.seek_animation(_blink_anim, 0.0)
	_blinking = true
	return true


## 三头版本：原版随机挑一个头眨眼（三个 `anim_blink1..3` 是各挂各的）
func _play_blink_head() -> bool:
	if _blinking:
		return true
	if _blink_layers.is_empty():
		return false
	var index := _rng.randi_range(0, _blink_layers.size() - 1)
	if not _blink_layers[index].play(_blink_anims[index], false, BLINK_FPS / REANIM_FPS):
		return false
	_blink_layers[index].seek_animation(_blink_anims[index], 0.0)
	_blinking = true
	_blink_head = index
	return true


## 收掉正在眨眼的那一层（开火前先睁眼）
func _end_blink_layers() -> void:
	if not _blinking:
		return
	_blinking = false
	if _multi:
		if _blink_head >= 0 and _blink_head < _blink_layers.size():
			_blink_layers[_blink_head].stop()
			_blink_layers[_blink_head].hide_sprites()
		_blink_head = -1
	elif _blink_layer != null:
		_blink_layer.stop()
		_blink_layer.hide_sprites()


## 某层播完一段动画：射击回待机（并把相位接回身体），眨眼收掉这一层
func _on_layer_animation_finished(anim_name: StringName) -> void:
	if _multi:
		_on_multi_layer_finished(anim_name)
		return
	if _split_pea and anim_name == _back_shoot_anim and _back_shooting:
		_back_shooting = false
		var body_pos := _body_layer.get_playback_position(_body_anim)
		if not _play_back_idle(body_pos if body_pos >= 0.0 else 0.0, SHOOT_BLEND_SECONDS):
			Log.warn("PlantAnimator：%s 后脑射击播完回不了待机" % String(definition.id))
		return
	if anim_name == _shoot_anim and _shooting:
		_shooting = false
		var body_pos := _body_layer.get_playback_position(_body_anim)
		if not _play_head_idle(body_pos if body_pos >= 0.0 else 0.0, SHOOT_BLEND_SECONDS):
			Log.warn("PlantAnimator：%s 射击播完回不了头待机" % String(definition.id))
		_current_name = _body_anim
		animation_finished.emit(anim_name)
	elif anim_name == _blink_anim and _blinking:
		_blinking = false
		_blink_layer.stop()
		_blink_layer.hide_sprites()
		animation_finished.emit(anim_name)


## 三头版本：三个射击层都播完才回待机；眨眼只收那一个头
func _on_multi_layer_finished(anim_name: StringName) -> void:
	if _shooting and _shoot_anims.has(anim_name):
		_shots_left -= 1
		if _shots_left > 0:
			return
		_shooting = false
		var body_pos := _body_layer.get_playback_position(_body_anim)
		for index in _head_layers.size():
			if not _play_head_idle_at(index, body_pos if body_pos >= 0.0 else 0.0,
					SHOOT_BLEND_SECONDS):
				Log.warn("PlantAnimator：%s 射击播完回不了头待机" % String(definition.id))
		_current_name = _body_anim
		animation_finished.emit(_shoot_anims[0])
		return
	if _blinking and _blink_head >= 0 and _blink_head < _blink_anims.size() \
			and anim_name == _blink_anims[_blink_head]:
		_blink_layers[_blink_head].stop()
		_blink_layers[_blink_head].hide_sprites()
		_blinking = false
		_blink_head = -1
		animation_finished.emit(anim_name)


## 每帧把头的挂点姿势贴到身体茎上，眨眼再贴到头的脸上（原版 `AttachmentUpdateAndSetMatrix`）
func _update_layer_attachment() -> void:
	if _multi:
		_update_multi_attachment()
		return
	if _split_pea:
		_update_split_pea_attachment()
		return
	var stem := _body_layer.get_sprite(STEM_TRACK)
	if stem == null:
		return
	var head_transform := stem.transform * _stem_base.affine_inverse()
	_head_layer.transform = head_transform
	var face := _head_layer.get_sprite(FACE_TRACK)
	if face == null:
		return
	_blink_layer.transform = head_transform * face.transform * _face_base.affine_inverse()


## 三头版本：三个头各自贴身体轨道，眨眼贴该头；身体 idle 里的静态头要藏掉
## （`head_idle` 自己会画头，静态头不藏就会两个头叠在一起）
func _update_multi_attachment() -> void:
	if _body_layer == null:
		return
	for index in _head_tracks.size():
		var anchor := _body_layer.get_sprite(_head_tracks[index])
		if anchor == null:
			continue
		## 静态头：`Anim_head1..3` 是身体 idle 画的整颗头
		anchor.visible = false
		var head_transform := anchor.transform * _head_bases[index].affine_inverse()
		var head_layer := _head_layers[index]
		head_layer.transform = head_transform
		var face := head_layer.get_sprite(_face_tracks[index])
		if face == null:
			continue
		_blink_layers[index].transform = head_transform * face.transform \
			* _head_face_bases[index].affine_inverse()


## 双向射手：前后两个头都贴身体的 `Anim_idle`，眨眼再贴前脑的脸
func _update_split_pea_attachment() -> void:
	if _body_layer == null or _head_layer == null or _back_layer == null:
		return
	var anchor := _body_layer.get_sprite(_stem_track)
	if anchor == null:
		return
	var head_transform := anchor.transform * _stem_base.affine_inverse()
	_head_layer.transform = head_transform
	_back_layer.transform = head_transform
	var face := _head_layer.get_sprite(FACE_TRACK)
	if face == null or _blink_layer == null:
		return
	_blink_layer.transform = head_transform * face.transform * _face_base.affine_inverse()


## 下一次眨眼的间隔（原版 400~800 tick）
func _roll_blink_delay() -> float:
	return _rng.randi_range(BLINK_TICKS_MIN, BLINK_TICKS_MAX) / 100.0


## 某个层里某条轨道的当前姿势；没有这条轨道返回单位阵
func _read_transform(layer: ReanimAnimator, track_name: StringName) -> Transform2D:
	var sprite := layer.get_sprite(track_name)
	return sprite.transform if sprite != null else Transform2D.IDENTITY


## 这株植物能不能分层：四段动画齐 + 场景里有身体/头（挂点建层后再查）
func _can_layer(def: PlantDef) -> bool:
	for suffix: StringName in [&"idle", &"head_idle", &"shooting", &"blink"]:
		if not def.animations.has(suffix):
			return false
	return true


## 建一层：一个 `ReanimAnimator` 子节点，一个独立场景实例（动画会写全场景，只能一层一份）
func _create_layer(layer_name: String) -> ReanimAnimator:
	var layer := ReanimAnimator.new()
	layer.name = layer_name
	if not layer.setup_scene(definition.scene_path, "PlantAnimator/" + layer_name, true):
		layer.free()
		return null
	layer.animation_finished.connect(_on_layer_animation_finished)
	add_child(layer)
	return layer


func _drop_layers() -> void:
	for layer: ReanimAnimator in _all_layers():
		if layer == null:
			continue
		layer.animation_finished.disconnect(_on_layer_animation_finished)
		remove_child(layer)
		layer.queue_free()
	_body_layer = null
	_head_layer = null
	_blink_layer = null
	_back_layer = null
	_back_shooting = false
	_head_layers.clear()
	_blink_layers.clear()
	_head_anims.clear()
	_shoot_anims.clear()
	_blink_anims.clear()
	_head_bases = [Transform2D.IDENTITY, Transform2D.IDENTITY, Transform2D.IDENTITY]
	_head_face_bases = [Transform2D.IDENTITY, Transform2D.IDENTITY, Transform2D.IDENTITY]
	_head_face_base_ready = [false, false, false]
	_face_base_ready = false


func _process(delta: float) -> void:
	if not _layered:
		super(delta)
		return
	## 子层（priority 0）已经推进完，这里再贴挂点
	_update_layer_attachment()
	if _shooting or _blinking:
		## 原版 `DoBlink()`：开火 / 眨眼期间不叠加新的眨眼
		return
	_blink_countdown -= delta
	if _blink_countdown > 0.0:
		return
	_blink_countdown = _roll_blink_delay()
	_play_blink_layer()
#endregion


