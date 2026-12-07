class_name OneShotEffect
extends Node2D
## 一次性特效：把 R2GA 转出的单场景动画播完就自毁（水花 / 火爆辣椒的火墙）。
##
## 场景根是普通 `Node2D` + `AnimationPlayer`（不是 `ReanimAnimator`），
## 动画资源里每条动画都写全了部件的 `visible`，播一遍即可，不需要状态机。
##
## 用法：
##   OneShotEffect.spawn(parent, SPLASH_SCENE, at, &"ALL_ANIMS", 1.0, 1.3, z)
##   OneShotEffect.spawn(parent, FIRE_SCENE, at, &"fire_flame", 1.0, 1.0, z,
##           &"fire_done", FIRE_SWITCH_SECONDS, FIRE_TOTAL_SECONDS)

## 水花（原版 `REANIM_SPLASH`）：`Zombie::PoolSplash()` / 缠绕水草拖人下水都用它
const SPLASH_SCENE := "res://assets/reanim/effects/splash/splash.tscn"
const SPLASH_ANIM := &"ALL_ANIMS"
## 火爆辣椒的火墙（原版 `REANIM_JALAPENO_FIRE`）：先循环 `flame`，半秒后换 `done`
const FIRE_SCENE := "res://assets/reanim/effects/fire/fire.tscn"
const FIRE_FLAME_ANIM := &"fire_flame"
const FIRE_DONE_ANIM := &"fire_done"

var _player: AnimationPlayer = null
var _next_anim: StringName = &""
var _switch_left := 0.0
var _left := 0.0


## 生成并开始播放；[param duration] <= 0 时按动画长度（[param switch_seconds] 之后自动换 [param next_anim]）
static func spawn(parent: Node, scene_path: String, at: Vector2,
		anim: StringName = &"ALL_ANIMS", speed: float = 1.0,
		scale_factor: float = 1.0, z: int = 0,
		next_anim: StringName = &"", switch_seconds: float = 0.0,
		duration: float = 0.0) -> OneShotEffect:
	if parent == null:
		return null
	var scene := AssetRegistry.instantiate(scene_path)
	if scene == null:
		Log.warn("OneShotEffect：特效场景实例化失败（%s）" % scene_path)
		return null
	var effect := OneShotEffect.new()
	effect.name = "OneShotEffect"
	effect.position = at
	effect.z_index = z
	effect.scale = Vector2(scale_factor, scale_factor)
	effect.add_child(scene)
	parent.add_child(effect)
	effect._play(anim, speed, next_anim, switch_seconds, duration)
	return effect


## 水花的快捷入口（[param scale_factor] 原版拖下水那朵是 1.3）
static func spawn_splash(parent: Node, at: Vector2, z: int = 0,
		scale_factor: float = 1.0) -> OneShotEffect:
	return spawn(parent, SPLASH_SCENE, at, SPLASH_ANIM, 1.0, scale_factor, z)


## 火墙的一格：`flame` 循环到 [param switch_seconds] 后换 `done` 收尾（原版 50 / 100 tick）
static func spawn_fire(parent: Node, at: Vector2, z: int = 0,
		switch_seconds: float = 0.5, total_seconds: float = 1.0) -> OneShotEffect:
	return spawn(parent, FIRE_SCENE, at, FIRE_FLAME_ANIM, 1.0, 1.0, z,
			FIRE_DONE_ANIM, switch_seconds, total_seconds)


func _play(anim: StringName, speed: float, next_anim: StringName,
		switch_seconds: float, duration: float) -> void:
	## 场景里可能有两个 `AnimationPlayer`（`AnimLib` 装全套动作表、`Anim_*` 装单独那条）：
	## 先找**真的带这条动画**的那个，找不到才退回第一个
	_player = _find_player_with_anim(self, anim)
	if _player == null:
		_player = _find_player(self)
	if _player == null or _player.get_animation_list().is_empty():
		Log.warn("OneShotEffect：特效场景里没有 AnimationPlayer")
		queue_free()
		return
	var anim_name := _pick_anim(anim)
	if anim_name == &"":
		queue_free()
		return
	_next_anim = _pick_anim(next_anim) if next_anim != &"" else &""
	_switch_left = switch_seconds
	_player.play(anim_name, -1.0, maxf(speed, 0.001))
	if duration > 0.0:
		_left = duration
	else:
		var animation := _player.get_animation(anim_name)
		_left = (animation.length / maxf(speed, 0.001)) if animation != null else 0.5


func _process(delta: float) -> void:
	_left -= delta
	if _next_anim != &"" and _switch_left > 0.0:
		_switch_left -= delta
		if _switch_left <= 0.0:
			if _player != null and _player.has_animation(_next_anim):
				_player.play(_next_anim, -1.0, 1.0)
			_next_anim = &""
	if _left <= 0.0:
		queue_free()


## 场景里可能没有目标动画（模组换皮）：退回第一条，保证特效至少出现一秒
func _pick_anim(anim: StringName) -> StringName:
	if anim != &"" and _player.has_animation(anim):
		return anim
	var names := _player.get_animation_list()
	return StringName(names[0]) if not names.is_empty() else &""


static func _find_player(root: Node) -> AnimationPlayer:
	for child: Node in root.get_children():
		if child is AnimationPlayer:
			return child as AnimationPlayer
		var nested := _find_player(child)
		if nested != null:
			return nested
	return null


## 带指定动画的那个 `AnimationPlayer`（R2GA 场景里 `AnimLib` 排在前面，但只装 `ALL_ANIMS`）
static func _find_player_with_anim(root: Node, anim: StringName) -> AnimationPlayer:
	if anim == &"":
		return null
	for child: Node in root.get_children():
		var player := child as AnimationPlayer
		if player != null and player.has_animation(anim):
			return player
		var nested := _find_player_with_anim(child, anim)
		if nested != null:
			return nested
	return null
