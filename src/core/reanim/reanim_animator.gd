extends Node2D
class_name ReanimAnimator
## 通用 reanim 动画场景播放器：R2GA 把 `.reanim` 转成「场景 + 每个动作一份 `.tres`」后，
## 这里负责实例化、按动画名播放、镜像、以及可选的部件可见性遮罩。
##
## 生成物结构（R2GA `-om auto`）：根 `Node2D` 下每个 reanim track 一个 `Sprite2D`
## （节点名 = track 名，如 `Zombie_body` / `Anim_cone`），每个动作一个 `AnimationPlayer`
## （节点 `Anim_<Reanim>_<动作>`，默认库里一条同名动画），另有 `AnimLib` 装 `ALL_ANIMS`。
## 所以播放**不关心是哪个播放器**：按动画名在所有 `AnimationPlayer` 里找，找到就播、其余停掉。
##
## 两个子类：
##   · `PlantAnimator`：角色名走 `PlantDef` 的别名表；
##   · `ZombieAnimator`：角色名走 `ZombieDef` 的别名表，并开「手动推进 + 部件遮罩」——
##     僵尸 reanim 里路障 / 铁桶 / 铁网门 / 鸭圈等部件是**同一条时间轴上的不同 track**，
##     原版靠 `AssignRenderGroupToPrefix` 按僵尸类型显隐；转成场景后没有 render group，
##     只能每帧把不该显示的 `Sprite2D` 再按回 `visible = false`。为了压得住
##     `AnimationPlayer` 写的 `visible` 轨道，这类实例用**手动推进**（`advance()`）：
##     先让播放器写完，再覆盖遮罩。

## 一次性动画播完（`loop = false` 时才有）；参数是完整动画名
signal animation_finished(anim_name: StringName)

## 原版 reanim 的「地面轨迹」轨道：`GetTrackVelocity("_ground")` 读它，
## 场景里对应一个同名的空 `Sprite2D`（R2GA 按 track 名建节点）
const GROUND_TRACK_PATH := NodePath("_ground:position")
## 上面那条轨道在场景里的节点名
const GROUND_NODE_NAME := "_ground"

## 闪白 shader：单遍里做原版「正常画一遍 + additive 再画一遍」的合成
##
## 原版把 additive 那一遍的顶点色写成 `Color(grayness, grayness, grayness, 255)`，
## 混合口径 `SRCALPHA/ONE`（`D3DInterface::SetupDrawMode()`），最终像素是
## `c + tex.rgb * (grayness / 255) * alpha` —— 加的是**被原图调制的白**，暗部加得少，
## 于是整体提亮泛白但保留明暗层次。这里在单遍里直接做同样的加法，
## 不要退化成「加一个常数白」（那会把暗部也顶到纯白，变成白色剪影）。
const HIT_FLASH_SHADER := """
shader_type canvas_item;
uniform float hit_flash : hint_range(0.0, 1.0) = 0.0;
// 世界 y 裁剪线：像素世界 y 超过它就丢弃。默认 1e9 = 不裁。
// 原版僵尸出土时靠 `Zombie::DrawReanim()` 的 `g->SetClipRect()` 把地面以下那半截藏掉，
// canvas_item 没有节点级裁剪矩形，折成 vertex 里算一次世界坐标、fragment 里 discard。
// 只有出土的僵尸会把它压到脚底那条线（`ZombieAnimator.set_rise_clip()`），其余实例不碰。
uniform float clip_bottom = 1e9;
varying vec2 world_pos;
void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}
void fragment() {
	if (world_pos.y > clip_bottom) {
		discard;
	}
	vec4 tex = texture(TEXTURE, UV);
	COLOR.rgb = min(COLOR.rgb + tex.rgb * hit_flash * COLOR.a, vec3(1.0));
}
"""
## 上面 shader 的 uniform 名
const FLASH_PARAM := &"hit_flash"
## 整株绘制倍率的缩放锚点（reanim 坐标 = 格子左上起算；取格子底边中点）
##
## 原版没有绘制倍率这一档（`Plant::Draw()` 1:1 画 reanim），倍率只给「原版贴图搬过来
## 明显偏大」的个别植物用（`PlantDef.draw_scale`，参照 `../Dream` 的 `BodyCorrect` 手工缩放）。
## 锚点定在底边中点是为了**底边不动、只往里收**：缩放后落位 / 影子 / 碰撞框都不用重调。
const DRAW_SCALE_PIVOT := Vector2(40.0, 80.0)

