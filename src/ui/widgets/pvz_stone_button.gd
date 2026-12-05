class_name PvzStoneButton
extends BaseButton
## 原版 `DrawStoneButton` 的石按钮（`GameButton.cpp`）
##
## 外观全在 `pvz_stone_button.tscn`：左 36 / 中 46（`TILE` 平铺）/ 右 35 三段贴图 + 叠一个居中 Label。
## 旧版是脚本 `_draw()` 自绘 —— 非 `@tool` 时编辑器不跑 `_ready()`，贴图取不到、按钮一片空白；
## 改成场景节点后编辑器里就能看见，脚本只剩状态切换。
##
## 本脚本负责三件事：
##   · `label_text` 转发给场景里的 Label（按钮在 `.tscn` 里就是 117x46 的固定体积）
##   · 按下换 `button_down_*` 贴图，并把内容整体右 / 下挪 1px（原版手感）
##   · 悬停提亮文字色、禁用压暗（正常色由场景里 Label 的 `font_color` 决定）

## 悬停 / 禁用时的文字色（正常色从场景读，不在这里重复）
const TEXT_HOVER := Color(0.82, 1.0, 0.62, 1.0)
const TEXT_DISABLED := Color(0.55, 0.55, 0.55, 1.0)
## 按下时内容整体位移（原版 `DrawStoneButton` 的 +1/+1）
const PRESS_OFFSET := Vector2(1.0, 1.0)

## 按下时换的三段贴图；正常态直接用场景里 TextureRect 的 texture
@export var down_left: Texture2D
@export var down_middle: Texture2D
@export var down_right: Texture2D

var label_text := "":
	set(value):
		label_text = value
		if is_node_ready():
			_label.text = value

@onready var _content: Control = $Content
@onready var _left: TextureRect = $Content/Left
@onready var _middle: TextureRect = $Content/Middle
@onready var _right: TextureRect = $Content/Right
@onready var _label: Label = $Content/Label

var _is_down := false
## 正常态贴图（`.tscn` 里 TextureRect 绑的那三张）与正常文字色
var _up_left: Texture2D
var _up_middle: Texture2D
var _up_right: Texture2D
var _normal_text_color := Color.WHITE


func _ready() -> void:
	_up_left = _left.texture
	_up_middle = _middle.texture
	_up_right = _right.texture
	_normal_text_color = _label.get_theme_color("font_color")
	_label.text = label_text
	button_down.connect(_on_button_down)
	button_up.connect(_on_button_up)
	mouse_entered.connect(_refresh_text_color)
	mouse_exited.connect(_on_mouse_exited)
	_refresh_text_color()


## 按选中 / 可用状态开关按钮：`disabled` 改完顺带把文字压暗（`disabled` 本身没有信号）
func set_action_enabled(enabled: bool) -> void:
	disabled = not enabled
	_refresh_text_color()


func is_action_enabled() -> bool:
	return not disabled


func _on_button_down() -> void:
	_is_down = true
	_swap_textures(true)
	_content.position = PRESS_OFFSET
	_refresh_text_color()


func _on_button_up() -> void:
	_release()


func _on_mouse_exited() -> void:
	_release()


func _release() -> void:
	_is_down = false
	_swap_textures(false)
	_content.position = Vector2.ZERO
	_refresh_text_color()


func _swap_textures(down: bool) -> void:
	_left.texture = down_left if down else _up_left
	_middle.texture = down_middle if down else _up_middle
	_right.texture = down_right if down else _up_right


func _refresh_text_color() -> void:
	var color := _normal_text_color
	if disabled:
		color = TEXT_DISABLED
	elif is_hovered() and not _is_down:
		color = TEXT_HOVER
	_label.add_theme_color_override("font_color", color)
