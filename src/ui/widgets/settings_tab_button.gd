class_name SettingsTabButton
extends Button
## 贴在面板右侧的竖排页签（`src/ui/widgets/` 的通用组件）
##
## 左边贴住面板：左两角不圆、左边框为 0（样式见 `UiStyle.tab_box()`）；
## 选中态用面板同色底 + 全白边，未选中态压暗文字。

const MIN_HEIGHT := 48.0

var _active := false


func setup(label_text: String) -> void:
	text = label_text
	focus_mode = Control.FOCUS_NONE
	alignment = HORIZONTAL_ALIGNMENT_CENTER
	custom_minimum_size = Vector2(0.0, MIN_HEIGHT)
	add_theme_font_size_override("font_size", UiStyle.FONT_SIZE)
	var face := UiStyle.font()
	if face != null:
		add_theme_font_override("font", face)
	add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	set_active(false)


func set_active(value: bool) -> void:
	_active = value
	add_theme_color_override("font_color", UiStyle.TEXT if value else UiStyle.TEXT_MUTED)
	add_theme_color_override("font_hover_color", UiStyle.TEXT)
	add_theme_color_override("font_pressed_color", UiStyle.TEXT)
	add_theme_color_override("font_focus_color", UiStyle.TEXT)
	add_theme_stylebox_override("normal", UiStyle.tab_box(value, false))
	add_theme_stylebox_override("hover", UiStyle.tab_box(value, true))
	add_theme_stylebox_override("pressed", UiStyle.tab_box(value, true))


func is_active() -> bool:
	return _active