## 生成场景的根（挂在本节点下，名字统一叫 `Body`）
var _body: Node2D = null
## 本实例的缩放锚点（默认格子底边中点；僵尸动画器改成 reanim 的 `(30,120)`，见 `set_draw_pivot()`）
var _draw_pivot := DRAW_SCALE_PIVOT
## 场景里全部 `AnimationPlayer`（含 `AnimLib`）
var _players: Array[AnimationPlayer] = []
## 场景里全部 `Sprite2D`（遮罩用；名字 = reanim track 名）
var _sprites: Array[Sprite2D] = []
## `_ground` 轨道那个节点（有就走路时读它，见 `get_ground_offset_x()`）
var _ground_sprite: Sprite2D = null
## 当前正在播的完整动画名；没在播是空
var _current_name: StringName = &""
## 是否手动推进（遮罩用）
var _manual_advance := false
## 是否被定格（`set_frozen()`；被啃的植物停摆用）
var _frozen := false
## 最近一次设定的播放倍率：解冻时按它恢复（原版改的是 `mAnimRate`，不是「回到 1.0」）
var _speed := 1.0
## 换动作时的姿势混合：总时长 / 剩余（秒），对应原版 `Reanimator::PlayReanim` 的 `theBlendTime`
var _blend_total := 0.0
var _blend_left := 0.0
## 混合起点：`Sprite2D` → `{position, rotation, scale, skew, self_modulate}`
var _blend_pose: Dictionary = {}
## 默认隐藏 / 强制显示的节点名前缀
var _hidden_prefixes: PackedStringArray = PackedStringArray()
var _shown_prefixes: PackedStringArray = PackedStringArray()
## 「这几条动画里亮过的部件都要亮」的并集（节点名 → true）
##
## 用途：植物是身体 + 头两个 reanim 叠着播的，R2GA 把 `shooting` 单独导成了一条只亮头的动画，
## 只播它就会把身体藏掉。战斗动作（射击 / 咬 / 吞）用「动作 + 待机」的可见并集来兜住身体，
## 见 `Plant.play_shoot()`。
var _force_visible: Dictionary = {}
## 日志前缀（"PlantAnimator" / "ZombieAnimator"）
var _log_name := "ReanimAnimator"
## 白闪强度（0~1，原版 additive 那一遍的亮度）；材质第一次要用时才建
var _flash := 0.0
## 整层共用的闪白材质（植物 / 子弹一路够用；僵尸按身体 / 头盔 / 盾分三路，见子类）
var _flash_layer_material: ShaderMaterial = null
## 整株绘制倍率（1.0 = 按 reanim 原尺寸，见 `DRAW_SCALE_PIVOT`）
var _draw_scale := 1.0
## 场景根自己的位置（R2GA 场景一般是 0；缩放的位移补偿要叠在它上面，不能覆盖）
var _body_base_position := Vector2.ZERO
## 当前是否镜像（`set_facing_left()`；缩放与镜像都写在场景根 `scale.x` 上，必须一起算）
var _face_left := false
## 镜像时整体要不要额外平移（像素）：0 = 就地镜像
##
## 原版僵尸镜像走 `Zombie::AnimateZombie()` 的 `anOffsetX += 90 * mScaleZombie`，因为
## `Zombie::GetZombieRect()` 的镜像公式 `mWidth - x - w`（`mWidth = 120`）把镜像轴当作
## 身体中点 x = 60，而 reanim 原点在身体左沿 —— 只就地翻 `scale.x` 会把画面挪到
## `[-120, 0]`，和碰撞框错开 90。僵尸动画器设成 90 复刻原版；植物没有这套口径，保持 0。
var mirror_shift_x := 0.0

## 循环口径的本地副本缓存：`{源 Animation: {LOOP_LINEAR / LOOP_NONE: Animation}}`
##
## 为什么不能直接写 `Animation.loop_mode`：R2GA 生成的动画被**同一场景的所有实例共享**
## （`AssetRegistry` 缓存 `PackedScene`，`.tres` 也是缓存加载）。卡面 / 落点幽灵走
## `play_static()`（`loop = false`）时会把共享资源改成不循环 —— 场上正在循环的向日葵
## 转到末尾就停住（`AnimationPlayer` 到段尾才读这个值）。
##
## 这里按「源资源 + 想要的口径」留一份副本：同一口径全场共用一份（每个动作最多两份），
## 播放前把它换进**本实例独占的库**，共享资源一个字节都不写。进程级缓存，不随场景切换清空。
static var _loop_variants: Dictionary = {}
## 副本 → 原始资源：`_loop_variant()` 先把传进来的副本归一回源，避免来回切换时反复复制
static var _loop_origins: Dictionary = {}
## 闪白用的 shader：全场编一份就够（同一份源码建多个 `Shader` 会各编一遍）
static var _flash_shader: Shader = null


