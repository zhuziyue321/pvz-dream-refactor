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

## 生成场景的根（挂在本节点下，名字统一叫 `Body`）
var _body: Node2D = null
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
	_manual_advance = manual_advance
	_collect_nodes(_body)
	if _players.is_empty():
		Log.error("%s：动画场景里没有 AnimationPlayer（%s）" % [_log_name, scene_path])
		return false
	for player: AnimationPlayer in _players:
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
func set_visible_union(anim_names: Array[StringName]) -> void:
	_force_visible.clear()
	for anim_name: StringName in anim_names:
		_collect_visible(anim_name)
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
func play(anim_name: StringName, loop: bool = true, speed: float = 1.0,
		start_time: float = 0.0) -> bool:
	if anim_name == &"":
		return false
	if _players.is_empty():
		Log.warn("%s：还没 setup，播放 %s 被忽略" % [_log_name, String(anim_name)])
		return false
	for player: AnimationPlayer in _players:
		if not player.has_animation(anim_name):
			continue
		_stop_all()
		var animation := player.get_animation(anim_name)
		if animation != null:
			## 动画资源是共享缓存：同一动作在所有实例上用同一个 loop 口径
			animation.loop_mode = Animation.LOOP_LINEAR if loop else Animation.LOOP_NONE
		player.play(anim_name, -1.0, speed)
		_current_name = anim_name
		if start_time > 0.0 and animation != null and animation.length > 0.0:
			player.seek(fmod(start_time, animation.length), true)
		if _manual_advance:
			player.advance(0.0)
			_apply_mask()
		return true
	Log.warn("%s：场景里没有动画 %s" % [_log_name, String(anim_name)])
	return false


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
func play_role(role: StringName, loop: bool = true, speed: float = 1.0) -> bool:
	var anim_name := resolve_role_name(role)
	if anim_name == &"":
		Log.warn("%s：没有角色 %s 对应的动画" % [_log_name, String(role)])
		return false
	return play(anim_name, loop, speed)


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
	if _body != null:
		_body.scale.x = -1.0 if face_left else 1.0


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


## 把某条动画里「亮着」的部件收进并集（读 `visible` 轨道第 0 帧的值）
func _collect_visible(anim_name: StringName) -> void:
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
			if bool(animation.track_get_key_value(index, 0)):
				_force_visible[path_text.trim_suffix(":visible")] = true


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
