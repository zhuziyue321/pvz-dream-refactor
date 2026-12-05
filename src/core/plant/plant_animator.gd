extends Node2D
class_name PlantAnimator
## 播放一株植物由 R2GA 转换出来的动画场景（`PlantDef.scene_path`）。
##
## 生成物结构（R2GA `-om auto`）：根 `Node2D` 下每个部件一个 `Sprite2D`，
## 每个动作一个 `AnimationPlayer`（节点 `Anim_<Reanim>_<动作>`，默认库里一条同名动画），
## 另有一个 `AnimLib` 装着 `ALL_ANIMS`（整条时间轴）。所以这里**不关心是哪个播放器**：
## 按动画名在所有 `AnimationPlayer` 里找，找到就播、其余停掉。
##
## 用法：
##   var animator := PlantRegistry.create_animator(ModLoader.registries, &"pvz:peashooter")
##   add_child(animator)
##   animator.play_role(PlantDef.ROLE_SHOOT, false)   ## 打一发，播完停在末帧
##
## 注意：`loop` 写在 `Animation` 资源上（不是播放器），而动画 `.tres` 由
## `AssetRegistry` 缓存共享 —— 同一株植物的所有实例共用同一份动画，最后调用的
## `loop` 值生效。植物的动作在全局是同一套口径（idle 循环、射击一次性），够用。

## 一次性动画播完（`loop = false` 时才有）；参数是完整动画名
signal animation_finished(anim_name: StringName)

## 本实例对应的植物定义（`setup()` 成功后才有）
var definition: PlantDef = null

## 生成场景的根（挂在本节点下，名字统一叫 `Body`）
var _body: Node2D = null
## 场景里全部 `AnimationPlayer`（含 `AnimLib`）
var _players: Array[AnimationPlayer] = []
## 当前正在播的完整动画名；没在播是空
var _current_name: StringName = &""


## 实例化并挂上动画场景；失败返回 false（已打日志，调用方不必判空后再打）
func setup(def: PlantDef) -> bool:
	if def == null:
		Log.error("PlantAnimator：植物定义为空，无法建立动画")
		return false
	if _body != null:
		Log.warn("PlantAnimator：已经绑定过场景（%s），本次 setup 被忽略" % def.scene_path)
		return true
	if def.scene_path == "":
		Log.error("PlantAnimator：植物 %s 没有动画场景路径" % String(def.id))
		return false
	var instance := AssetRegistry.instantiate(def.scene_path)
	if instance == null:
		Log.error("PlantAnimator：动画场景实例化失败（%s）" % def.scene_path)
		return false
	if not (instance is Node2D):
		Log.error("PlantAnimator：动画场景根不是 Node2D（%s）" % def.scene_path)
		instance.free()
		return false
	definition = def
	_body = instance as Node2D
	_body.name = "Body"
	add_child(_body)
	_collect_players(_body)
	if _players.is_empty():
		Log.error("PlantAnimator：动画场景里没有 AnimationPlayer（%s）" % def.scene_path)
		return false
	for player: AnimationPlayer in _players:
		player.animation_finished.connect(_on_player_animation_finished)
	return true


## 按完整动画名播放（`loop = false` 时播完停在末帧）
##
## `speed` 是原版 `mAnimRate / FPS` 的比例：1.0 = reanim 原始帧率。
func play(anim_name: StringName, loop: bool = true, speed: float = 1.0) -> bool:
	if anim_name == &"":
		return false
	if _players.is_empty():
		Log.warn("PlantAnimator：还没 setup，播放 %s 被忽略" % String(anim_name))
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
		return true
	Log.warn("PlantAnimator：场景里没有动画 %s（%s）" % [String(anim_name), definition.scene_path])
	return false


## 按角色播放（走 `PlantDef` 的别名表：`shoot` → `shooting` / `shoot` …）
func play_role(role: StringName, loop: bool = true, speed: float = 1.0) -> bool:
	if definition == null:
		Log.warn("PlantAnimator：还没 setup，角色 %s 播放被忽略" % String(role))
		return false
	return play(definition.get_animation_name(role), loop, speed)


## 回待机（`idle` 循环）；没有 idle 时返回 false
func play_idle() -> bool:
	return play_role(PlantDef.ROLE_IDLE, true)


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


## 这株植物全部可用动画（完整名，含 `ALL_ANIMS`）
func get_animation_names() -> Array[StringName]:
	var names: Array[StringName] = []
	for player: AnimationPlayer in _players:
		for anim_name: String in player.get_animation_list():
			names.append(StringName(anim_name))
	return names


## 朝左/朝右：原版整株镜像（reanim 只画朝右一套）
func set_facing_left(face_left: bool) -> void:
	if _body != null:
		_body.scale.x = -1.0 if face_left else 1.0


#region 内部
func _collect_players(root: Node) -> void:
	for child: Node in root.get_children():
		if child is AnimationPlayer:
			_players.append(child as AnimationPlayer)
		_collect_players(child)


func _stop_all() -> void:
	for player: AnimationPlayer in _players:
		player.stop()


func _on_player_animation_finished(anim_name: StringName) -> void:
	if anim_name == _current_name:
		_current_name = &""
	animation_finished.emit(anim_name)
#endregion