## 实例化并挂上动画场景；失败返回 false（已打日志，调用方不必判空后再打）
func _setup_scene(scene_path: String, label: String, manual_advance: bool = false) -> bool:
	_log_name = label
	if _body != null:
		Log.warn("%s：已经绑定过场景（%s），本次 setup 被忽略" % [_log_name, scene_path])
		return true
	if scene_path == "":
		Log.error("%s：动画场景路径为空" % _log_name)
		return false
	var instance := AssetRegistry.instantiate(scene_path)
	if instance == null:
		Log.error("%s：动画场景实例化失败（%s）" % [_log_name, scene_path])
		return false
	if not (instance is Node2D):
		Log.error("%s：动画场景根不是 Node2D（%s）" % [_log_name, scene_path])
		instance.free()
		return false
	_body = instance as Node2D
	_body.name = "Body"
	add_child(_body)
	_body_base_position = _body.position
	_apply_body_transform()
	_manual_advance = manual_advance
	_collect_nodes(_body)
	if _players.is_empty():
		Log.error("%s：动画场景里没有 AnimationPlayer（%s）" % [_log_name, scene_path])
		return false
	for player: AnimationPlayer in _players:
		## 换成实例独占的库：条目仍指向共享的 `Animation`（不复制数据），
		## 只为「改某一条的循环口径」时能只动自己这一份，见 `_apply_loop_variant()`
		player.libraries = {&"": _make_instance_library(player)}
		player.animation_finished.connect(_on_player_animation_finished)
		if _manual_advance:
			player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	return true


## `_setup_scene()` 的公开入口：给不 subclass 本类的调用方（如 `Bullet`）用
func setup_scene(scene_path: String, label: String, manual_advance: bool = false) -> bool:
	return _setup_scene(scene_path, label, manual_advance)


## 按前缀设置部件可见性：先看 `shown`（强制显示），再看 `hidden`（隐藏），都不命中则显示。
##
## 对应原版 `Zombie::SetupReanimLayers()` 的 `AssignRenderGroupToPrefix`。
##
## **必须 `duplicate()`**：`PackedStringArray` 是**按引用传递**的值类型容器，
## 传入的往往是注册表里 `ZombieDef.hidden_prefixes` 那一份（全类型共享）。
## 直接赋值会让 `add_hidden_prefixes()`（掉头 / 掉胳膊）的 `append` 写回
## 共享数组 —— 结果是「一只僵尸掉头，全场同类僵尸的头一起消失」，
## 而且污染会一直留在 `ZombieDef` 上，之后新出场的同类僵尸出生就没头。
func set_visibility_mask(hidden: PackedStringArray, shown: PackedStringArray) -> void:
	_hidden_prefixes = hidden.duplicate()
	_shown_prefixes = shown.duplicate()
	_apply_mask()


## 设置「可见并集」：这些动画里任意一条亮过的部件都强制显示，其余一律隐藏（传空 = 取消）
##
## 必须在手动推进模式（`_setup_scene(..., manual_advance = true)`）下用：`AnimationPlayer` 每帧
## 都会把 `visible` 轨道写回来，只有推进之后再覆盖才压得住（与僵尸部件遮罩同一套机制）。
##
## [param all_keys] 见 `_collect_visible()`：默认只认第 0 帧（战斗动作），眨眼这类叠层要传 true。
func set_visible_union(anim_names: Array[StringName], all_keys: bool = false) -> void:
	_force_visible.clear()
	for anim_name: StringName in anim_names:
		_collect_visible(anim_name, all_keys)
	_apply_mask()


## 取消可见并集（回普通「谁在播谁说了算」）
func clear_visible_union() -> void:
	if _force_visible.is_empty():
		return
	_force_visible.clear()
	_apply_mask()


