class_name HammerCursor
extends Node2D
## 「打僵尸」的锤子光标（原版 `CursorObject` 的 `CURSOR_TYPE_HAMMER`）。
##
## 原版是一整段 `Hammer.reanim`（锤头 / 锤柄 / 小件三条轨道，`anim_whack_zombie` 30 帧）。
## R2GA 管线还没转这个 reanim，这里按第 9 帧（命中帧）的轨道变换把两张关键贴图
## **静态合起来**：锤头 `hammer_1.png` 在鼠标点、锤柄 `Hammer_2.png` 接在左下方，
## 两者都转 63.9°、缩 0.8；挥击靠整组绕锤头转 -0.2→0.25 rad 再回位近似。
##
## 与原版的差异：
##   · 没有逐帧的锤柄弯折 / 小件抖动，挥击只有一次旋转；
##   · 锤子露出来时藏掉系统箭头（原版换光标后箭头就不见了），收起 / 退场时还原。

## 锤头贴图 / 锤柄贴图（`pak/reanim/` 下的原版素材）
const HEAD_TEXTURE := "res://pak/reanim/hammer_1.png"
const HANDLE_TEXTURE := "res://pak/reanim/Hammer_2.png"
## 原版第 9 帧的两条轨道变换
const SPRITE_ROTATION := 1.115
const SPRITE_SCALE := 0.8
## 锤柄中心相对锤头中心（第 9 帧 65.3,4.1 - 74.6,-29.3，乘 0.8）
const HANDLE_OFFSET := Vector2(-7.4, 26.7)
## 挥击角度与时长（原版 `anim_whack_zombie` 命中段约 0.1 秒，这里放慢到 0.2 秒看得清）
const SWING_BACK := -0.2
const SWING_FORWARD := 0.25
const SWING_SECONDS := 0.2
## 压在手持物 4092 之下、HUD 之上
const CURSOR_Z_INDEX := 4091

## 现在该不该显示（宿主给：操作已放开、空手、没被面板挡住）
var _can_show := Callable()
var _art: Node2D = null
var _tween: Tween = null
## 系统箭头现在是藏着的（退场 / 收起时负责还原）
var _cursor_hidden := false


## [param can_show] 每帧问一次；无效 Callable = 一直显示
func setup(can_show: Callable) -> void:
	_can_show = can_show
	z_index = CURSOR_Z_INDEX
	visible = false
	_build_art()
	set_process(true)


func _build_art() -> void:
	if _art != null:
		return
	_art = Node2D.new()
	_art.name = "Art"
	add_child(_art)
	var head := _make_sprite(HEAD_TEXTURE, "Head")
	if head != null:
		head.position = Vector2.ZERO
	var handle := _make_sprite(HANDLE_TEXTURE, "Handle")
	if handle != null:
		handle.position = HANDLE_OFFSET


func _make_sprite(path: String, node_name: String) -> Sprite2D:
	var texture := AssetRegistry.get_texture(path)
	if texture == null:
		Log.error("锤子光标：取不到贴图 %s" % path)
		return null
	var sprite := Sprite2D.new()
	sprite.name = node_name
	sprite.texture = texture
	sprite.rotation = SPRITE_ROTATION
	sprite.scale = Vector2(SPRITE_SCALE, SPRITE_SCALE)
	_art.add_child(sprite)
	return sprite


func _process(_delta: float) -> void:
	var allowed := true
	if _can_show.is_valid():
		allowed = bool(_can_show.call())
	visible = allowed
	_set_system_cursor_hidden(allowed)
	if visible:
		position = get_viewport().get_mouse_position()


func _set_system_cursor_hidden(hidden: bool) -> void:
	if hidden == _cursor_hidden:
		return
	_cursor_hidden = hidden
	Input.set_mouse_mode(Input.MOUSE_MODE_HIDDEN if hidden else Input.MOUSE_MODE_VISIBLE)


func _exit_tree() -> void:
	_set_system_cursor_hidden(false)


## 点下的那一下：锤头往前压一下再回位
func play_swing() -> void:
	if _art == null:
		return
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_art.rotation = SWING_BACK
	_tween = create_tween()
	_tween.tween_property(_art, "rotation", SWING_FORWARD, SWING_SECONDS * 0.35) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_tween.tween_property(_art, "rotation", SWING_BACK, SWING_SECONDS * 0.65) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
