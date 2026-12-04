class_name SettingsRow
extends HBoxContainer
## 设置项的一行：左侧名称 + 右侧控件槽（`src/ui/widgets/` 的通用组件）
##
## 后续任何「名称 + 控件」型设置项都从它拼：
##     var row := SettingsRow.new()
##     row.setup("全屏")
##     row.add_control(UiStyle.make_check_box(""))
## 右侧槽是右对齐的 HBox，可以连续挂多个控件（如「滑条 + 数值」）。
## 名称 Label 开了 `clip_text`，最小宽度返回 0，长文案不会把面板撑宽。

const MIN_HEIGHT := 40.0

var _name_label: Label
var _content: HBoxContainer


func setup(label_text: String) -> void:
	custom_minimum_size = Vector2(0.0, MIN_HEIGHT)
	add_theme_constant_override("separation", 12)
	_name_label = UiStyle.label(label_text)
	_name_label.clip_text = true
	_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_name_label)
	_content = HBoxContainer.new()
	_content.alignment = BoxContainer.ALIGNMENT_END
	_content.add_theme_constant_override("separation", 8)
	_content.size_flags_horizontal = Control.SIZE_SHRINK_END
	add_child(_content)


## 往右侧槽里加控件（返回它自己，方便接着调属性）
func add_control(control: Control) -> Control:
	_content.add_child(control)
	return control


## 行名称（设置项标题）
func set_label_text(text: String) -> void:
	if _name_label != null:
		_name_label.text = text