## 按完整动画名播放（`loop = false` 时播完停在末帧）
##
## `speed` 是原版 `mAnimRate / FPS` 的比例：1.0 = reanim 原始帧率。
## `start_time` 是起始相位（秒，超出长度时按循环取余）：原版预览僵尸
## 会把 `mAnimTime` 随机丢到 0~0.99 秒，见 `ZombiePreview`。
## `blend_seconds` > 0 时把**切换前那一帧的姿势**混到新动画上（原版 `theBlendTime`）：
## 原版僵尸倒地要混 20 帧，硬切会让手 / 脚 / 头一帧内平移十几像素。
func play(anim_name: StringName, loop: bool = true, speed: float = 1.0,
		start_time: float = 0.0, blend_seconds: float = 0.0) -> bool:
	if anim_name == &"":
		return false
	if _players.is_empty():
		Log.warn("%s：还没 setup，播放 %s 被忽略" % [_log_name, String(anim_name)])
		return false
	for player: AnimationPlayer in _players:
		if not player.has_animation(anim_name):
			continue
		## 混合起点只能取「切换前的画面」，必须在停掉旧动画之前抓
		_begin_blend(blend_seconds)
		_stop_all()
		var animation := player.get_animation(anim_name)
		if animation != null:
			## 循环口径按实例换副本，不写共享资源（否则卡面一播静态就把全场待机停住）
			_apply_loop_variant(player, anim_name, animation, loop)
		## 定格期间换动作也保持静止（原版 `mAnimRate = 0` 是挂在 reanim 上的，换层也不解除）
		player.play(anim_name, -1.0, 0.0 if _frozen else speed)
		_current_name = anim_name
		_speed = speed
		if start_time > 0.0 and animation != null and animation.length > 0.0:
			player.seek(fmod(start_time, animation.length), true)
		if _manual_advance:
			player.advance(0.0)
			_apply_mask()
			## 混合第一帧停在起点的姿势上，别让首帧先闪一下新动画的第 0 帧
			_apply_blend(0.0)
		return true
	Log.warn("%s：场景里没有动画 %s" % [_log_name, String(anim_name)])
	return false


## 定格（原版被啃时 `mAnimRate = 0`）：只压播放器倍率，动画进度与数据都不动，
## 恢复后从原处接着播。分层实例的每个 `AnimationPlayer` 一起停。
func set_frozen(frozen: bool) -> void:
	if _frozen == frozen:
		return
	_frozen = frozen
	for player: AnimationPlayer in _players:
		player.speed_scale = 0.0 if frozen else _speed


## 只改播放倍率、**不动播放进度**（原版 `Zombie::ApplyAnimRate()`）
##
## 原版换的是 `mAnimRate`，`mAnimTime` 原地继续 —— 走路循环走到一半被冰冻，帧率当场砍半、
## 姿势不跳。所以「倍率变了」不许走 `play()`：`play()` 会把动画拉回第 0 帧，
## 表现就是「减速那一下动画重新起步」。
func set_play_rate(rate: float) -> void:
	_speed = maxf(rate, 0.0)
	for player: AnimationPlayer in _players:
		player.speed_scale = _speed


## 现在是不是被定格的（`Plant.keep_eaten_freeze()` 每口续期前判一次，避免重复写）
func is_frozen() -> bool:
	return _frozen


## 播到第 0 帧后定格：卡面这类只要**静态姿势**的地方用
##
## 原版种子包卡面不是「播动画」，而是 `ReanimatorCache` 预先离屏画好的静态缓存图
## （`anim_idle` 首帧，豌豆系再叠 `anim_head_idle`）。这里让播放器停在首帧，
## 效果与那张缓存图一致，同时保留 R2GA 场景的全部姿势数据（不用另存一套图）。
func play_static(anim_name: StringName) -> bool:
	if not play(anim_name, false):
		return false
	for player: AnimationPlayer in _players:
		if player.current_animation != anim_name:
			continue
		player.seek(0.0, true)
		player.pause()
	return true


## 按角色播放；角色 → 动画名由子类的 `_resolve_role()` 决定
func play_role(role: StringName, loop: bool = true, speed: float = 1.0,
		blend_seconds: float = 0.0) -> bool:
	var anim_name := resolve_role_name(role)
	if anim_name == &"":
		Log.warn("%s：没有角色 %s 对应的动画" % [_log_name, String(role)])
		return false
	return play(anim_name, loop, speed, 0.0, blend_seconds)


## 角色 → 完整动画名（只查不播）：状态机要拿完整名凑可见并集 / 判「有没有这段」
func resolve_role_name(role: StringName) -> StringName:
	return _resolve_role(role)


func stop() -> void:
	_stop_all()
	_current_name = &""


func is_playing() -> bool:
	for player: AnimationPlayer in _players:
		if player.is_playing():
			return true
	return false


## 当前播放的完整动画名；没在播是空
func get_current_animation() -> StringName:
	return _current_name


