class_name SlotMachineView
extends Control
## 拉霸的机身 / 三根卷轴 / 拉杆 / 跑马灯字幕，一个节点画完。
##
## 坐标系挂在卡槽控件上（与 `SeedBankWidget` 同一套局部坐标），全部照原版 + 实机截图校准：
##   · 卡槽底板换 `SunBank.png`（78x87，`SeedBank.cpp:1015` 的拉霸分支）；
##   · 三张卡从 `x = 257 + 59i`、`y = 8` 摆，机身图 `SlotMachine_Overlay.png` 压 `(199,-2)`
##     （`Pack` 口径的 247/189 再按截图 +10 —— 三张卡必须和机身窗口对齐）；
##   · 拉杆挂件 `SlotMachine.reanim` 的 base / shaft / ball 三轨，挂件原点
##     `(106, -20)` = `handleRect(mX 483) - 377, mY - 20`；点热区 `(483, 0, 55, 80)`；
##   · 跑马灯字幕 `MESSAGE_STYLE_SLOT_MACHINE`：黄色 16 号、居中在 `x = 340`、基线 `y = 93`，
##     透明度按 0.75 秒一周期在 64..255 之间脉动。
##
## 拉杆动画照 `SlotMachine.reanim`：
##   `anim_pull` 帧 0→5（36fps，约 0.14s），`anim_return` 帧 4→9（24fps；9 环绕回 0 = 帧 4），
##   帧间线性插值；摆臂绕贴图中心旋转（`kx` 296°→422°），球柄跟着换位换大小。
##   前三次拉杆之前整根手柄按原版灰度三角波闪烁（55..255，周期 75 tick）。

## 机身图（285x108，三个窗口透明）
const OVERLAY_TEXTURE := "res://pak/images/SlotMachine_Overlay.png"
## 拉杆三截（base / shaft / ball）
const BASE_TEXTURE := "res://pak/reanim/SlotMachine_base.png"
const SHAFT_TEXTURE := "res://pak/reanim/SlotMachine_shaft.png"
const BALL_TEXTURE := "res://pak/reanim/SlotMachine_ball.png"
## 卷轴卡面场景由 `SlotReel` 自己建
const REEL_COUNT := 3
## 卷轴窗位置（卡槽局部坐标；原版 `GetSeedPacketPositionX()` 的拉霸分支 + 截图校准）
const REEL_ORIGIN := Vector2(257.0, 8.0)
const REEL_GAP := 59.0
## 机身图落点（卡槽局部坐标）
const OVERLAY_POS := Vector2(199.0, -2.0)
## 拉杆挂件原点：`handleRect.x - 377, handleRect.y - 20`（卡槽局部坐标）
const LEVER_ROOT := Vector2(106.0, -20.0)
## 拉杆点击区：`Challenge::SlotMachineGetHandleRect()`（卡槽局部坐标，55x80）
const LEVER_RECT := Rect2(483.0, 0.0, 55.0, 80.0)
## 跑马灯字幕：机身条中心 / 基线 / 宽度（原版 `MessageWidget::Draw()` 的拉霸分支）
const MESSAGE_CENTER_X := 340.0
const MESSAGE_BASELINE_Y := 93.0
const MESSAGE_WIDTH := 400.0
## 字幕 alpha：原版 64..255、周期 75 tick = 0.75 秒
const MESSAGE_ALPHA_MIN := 64.0 / 255.0
const MESSAGE_PULSE_SECONDS := 0.75

## 拉杆零件贴图尺寸（reanim 轨道里的原图尺寸，绘制时再乘轨道缩放）
const BASE_SIZE := Vector2(57.0, 156.0)
const SHAFT_SIZE := Vector2(95.0, 18.0)
const BALL_SIZE := Vector2(44.0, 44.0)
## 拉杆三截的帧数据：base 恒一帧；shaft = [中心, 旋转(度), 缩放]；ball = [中心, 缩放]
const BASE_FRAME := Vector3(378.5, 34.3, 0.6)
const SHAFT_FRAMES: Array = [
	[Vector2(378.3, 83.3), 296.0, Vector2(0.599, 0.599)],
	[Vector2(376.4, 80.3), 317.7, Vector2(0.355, 0.598)],
	[Vector2(378.4, 76.1), 356.0, Vector2(0.263, 0.599)],
	[Vector2(383.4, 73.8), 400.8, Vector2(0.336, 0.598)],
	[Vector2(388.0, 73.4), 422.2, Vector2(0.464, 0.598)],
	[Vector2(383.4, 73.8), 400.8, Vector2(0.336, 0.598)],
	[Vector2(378.4, 76.1), 356.0, Vector2(0.263, 0.599)],
	[Vector2(376.4, 80.3), 317.7, Vector2(0.355, 0.598)],
	[Vector2(378.3, 83.3), 296.0, Vector2(0.599, 0.599)],
]
const BALL_FRAMES: Array = [
	[Vector2(390.4, 31.2), 0.6],
	[Vector2(388.9, 46.4), 0.67],
	[Vector2(387.3, 61.6), 0.741],
	[Vector2(391.0, 87.7), 0.643],
	[Vector2(390.4, 101.1), 0.6],
	[Vector2(391.0, 87.7), 0.643],
	[Vector2(387.3, 61.6), 0.741],
	[Vector2(388.9, 46.4), 0.67],
	[Vector2(390.4, 31.2), 0.6],
]
## 帧数 / 两段动画的帧率（reanim 里 anim_pull rate=36、anim_return rate=24，基础 fps=12）
const LEVER_FRAME_COUNT := 9
const PULL_FRAMES := 5.0
const RETURN_FRAMES := 5.0
const PULL_FPS := 36.0
const RETURN_FPS := 24.0
## 前三次拉杆之前手柄闪烁（原版 `mSlotMachineRollCount < 3` 时给整根 reanim 刷灰度三角波）
const LEVER_FLASH_TICKS := 75
const LEVER_FLASH_GRAY_MIN := 55.0 / 255.0
const LEVER_FLASH_GRAY_MAX := 1.0

