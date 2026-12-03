extends TextureButton
class_name StartMenuFlowerButton
## 主菜单草丛里的小花：点一下花瓣脱落飘走（移植自 Dream 的 `start_menu_flower_button.gd`）
##
## 原版是 `GameSelector::MouseDown` 里按「点中花心 20px 内」触发花 reanim 播一次
## （`mAnimRate = 24`），播完复位。这里用一张自己的贴图当花瓣往下飘来代替 reanim，
## 落完复位、可以再点。差异见 `docs/备忘.md`。

## 花瓣下落总时长（秒）
@export var fall_time := 1.6
## 下落距离（像素）
@export var fall_distance := 60.0
## 左右摆动的幅度范围（像素）
@export var sway_range := Vector2(4.0, 12.0)

var _falling := false


## 用虚函数 `_pressed()` 而不是外接信号：花瓣是装饰，点一次就该有反馈，
## 不需要调用方记得接线。
func _pressed() -> void:
	if _falling:
		return
	_falling = true
	_spawn_petal()


func _spawn_petal() -> void:
	var petal := Sprite2D.new()
	petal.texture = texture_normal
	petal.centered = false
	petal.rotation = rotation
	petal.position = global_position
	# 贴在场景根下：它是「掉出去的小东西」，不该跟着 BG_Right 的入场位移再动一次
	var host: Node = get_tree().current_scene
	if host == null:
		host = self
	host.add_child(petal)

	visible = false
	var sway := randf_range(sway_range.x, sway_range.y)
	var start := petal.position
	var base_rotation := rotation
	var tween := create_tween()
	tween.tween_method(
		func(t: float) -> void:
			petal.position = start + Vector2(sin(t * TAU) * sway, fall_distance * t)
			petal.rotation = base_rotation + t * 2.0
			petal.modulate.a = 1.0 - t,
		0.0, 1.0, fall_time)
	tween.finished.connect(_on_fall_finished.bind(petal), CONNECT_ONE_SHOT)


func _on_fall_finished(petal: Sprite2D) -> void:
	if is_instance_valid(petal):
		petal.queue_free()
	visible = true
	_falling = false
