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
## 三层（各是一个单场景实例；场景里每条动画都会写全部部件，只能一层一个实例）
var _body_layer: ReanimAnimator = null
var _head_layer: ReanimAnimator = null
var _blink_layer: ReanimAnimator = null
## 三层各播哪一段（完整动画名）
var _body_anim: StringName = &""
var _head_anim: StringName = &""
var _shoot_anim: StringName = &""
var _blink_anim: StringName = &""
## 待机倍率（`Rand(15,20) / 12`，身体与头共用）
var _idle_speed := 1.0
## 挂点基准帧姿势（身体茎在 `anim_idle` 第 0 秒 / 头脸在 `anim_head_idle` 第 0 秒）
var _stem_base := Transform2D.IDENTITY
var _face_base := Transform2D.IDENTITY
var _face_base_ready := false
## 头层正在播射击（身体层不受影响）
var _shooting := false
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
## 倍率口径按**这条动画自己的 `step`** 反算（`fps × step`），
## 所以 12 fps 转出的 `.tres` 是 `fps / 12`，30 fps 的樱桃炸弹是 `fps / 30`（12 fps → 0.4），
## 不会因为源帧率不同而整体播快。
func _resolve_idle_speed(def: PlantDef) -> float:
	var fps := float(def.get_param(&"idle_rate", 0.0))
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
	var stem := _body_layer.get_sprite(STEM_TRACK)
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
			return _play_shoot_layers(speed)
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
	if anim_name == _shoot_anim:
		return _play_shoot_layers(speed)
	if anim_name == _blink_anim:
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
	for layer in [_body_layer, _head_layer, _blink_layer]:
		if layer != null:
			layer.stop()
	_current_name = &""
	_shooting = false
	_blinking = false


func is_playing() -> bool:
	if not _layered:
		return super()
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
	for layer in [_body_layer, _head_layer, _blink_layer]:
		if layer != null:
			layer.set_flash(amount)


## 被啃定身：原版只把**身体** reanim 的 `mAnimRate` 归零，头照常（射击不受影响）
func set_frozen(frozen: bool) -> void:
	if not _layered:
		super(frozen)
		return
	if _body_layer != null:
		_body_layer.set_frozen(frozen)
	if _blink_layer != null:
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
		_stem_base = _read_transform(_body_layer, STEM_TRACK)
		body_pos = 0.0
	if _head_layer.get_playback_position(_head_anim) < 0.0 and not _play_head_idle(body_pos):
		return false
	_current_name = _body_anim
	return true


## 头层回待机：`at_seconds` 接身体层的相位（原版 `aHeadReanim->mAnimTime = aBodyReanim->mAnimTime`）
func _play_head_idle(at_seconds: float) -> bool:
	if _head_layer == null:
		return false
	if not _head_layer.play(_head_anim, true, _idle_speed):
		return false
	_head_layer.seek_animation(_head_anim, 0.0)
	if not _face_base_ready:
		_face_base = _read_transform(_head_layer, FACE_TRACK)
		_face_base_ready = true
	if at_seconds > 0.0:
		_head_layer.seek_animation(_head_anim, at_seconds)
	return true


## 头层播射击（原版 `mAnimRate = 35`，一次性）；身体层不动
##
## 原版 `FindTargetAndFire()` 起手先 `EndBlink()`：正在眨眼的闭眼层要当场收掉，
## 否则闭眼会叠在射击动作上（眨眼只 3 帧，但正好卡在开火那一拍很显眼）。
func _play_shoot_layers(speed: float) -> bool:
	if _head_layer == null:
		return false
	if _blinking:
		_blinking = false
		_blink_layer.stop()
		_blink_layer.hide_sprites()
	if not _head_layer.play(_shoot_anim, false, speed):
		Log.warn("PlantAnimator：%s 没有射击动画 %s"
			% [String(definition.id), String(_shoot_anim)])
		return false
	_head_layer.seek_animation(_shoot_anim, 0.0)
	_shooting = true
	_current_name = _shoot_anim
	return true


## 眨眼层播一次（原版 15 fps，3 帧）
func _play_blink_layer() -> bool:
	if _blink_layer == null:
		return false
	if _blinking:
		return true
	if not _blink_layer.play(_blink_anim, false, BLINK_FPS / REANIM_FPS):
		return false
	_blink_layer.seek_animation(_blink_anim, 0.0)
	_blinking = true
	return true


## 某层播完一段动画：射击回待机（并把相位接回身体），眨眼收掉这一层
func _on_layer_animation_finished(anim_name: StringName) -> void:
	if anim_name == _shoot_anim and _shooting:
		_shooting = false
		var body_pos := _body_layer.get_playback_position(_body_anim)
		if not _play_head_idle(body_pos if body_pos >= 0.0 else 0.0):
			Log.warn("PlantAnimator：%s 射击播完回不了头待机" % String(definition.id))
		_current_name = _body_anim
		animation_finished.emit(anim_name)
	elif anim_name == _blink_anim and _blinking:
		_blinking = false
		_blink_layer.stop()
		_blink_layer.hide_sprites()
		animation_finished.emit(anim_name)


## 每帧把头的挂点姿势贴到身体茎上，眨眼再贴到头的脸上（原版 `AttachmentUpdateAndSetMatrix`）
func _update_layer_attachment() -> void:
	var stem := _body_layer.get_sprite(STEM_TRACK)
	if stem == null:
		return
	var head_transform := stem.transform * _stem_base.affine_inverse()
	_head_layer.transform = head_transform
	var face := _head_layer.get_sprite(FACE_TRACK)
	if face == null:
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
	for layer in [_body_layer, _head_layer, _blink_layer]:
		if layer == null:
			continue
		layer.animation_finished.disconnect(_on_layer_animation_finished)
		remove_child(layer)
		layer.queue_free()
	_body_layer = null
	_head_layer = null
	_blink_layer = null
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
