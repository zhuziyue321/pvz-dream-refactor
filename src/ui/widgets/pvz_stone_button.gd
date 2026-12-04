class_name PvzStoneButton
extends BaseButton
## 原版 `DrawStoneButton` 的石按钮（`GameButton.cpp`）
##
## 左右两端固定切片，中间按 46px 平铺；按下换成 `button_down_*` 并整体右/下挪 1px。
## 文字用项目字体近似原版的绿色内嵌字，白/绿字 + 深色描边；不依赖 Godot 主题。
##
## 只用原版素材，不套 `UiStyle`；只在 `UserDialog` 这类原版对话框里用。

const LEFT := "res://pak/images/button_left.png"
const MIDDLE := "res://pak/images/button_middle.png"
const RIGHT := "res://pak/images/button_right.png"
const DOWN_LEFT := "res://pak/images/button_down_left.png"
const DOWN_MIDDLE := "res://pak/images/button_down_middle.png"
const DOWN_RIGHT := "res://pak/images/button_down_right.png"

const FONT_SIZE := 18
const TEXT_COLOR := Color(0.62, 1.0, 0.5, 1.0)
const TEXT_HOVER := Color(0.82, 1.0, 0.62, 1.0)
const TEXT_DISABLED := Color(0.55, 0.55, 0.55, 1.0)
const OUTLINE_COLOR := Color(0.06, 0.14, 0.03, 1.0)

var label_text := "":
	set(value):
		label_text = value
		queue_redraw()

var _left: Texture2D
var _middle: Texture2D
var _right: Texture2D
var _down_left: Texture2D
var _down_middle: Texture2D
var _down_right: Texture2D
var _is_down := false


func _ready() -> void:
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	custom_minimum_size = Vector2(117.0, 46.0)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_left = AssetRegistry.get_texture(LEFT)
	_middle = AssetRegistry.get_texture(MIDDLE)
	_right = AssetRegistry.get_texture(RIGHT)
	_down_left = AssetRegistry.get_texture(DOWN_LEFT)
	_down_middle = AssetRegistry.get_texture(DOWN_MIDDLE)
	_down_right = AssetRegistry.get_texture(DOWN_RIGHT)
	button_down.connect(_on_button_down)
	button_up.connect(_on_button_up)
	mouse_entered.connect(queue_redraw)
	mouse_exited.connect(_on_mouse_exited)
	resized.connect(queue_redraw)
	queue_redraw()


func _on_button_down() -> void:
	_is_down = true
	queue_redraw()


func _on_button_up() -> void:
	_is_down = false
	queue_redraw()


func _on_mouse_exited() -> void:
	_is_down = false
	queue_redraw()


func _draw() -> void:
	if _left == null or _middle == null or _right == null:
		return
	var draw_down := _is_down and not disabled
	var left := _down_left if draw_down else _left
	var middle := _down_middle if draw_down else _middle
	var right := _down_right if draw_down else _right

	var offset := Vector2(1.0, 1.0) if draw_down else Vector2.ZERO
	var x := offset.x
	var y := offset.y
	draw_texture(left, Vector2(x, y))
	x += left.get_width()
	var repeat := int((size.x - left.get_width() - right.get_width()) / middle.get_width())
	for i in repeat:
		draw_texture(middle, Vector2(x, y))
		x += middle.get_width()
	draw_texture(right, Vector2(x, y))

	var font := UiStyle.font()
	if font == null or label_text.is_empty():
		return
	var text_size := font.get_string_size(label_text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, FONT_SIZE)
	var text_pos := Vector2(
		(size.x - text_size.x) * 0.5 + offset.x,
		(size.y + font.get_ascent(FONT_SIZE) - font.get_descent(FONT_SIZE)) * 0.5 + offset.y
	)
	var text_color := TEXT_COLOR
	if disabled:
		text_color = TEXT_DISABLED
	elif is_hovered():
		text_color = TEXT_HOVER
	draw_string_outline(font, text_pos, label_text, HORIZONTAL_ALIGNMENT_LEFT, -1.0,
		FONT_SIZE, 1, OUTLINE_COLOR)
	draw_string(font, text_pos, label_text, HORIZONTAL_ALIGNMENT_LEFT, -1.0,
		FONT_SIZE, text_color)