## 全部可用动画（完整名，含 `ALL_ANIMS`）
func get_animation_names() -> Array[StringName]:
	var names: Array[StringName] = []
	for player: AnimationPlayer in _players:
		for anim_name: String in player.get_animation_list():
			names.append(StringName(anim_name))
	return names


## 场景里按节点名取部件（节点名 = reanim track 名，如 `Anim_stem` / `Anim_face`）；没有时 null
##
## 分层播放要用身体层的 `anim_stem` / 头层的 `anim_face` 当挂点（原版
## `AttachToAnotherReanimation` 挂的就是这两条轨道）。
func get_sprite(node_name: StringName) -> Sprite2D:
	for sprite: Sprite2D in _sprites:
		if String(sprite.name) == String(node_name):
			return sprite
	return null


## 把场景里的部件全部藏掉
##
## `AnimationPlayer.stop()` 只停推进、不回滚属性（Godot 4 没有自动 RESET），一次性叠层
## （眨眼）播完必须自己收，否则最后一帧的贴图会留在画面上。
func hide_sprites() -> void:
	for sprite: Sprite2D in _sprites:
		sprite.visible = false


## 某段动画现在的播放位置（秒）；没在播返回 -1
func get_playback_position(anim_name: StringName) -> float:
	for player: AnimationPlayer in _players:
		if player.current_animation == anim_name:
			return player.current_animation_position
	return -1.0


## 取某段动画资源本身（读关键帧 / 轨道用，例如戴夫眨眼要取贴图帧）；没有时 null
func get_animation(anim_name: StringName) -> Animation:
	if anim_name == &"":
		return null
	for player: AnimationPlayer in _players:
		if player.has_animation(anim_name):
			return player.get_animation(anim_name)
	return null


## 某段动画按 1.0 倍速播完要多久（秒）；没这段动画返回 -1
##
## 倍速是「原版 `mAnimRate / FPS`」的比例，所以反算倍率（`length / 目标时长`）时要用它。
func get_animation_length(anim_name: StringName) -> float:
	if anim_name == &"":
		return -1.0
	for player: AnimationPlayer in _players:
		if not player.has_animation(anim_name):
			continue
		var animation := player.get_animation(anim_name)
		if animation != null:
			return animation.length
	return -1.0


## 把正在播的某段动画定位到指定秒（`update = true` 时立刻写属性）
##
## 手动推进的实例在 `play()` 之后不会马上写第一帧，分层播放靠它采样起始姿势
## （原版 `mFrameBasePose = mFrameStart` 那条基准帧）。
func seek_animation(anim_name: StringName, seconds: float, update: bool = true) -> void:
	for player: AnimationPlayer in _players:
		if player.current_animation != anim_name:
			continue
		player.seek(seconds, update)


## 某段动画里 `_ground` 轨道的「整段位移 / 关键帧数」：`{distance, frames}`；没有时返回 `{}`
##
## 原版 `Reanimation::GetTrackVelocity("_ground")` 按相邻帧的横坐标差算瞬时速度，
## `Zombie::UpdateAnimSpeed()` 又用整段位移反推动画帧率 —— 走路速度与脚步节奏都要这两个数，
## 两处必须读同一份（见 `ZombieWalkComponent`）。没有这条轨道（冰车 `drive` 这类不是靠
## 地面轨迹推进的动作）就当「没有」，调用方退回各自的老口径。
func get_ground_metrics(anim_name: StringName) -> Dictionary:
	if anim_name == &"":
		return {}
	for player: AnimationPlayer in _players:
		if not player.has_animation(anim_name):
			continue
		var animation := player.get_animation(anim_name)
		if animation == null:
			continue
		var index := animation.find_track(GROUND_TRACK_PATH, Animation.TYPE_VALUE)
		if index < 0:
			return {}
		var keys := animation.track_get_key_count(index)
		if keys < 2:
			return {}
		var first := animation.track_get_key_value(index, 0) as Vector2
		var last := animation.track_get_key_value(index, keys - 1) as Vector2
		var distance := last.x - first.x
		if absf(distance) < 0.001:
			return {}
		return {"distance": distance, "frames": keys}
	return {}


## `_ground` 节点现在的 x（原版 `GetTrackVelocity("_ground")` 读的就是它的逐帧位移）
##
## 走路时前后两帧的差值 = 这一帧僵尸该在世界里走的距离，所以行走组件直接吃它
## （见 `ZombieWalkComponent._take_step()`）；场景里没有这个节点时返回 `NAN`，调用方自走兜底。
func get_ground_offset_x() -> float:
	if _ground_sprite == null:
		return NAN
	return _ground_sprite.position.x