signal lever_pressed

enum LeverState { IDLE, PULL, HOLD, RETURN }

var _reels: Array[SlotReel] = []
var _overlay: TextureRect = null
var _message: Label = null
var _message_clock := 0.0
var _lever_root: Node2D = null
var _shaft: TextureRect = null
var _ball: TextureRect = null
var _base: TextureRect = null
var _lever_button: Button = null
var _lever_state := LeverState.IDLE
var _lever_time := 0.0
var _lever_frame := 0.0
## 拉杆闪烁（前三次拉杆之前）
var _lever_flash := false
var _flash_clock := 0.0


## 装配：机身、三根卷轴、拉杆、字幕（`add_child` 之后再调；尺寸 0）
func setup() -> bool:
	name = "SlotMachineView"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	position = Vector2.ZERO
	size = Vector2.ZERO

	var reel_layer := Control.new()
	reel_layer.name = "Reels"
	reel_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	reel_layer.size = Vector2.ZERO
	add_child(reel_layer)
	for i in REEL_COUNT:
		var reel := SlotReel.new()
		reel_layer.add_child(reel)
		if not reel.setup():
			return false
		reel.position = REEL_ORIGIN + Vector2(REEL_GAP * float(i), 0.0)
		_reels.append(reel)

	_overlay = TextureRect.new()
	_overlay.name = "Overlay"
	_overlay.texture = AssetRegistry.get_texture(OVERLAY_TEXTURE)
	_overlay.position = OVERLAY_POS
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _overlay.texture != null:
		_overlay.size = _overlay.texture.get_size()
	add_child(_overlay)

	_build_lever()
	_build_message()
	_apply_lever_pose(0.0)
	set_process(true)
	return true


## 第 [param index] 根卷轴（0..2）
func get_reel(index: int) -> SlotReel:
	return _reels[index] if index >= 0 and index < _reels.size() else null


## 跑马灯字幕（空串 = 清空）
func set_message(text: String) -> void:
	if _message == null:
		return
	_message.text = text
	_message_clock = 0.0


## 跑马灯字幕当前文本（空串 = 没有提示）
func get_message() -> String:
	return _message.text if _message != null else ""


## 前三次拉杆之前让手柄闪（原版 `DrawSlotMachine()` 的 `GetFlashingColor(mMainCounter, 75)`）
func set_lever_flash(enabled: bool) -> void:
	_lever_flash = enabled
	if not enabled:
		_set_lever_modulate(Color.WHITE)


## 拉杆：拉到底（`anim_pull` 播一遍后停住，等卷轴停稳再 [method play_return]）
func play_pull() -> void:
	_lever_state = LeverState.PULL
	_lever_time = 0.0


## 拉杆：弹回（`anim_return`）
func play_return() -> void:
	_lever_state = LeverState.RETURN
	_lever_time = 0.0


## 拉杆现在能不能点（动画中不接受连点）
func is_lever_ready() -> bool:
	return _lever_state == LeverState.IDLE


func _process(delta: float) -> void:
	_message_clock += delta
	if _message != null:
		var bounce := 1.0 - absf(fmod(_message_clock, MESSAGE_PULSE_SECONDS) \
			/ MESSAGE_PULSE_SECONDS * 2.0 - 1.0)
		var warped := 2.0 * bounce - bounce * bounce
		_message.modulate = Color(1.0, 1.0, 1.0,
			lerpf(MESSAGE_ALPHA_MIN, 1.0, warped))
	if _lever_state == LeverState.PULL:
		_lever_time += delta
		if _lever_time >= PULL_FRAMES / PULL_FPS:
			_lever_time = PULL_FRAMES / PULL_FPS
			_lever_state = LeverState.HOLD
		_apply_lever_pose(minf(_lever_time * PULL_FPS, PULL_FRAMES))
	elif _lever_state == LeverState.RETURN:
		_lever_time += delta
		var frame := minf(_lever_time * RETURN_FPS, RETURN_FRAMES)
		if frame >= RETURN_FRAMES:
			_lever_state = LeverState.IDLE
		_apply_lever_pose(4.0 + frame)
	_update_lever_flash(delta)


