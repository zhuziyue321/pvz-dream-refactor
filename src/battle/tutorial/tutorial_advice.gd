class_name TutorialAdvice
extends Control
## 1-1 教程的提示条 + 箭头（原版 `MessageWidget` 的 TUTORIAL 档 / `TutorialPointer`）。
##
## 只管「显示什么、指哪」：台词与时机由关卡脚本的 `run_flow()` 一句一句排，
## 目标在哪由战斗场景算好再传进来（本类不认识卡槽 / 阳光 / 草坪）。
##
## 提示条照原版 `MessageWidget::Draw()` 的 TUTORIAL_LEVEL1 档（1-1 用的就是这一档）：
## 通栏纯黑条钉在 `y = 400`、高 110（黑 alpha 128），文字 (253, 245, 173) 28 号、
## 在条内垂直居中再上移 4px（原版 `aTextOffsetY = -4`）；几何全在 tscn 里，本类不摆位。
## 文字按原版 `AnimateCurve(75, 0, counter % 75, 192, 255, BOUNCE_SLOW_MIDDLE)` 呼吸。
##
## 箭头是一枚朝下的黄色三角，跟着目标每帧重算位置并上下浮动。原版 `Board::TutorialArrowShow()`
## 放的是粒子 `PARTICLE_SEED_PACKET_PICK`（`pak/particles/SeedPacketPick.xml` 的 `IMAGE_DOWNARROW`），
## 本作 pak 没有这张贴图，改用同朝向的矢量三角，差异记在 `docs/模块/关卡1-1.md`。

## 提示文字变化（空串 = 收起）
signal advice_changed(text: String)

## 呼吸周期（原版 `AnimateCurve(75, 0, counter % 75, 192, 255, ...)` = 0.75 秒）
const PULSE_SECONDS := 0.75
const ALPHA_MIN := 192.0
const ALPHA_MAX := 255.0
## 箭头相对目标的上移（原版箭头悬在目标正上方，尖端指向目标）
const ARROW_LIFT := 46.0
const ARROW_BOB := 6.0
const BOB_SECONDS := 0.6

@onready var _panel: PanelContainer = $HintPanel
@onready var _label: Label = $HintPanel/HintLabel
@onready var _arrow: Control = $Arrow

var _pulse: Tween = null
var _bob: Tween = null
var _target: Vector2 = Vector2.ZERO
var _has_target := false
var _bob_offset := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.hide()
	_arrow.hide()
	_arrow.draw.connect(_draw_arrow)


func _exit_tree() -> void:
	_stop_pulse()
	_stop_bob()


#region 提示条
## 显示一句台词；空串 = 收起
func show_advice(text: String) -> void:
	if text.is_empty():
		hide_advice()
		return
	_label.text = text
	_panel.show()
	_start_pulse()
	advice_changed.emit(text)


func hide_advice() -> void:
	_panel.hide()
	_stop_pulse()


func _start_pulse() -> void:
	_stop_pulse()
	_pulse = create_tween().set_loops()
	_pulse.tween_method(_apply_pulse, 0.0, 1.0, PULSE_SECONDS)


func _stop_pulse() -> void:
	if _pulse != null and _pulse.is_valid():
		_pulse.kill()
	_pulse = null
	_apply_pulse(0.5)


func _apply_pulse(t: float) -> void:
	if not is_instance_valid(_label):
		return
	var bounce := 1.0 - absf(2.0 * t - 1.0)
	var warped := 2.0 * bounce - bounce * bounce
	_label.modulate.a = lerpf(ALPHA_MIN, ALPHA_MAX, warped) / 255.0
#endregion


#region 箭头
## 把箭头尖端摆到 [at]（父节点局部坐标）；每帧由宿主重算，所以阳光飘走也跟得上
func update_pointer(at: Vector2) -> void:
	_target = at
	_has_target = true
	_arrow.show()
	_arrow.position = at + Vector2(0.0, -ARROW_LIFT + _bob_offset)
	_arrow.queue_redraw()
	if _bob == null:
		_start_bob()


func hide_pointer() -> void:
	_has_target = false
	_arrow.hide()
	_stop_bob()


func has_pointer() -> bool:
	return _has_target


func _start_bob() -> void:
	_stop_bob()
	_bob = create_tween().set_loops()
	_bob.tween_method(_set_bob, 0.0, 1.0, BOB_SECONDS)


func _stop_bob() -> void:
	if _bob != null and _bob.is_valid():
		_bob.kill()
	_bob = null
	_bob_offset = 0.0


func _set_bob(t: float) -> void:
	_bob_offset = sin(t * TAU) * ARROW_BOB
	if _has_target and is_instance_valid(_arrow):
		_arrow.position = _target + Vector2(0.0, -ARROW_LIFT + _bob_offset)


## 朝下三角：原版箭头的形状近似（黄底 + 深描边）
func _draw_arrow() -> void:
	var tri := PackedVector2Array([
		Vector2(-13.0, -20.0), Vector2(13.0, -20.0), Vector2(0.0, 4.0),
	])
	_arrow.draw_colored_polygon(tri, Color(1.0, 0.88, 0.18, 1.0))
	_arrow.draw_polyline(PackedVector2Array([
		tri[0], tri[1], tri[2], tri[0],
	]), Color(0.24, 0.12, 0.02, 1.0), 2.0)
#endregion