## 朝左/朝右：整株 / 整只镜像（reanim 只画朝右一套）
func set_facing_left(face_left: bool) -> void:
	_face_left = face_left
	_apply_body_transform()


## 整株绘制倍率（`PlantDef.draw_scale`；1.0 = 原样）
##
## 缩的是场景根 `Body`（＝整棵 reanim），不碰任何动画轨道 —— 动画每帧写的都是子节点。
## 位移补偿按 `_draw_pivot`（默认 `DRAW_SCALE_PIVOT`，僵尸另设 `(30,120)`）折算，
## 所以缩完**底边位置不变**，落位不用跟着改。
func set_draw_scale(value: float) -> void:
	_draw_scale = maxf(value, 0.01)
	_apply_body_transform()


## 当前整株绘制倍率
func get_draw_scale() -> float:
	return _draw_scale


## 改缩放锚点（reanim 本地坐标）：在 `set_draw_scale()` 之前定一次就够
##
## 僵尸要的是 reanim 的脚底 `(30,120)` —— 原版 `Zombie::GetDrawPos()` 把 reanim 放在
## `(anOffsetX + 30 - 30s, anOffsetY + 120 - 120s)`，等价于绕 `(30,120)` 缩放。
func set_draw_pivot(value: Vector2) -> void:
	_draw_pivot = value
	_apply_body_transform()


## 场景根的镜像 + 整株倍率：两者共用 `scale.x`，必须一处写，否则互相覆盖
func _apply_body_transform() -> void:
	if _body == null:
		return
	var direction := -1.0 if _face_left else 1.0
	_body.scale = Vector2(_draw_scale * direction, _draw_scale)
	var shift := mirror_shift_x * _draw_scale if _face_left else 0.0
	_body.position = _body_base_position + Vector2(
			(1.0 - _draw_scale) * _draw_pivot.x * direction + shift,
			(1.0 - _draw_scale) * _draw_pivot.y)


## 整只淡出（原版 `Zombie::DrawReanim()` 把 `mZombieFade` 折算成整层 alpha）：
## 乘在场景根上，压不到动画每帧写的 `self_modulate` 轨道，两者相乘正好
func set_body_alpha(alpha: float) -> void:
	if _body != null:
		_body.modulate.a = clampf(alpha, 0.0, 1.0)


## 整只染色（原版 `mBodyReanim->mColorOverride`）：同样乘在场景根上，压不到动画每帧写的
## `self_modulate`。只改 RGB，alpha 仍归 `set_body_alpha()` 管 —— 倒地淡出时染色不能被重置
func set_body_tint(color: Color) -> void:
	if _body != null:
		_body.modulate = Color(color.r, color.g, color.b, _body.modulate.a)


## 白闪强度（0 = 原样，1 = 最亮）：原版 `mExtraAdditiveColor` 的 additive 提亮
##
## 材质第一次要闪的时候才建（不闪的实例一个 shader 都不占），建好后整层共用一份。
## 强度是乘在**原图颜色**上的加法，不是加常数白 —— 口径见 `HIT_FLASH_SHADER`。
func set_flash(amount: float) -> void:
	_flash = clampf(amount, 0.0, 1.0)
	if _flash_layer_material == null:
		if _sprites.is_empty():
			return
		_flash_layer_material = ShaderMaterial.new()
		_flash_layer_material.shader = _make_flash_shader()
		for sprite: Sprite2D in _sprites:
			sprite.material = _flash_layer_material
	_flash_layer_material.set_shader_parameter(FLASH_PARAM, _flash)


#region 子类扩展
## 角色 → 完整动画名；子类覆盖
func _resolve_role(_role: StringName) -> StringName:
	return &""


## 手动推进模式下每帧的后处理（默认什么都不做）
func _after_advance() -> void:
	pass
#endregion


#region 内部
func _process(delta: float) -> void:
	if not _manual_advance:
		return
	for player: AnimationPlayer in _players:
		if player.is_playing():
			player.advance(delta)
	_apply_mask()
	_after_advance()
	## 混合放在最后：先让动画 / 遮罩 / 覆盖都写完，再把姿势往起点拉回去
	_apply_blend(delta)


## 把某条动画换成「想要循环口径」的那一份（只动本实例的库）
##
## 源本来就是这口径（且全场没人写过它）时直接共用源，不再复制：
## 常见情形是「战斗里循环 + 卡面定格」两派，每个动作最多留两份。
func _apply_loop_variant(player: AnimationPlayer, anim_name: StringName,
		source: Animation, loop: bool) -> void:
	var library := player.get_animation_library(&"")
	if library == null:
		return
	var wanted := _loop_variant(source, loop)
	if library.get_animation(anim_name) != wanted:
		library.add_animation(anim_name, wanted)