#region 内部：拉杆 / 字幕
## 手柄闪烁：灰度三角波在 55..255 之间来回（原版 75 tick 一个来回）
func _update_lever_flash(delta: float) -> void:
	if not _lever_flash or _lever_state != LeverState.IDLE:
		_set_lever_modulate(Color.WHITE)
		return
	_flash_clock += delta
	var phase := fmod(_flash_clock / 0.75, 1.0)
	var gray := lerpf(LEVER_FLASH_GRAY_MIN, LEVER_FLASH_GRAY_MAX,
		1.0 - absf(phase * 2.0 - 1.0))
	_set_lever_modulate(Color(gray, gray, gray))


func _set_lever_modulate(color: Color) -> void:
	if _base != null:
		_base.modulate = color
	if _shaft != null:
		_shaft.modulate = color
	if _ball != null:
		_ball.modulate = color


## 摆到帧 [param frame_pos]（0..8，小数 = 两帧间线性插值；回弹段经 9 环绕回 0）
func _apply_lever_pose(frame_pos: float) -> void:
	_lever_frame = frame_pos
	if _shaft == null or _ball == null:
		return
	var f0 := clampi(int(floor(frame_pos)), 0, LEVER_FRAME_COUNT - 1)
	var f1 := (f0 + 1) % LEVER_FRAME_COUNT
	var frac := clampf(frame_pos - float(f0), 0.0, 1.0)
	var shaft_a: Array = SHAFT_FRAMES[f0]
	var shaft_b: Array = SHAFT_FRAMES[f1]
	_shaft.position = (shaft_a[0] as Vector2).lerp(shaft_b[0], frac) - SHAFT_SIZE * 0.5
	_shaft.rotation_degrees = lerpf(shaft_a[1], shaft_b[1], frac)
	_shaft.scale = (shaft_a[2] as Vector2).lerp(shaft_b[2], frac)
	var ball_a: Array = BALL_FRAMES[f0]
	var ball_b: Array = BALL_FRAMES[f1]
	_ball.position = (ball_a[0] as Vector2).lerp(ball_b[0], frac) - BALL_SIZE * 0.5
	_ball.scale = Vector2.ONE * lerpf(ball_a[1], ball_b[1], frac)


func _build_lever() -> void:
	_lever_root = Node2D.new()
	_lever_root.name = "Lever"
	_lever_root.position = LEVER_ROOT
	add_child(_lever_root)

	## 原版 track 顺序：shaft 在 base 下面（底座压住杆根），ball 最上
	_base = _make_part(BASE_TEXTURE, "Base", BASE_SIZE, 1)
	_shaft = _make_part(SHAFT_TEXTURE, "Shaft", SHAFT_SIZE, 0)
	_ball = _make_part(BALL_TEXTURE, "Ball", BALL_SIZE, 2)
	var base_scale := BASE_FRAME.z
	_base.position = Vector2(BASE_FRAME.x, BASE_FRAME.y) - BASE_SIZE * 0.5
	_base.scale = Vector2(base_scale, base_scale)

	_lever_button = Button.new()
	_lever_button.name = "LeverButton"
	_lever_button.position = LEVER_RECT.position
	_lever_button.size = LEVER_RECT.size
	_lever_button.flat = true
	_lever_button.focus_mode = Control.FOCUS_NONE
	_lever_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_lever_button.pressed.connect(func() -> void: lever_pressed.emit())
	add_child(_lever_button)


func _make_part(texture_path: String, node_name: String, part_size: Vector2,
		z: int) -> TextureRect:
	var part := TextureRect.new()
	part.name = node_name
	part.texture = AssetRegistry.get_texture(texture_path)
	part.size = part_size
	part.pivot_offset = part_size * 0.5
	part.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	part.stretch_mode = TextureRect.STRETCH_SCALE
	part.z_index = z
	part.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lever_root.add_child(part)
	return part


func _build_message() -> void:
	_message = Label.new()
	_message.name = "Marquee"
	_message.position = Vector2(MESSAGE_CENTER_X - MESSAGE_WIDTH * 0.5,
		MESSAGE_BASELINE_Y - 15.0)
	_message.size = Vector2(MESSAGE_WIDTH, 24.0)
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_message.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_message.add_theme_font_override("font", AssetRegistry.get_font("res://assets/fonts/方正少儿_GBK.ttf"))
	_message.add_theme_font_size_override("font_size", 16)
	_message.add_theme_color_override("font_color", Color(250.0 / 255.0, 250.0 / 255.0, 0.0))
	add_child(_message)
#endregion
