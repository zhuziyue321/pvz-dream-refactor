class_name SettingsSection
extends VBoxContainer
## 设置页里的一个分组：标题 + 分隔线 + 内容槽
##
## 页面里用 `SettingsPage.add_section("快捷键")` 拿一个，再 `add_content()` 塞行。

var _body: VBoxContainer


func setup(title: String) -> void:
	add_theme_constant_override("separation", 8)
	add_child(UiStyle.label(title, UiStyle.FONT_SIZE_SECTION))
	add_child(UiStyle.divider())
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 6)
	add_child(_body)


## 往分组里加一行 / 说明 / 任意控件
func add_content(control: Control) -> Control:
	_body.add_child(control)
	return control