## 取某个循环口径的动画（见 `_loop_variants` 的说明）
##
## 传进来的可能是上一次换进去的副本，先归一回**场景里那份原始资源**再查缓存 ——
## 否则「循环 → 不循环 → 循环」来回切会一次复制一份，越攒越多。
func _loop_variant(source: Animation, loop: bool) -> Animation:
	if _loop_origins.has(source):
		source = _loop_origins[source] as Animation
	var mode := Animation.LOOP_LINEAR if loop else Animation.LOOP_NONE
	var by_mode: Dictionary = _loop_variants.get(source, {})
	if by_mode.has(mode):
		return by_mode[mode] as Animation
	if source.loop_mode == mode:
		by_mode[mode] = source
		_loop_variants[source] = by_mode
		return source
	var variant := _copy_animation(source)
	if variant == null:
		Log.warn("%s：动画 %s 复制不出副本，循环口径按原始资源走" % [_log_name, source.resource_name])
		return source
	variant.loop_mode = mode
	_loop_origins[variant] = source
	by_mode[mode] = variant
	_loop_variants[source] = by_mode
	return variant


## 复制一份「只用来改循环口径」的动画
##
## 优先按 `.tres` 路径重新加载一份不进缓存的实例：R2GA 把每个动作都导成了单独的
## `.tres`，轨道数据由加载器原样读回，不复制轨道本身（内存成本只是一份壳）。
## 没有路径的动画（R2GA 的 `ALL_ANIMS` 这类内嵌子资源）才退回 `duplicate()`，
## 拿回来的轨道数对不上就放弃 —— 宁可维持原口径，也不要拿一条空动画把画面播没。
func _copy_animation(source: Animation) -> Animation:
	## 内嵌子资源的 `resource_path` 是 `<场景路径>::<子资源 id>` 这种伪路径，
	## `ResourceLoader.load()` 取不回来（报 Resource file not found），只能走 `duplicate()`。
	if source.resource_path != "" and not source.resource_path.contains("::"):
		var loaded := ResourceLoader.load(source.resource_path, "Animation",
				ResourceLoader.CACHE_MODE_IGNORE)
		if loaded is Animation:
			return loaded as Animation
	var copy := source.duplicate() as Animation
	if copy == null or copy.get_track_count() != source.get_track_count():
		return null
	return copy


## 本实例独占的动画库：条目仍指向场景里那份共享 `Animation`，只是库本身归自己
func _make_instance_library(player: AnimationPlayer) -> AnimationLibrary:
	var library := AnimationLibrary.new()
	for anim_name: String in player.get_animation_list():
		var animation := player.get_animation(anim_name)
		if animation != null:
			library.add_animation(StringName(anim_name), animation)
	return library


## 闪白用的 shader：整层共用一份
func _make_flash_shader() -> Shader:
	if _flash_shader == null:
		_flash_shader = Shader.new()
		_flash_shader.code = HIT_FLASH_SHADER
	return _flash_shader


## 记下混合起点（切动作前调）；`seconds <= 0` / 没有上一段画面时清空
func _begin_blend(seconds: float) -> void:
	_blend_pose.clear()
	_blend_total = 0.0
	_blend_left = 0.0
	if seconds <= 0.0 or not _manual_advance or _current_name == &"":
		return
	for sprite: Sprite2D in _sprites:
		## `_ground` 不参与混合：它是行走用的空轨道，位移由行走组件读它的逐帧位置算出来。
		## 原版 `GetTrackVelocity("_ground")` 读的是**原始轨道**（不经 `BlendTransform`），
		## 混进来会让起步 / 换动作的那几帧多滑一段（吃 → 走的第一帧尤其明显）。
		if sprite == _ground_sprite:
			continue
		## 原版 `Reanimation::StartBlend()` 只给「当前不是空白帧」的轨道记混合起点：
		## 这一帧不显示的部件坐标是没有意义的（例如戴夫 `talk_handing` 里藏起来的外手
		## 烘在屏幕外 -575），拿它去插值会让手从屏幕外滑进来。只在两边都亮着时混合。
		if not sprite.visible:
			continue
		_blend_pose[sprite] = {
			"position": sprite.position,
			"rotation": sprite.rotation,
			"scale": sprite.scale,
			"skew": sprite.skew,
			"self_modulate": sprite.self_modulate,
		}
	_blend_total = seconds
	_blend_left = seconds


## 把当前（新动画写完的）姿势往混合起点插值：权重 0 = 完全是起点，1 = 完全是新动画
func _apply_blend(delta: float) -> void:
	if _blend_pose.is_empty() or _blend_total <= 0.0:
		return
	if delta > 0.0:
		_blend_left = maxf(_blend_left - delta, 0.0)
	var weight := 1.0 - _blend_left / _blend_total
	for key: Variant in _blend_pose:
		var sprite := key as Sprite2D
		if sprite == null or not is_instance_valid(sprite):
			continue
		var from: Dictionary = _blend_pose[key]
		sprite.position = (from["position"] as Vector2).lerp(sprite.position, weight)
		sprite.rotation = lerpf(float(from["rotation"]), sprite.rotation, weight)
		sprite.scale = (from["scale"] as Vector2).lerp(sprite.scale, weight)
		sprite.skew = lerpf(float(from["skew"]), sprite.skew, weight)
		sprite.self_modulate = (from["self_modulate"] as Color).lerp(
				sprite.self_modulate, weight)
	if _blend_left <= 0.0:
		_blend_pose.clear()
		_blend_total = 0.0


func _collect_nodes(root: Node) -> void:
	for child: Node in root.get_children():
		if child is AnimationPlayer:
			_players.append(child as AnimationPlayer)
		elif child is Sprite2D:
			_sprites.append(child as Sprite2D)
			if String(child.name) == GROUND_NODE_NAME:
				_ground_sprite = child as Sprite2D
		_collect_nodes(child)


func _stop_all() -> void:
	for player: AnimationPlayer in _players:
		player.stop()


func _apply_mask() -> void:
	if _hidden_prefixes.is_empty() and _shown_prefixes.is_empty() and _force_visible.is_empty():
		return
	var union_only := not _force_visible.is_empty()
	for sprite: Sprite2D in _sprites:
		var node_name := String(sprite.name)
		if union_only:
			sprite.visible = _force_visible.has(node_name) or _is_forced_shown(node_name)
			continue
		sprite.visible = _is_visible_by_mask(node_name)


## 把某条动画里「亮着」的部件收进并集（读 `visible` 轨道的关键帧值）
##
## 默认只看**第 0 帧**：动作中途才亮的多半是「闪一下」的部件 —— 各射手的 `shooting` 都在中段
## 亮一帧 `*_blink`（枪口 / 眼神），整段按住就变成常驻。
## [param all_keys] 为 true 时扫全部关键帧：眨眼这种「本体不动、闭眼帧在中段」的叠层必须用它，
## 否则闭眼那一帧本身会被并集压掉（看着就是「不眨眼」）。
func _collect_visible(anim_name: StringName, all_keys: bool = false) -> void:
	if anim_name == &"":
		return
	for player: AnimationPlayer in _players:
		if not player.has_animation(anim_name):
			continue
		var animation := player.get_animation(anim_name)
		if animation == null:
			continue
		for index in animation.get_track_count():
			if animation.track_get_type(index) != Animation.TYPE_VALUE:
				continue
			var path_text := String(animation.track_get_path(index))
			if not path_text.ends_with(":visible") or animation.track_get_key_count(index) <= 0:
				continue
			if _track_lights_up(animation, index, all_keys):
				_force_visible[path_text.trim_suffix(":visible")] = true


## 一条 `visible` 轨道会不会把部件点亮：默认看第 0 帧，[param all_keys] 时看任意一帧
func _track_lights_up(animation: Animation, index: int, all_keys: bool) -> bool:
	if not all_keys:
		return bool(animation.track_get_key_value(index, 0))
	for key in animation.track_get_key_count(index):
		if bool(animation.track_get_key_value(index, key)):
			return true
	return false


## 并集模式下仍然要显示的部件（`shown` 前缀压过一切）
func _is_forced_shown(node_name: String) -> bool:
	for prefix: String in _shown_prefixes:
		if node_name.begins_with(prefix):
			return true
	return false


func _is_visible_by_mask(node_name: String) -> bool:
	for prefix: String in _shown_prefixes:
		if node_name.begins_with(prefix):
			return true
	for prefix: String in _hidden_prefixes:
		if node_name.begins_with(prefix):
			return false
	return true


func _on_player_animation_finished(anim_name: StringName) -> void:
	if anim_name == _current_name:
		_current_name = &""
	animation_finished.emit(anim_name)
#endregion
