class_name SettingsPage
extends VBoxContainer
## 设置面板里的一个页面（可滚动）
##
## 组件清单（后续加功能直接拼，不用碰面板壳）：
##   · `add_section(title)`            分组标题 + 分隔线
##   · `add_row("名称")`               名称 + 右侧控件槽
##   · `add_hint("说明")`              灰色说明文字（自动换行）
##   · `add_toggle(...)`               开关行（bool）
##   · `add_slider(...)`               滑条 + 数值显示行（float）
##   · `add_option(...)`               下拉框行（枚举下标 int）
##   · `add_text(...)`                 单行输入行（String）
##   · `add_gap(8)` / `add_node(x)`    空白 / 任意控件
##   · `add_footer_node(x)`            页脚（固定贴在页面底部，不随内容滚动）
##   · `set_body(x)`                   整页换成自定义布局（左右分栏这类，藏掉默认滚动列表）
##
## 两种搭法：
##   · `setup()`        —— 独占一页，自带 ScrollContainer（设置面板的页签页）
##   · `setup_inline()` —— 内嵌，不建滚动区，`add_*` 直接落在本节点下（模组详情里嵌设置项）
##
## 横向滚动关掉：内容宽度跟着面板走；纵向由 ScrollContainer 兜住。

var _list: VBoxContainer
var _scroll: ScrollContainer
var _footer: HBoxContainer


## 独占一页：内容超长时由自己的 ScrollContainer 滚动
func setup() -> void:
	_apply_common()

	_scroll = ScrollContainer.new()
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_scroll)

	_list = _make_list()
	_scroll.add_child(_list)
	_build_footer()


## 内嵌用：外层已经有滚动容器时用这个，避免 ScrollContainer 套 ScrollContainer
## （内层算不出高度，内容会被压扁）。模组详情里的设置项就是这样嵌进去的。
func setup_inline() -> void:
	_apply_common()
	_list = _make_list()
	add_child(_list)
	_build_footer()


func _apply_common() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 10)


func _make_list() -> VBoxContainer:
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 10)
	return list


## 页脚放在滚动区外面：内容再长也贴着页面底部
func _build_footer() -> void:
	_footer = HBoxContainer.new()
	_footer.alignment = BoxContainer.ALIGNMENT_END
	_footer.add_theme_constant_override("separation", 8)
	_footer.visible = false
	add_child(_footer)


#region 内容
func add_section(title: String) -> SettingsSection:
	var section := SettingsSection.new()
	section.setup(title)
	_list.add_child(section)
	return section


func add_row(label_text: String) -> SettingsRow:
	var row := SettingsRow.new()
	row.setup(label_text)
	_list.add_child(row)
	return row


## 灰色说明文字；换行交给 Godot（`AUTOWRAP_WORD_SMART` 对中文按字断，长了会断在词中间，
## 需要固定断点时在文案里手写 `\n`）
func add_hint(text: String) -> Label:
	var hint := UiStyle.label(text, UiStyle.FONT_SIZE_SMALL, UiStyle.TEXT_MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_list.add_child(hint)
	return hint


## 空白间隔（名字不能叫 `add_spacer`：BoxContainer 自带同名方法，重写会签名冲突）
func add_gap(height: float) -> Control:
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0.0, height)
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_list.add_child(gap)
	return gap


func add_node(control: Control) -> Control:
	_list.add_child(control)
	return control


## 页脚控件（右对齐、贴页面底部；放了东西才显示）
func add_footer_node(control: Control) -> Control:
	_footer.add_child(control)
	_footer.visible = true
	return control


## 整页换成自定义布局：藏掉默认的滚动列表，插一个撑满页面的控件（页脚位置不变）
##
## 用于左右分栏这类「自己管滚动」的页面（如模组列表 `ModsBrowser`）。
## 换完之后不要再调本页的 `add_*` —— 那些会落到已隐藏的默认列表里，看不见。
## 只在 `setup()` 模式下有意义；`setup_inline()` 没有自己的滚动区，这里只挪位置。
func set_body(control: Control) -> Control:
	if _scroll != null:
		_scroll.visible = false
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	control.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(control)
	## 插在页脚前面，页脚才还在最底下
	move_child(control, _footer.get_index())
	return control


## 开关型设置项；[param on_toggled] 收到 bool
func add_toggle(label_text: String, value: bool, on_toggled: Callable = Callable()) -> SettingsRow:
	var row := add_row(label_text)
	var check := UiStyle.make_check_box("")
	check.button_pressed = value
	if on_toggled.is_valid():
		check.toggled.connect(func(pressed: bool) -> void: on_toggled.call(pressed))
	row.add_control(check)
	return row


## 数值型设置项（滑条 + 右侧数值）；[param on_changed] 收到 float
func add_slider(label_text: String, min_value: float, max_value: float, step: float,
		value: float, on_changed: Callable = Callable()) -> SettingsRow:
	var row := add_row(label_text)
	var slider := UiStyle.make_slider(min_value, max_value, step)
	slider.value = value
	var value_label := UiStyle.label(str(snappedf(value, step)), UiStyle.FONT_SIZE_SMALL, UiStyle.TEXT_MUTED)
	value_label.custom_minimum_size = Vector2(48.0, 0.0)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	slider.value_changed.connect(func(new_value: float) -> void:
		value_label.text = str(snappedf(new_value, step))
		if on_changed.is_valid():
			on_changed.call(new_value))
	row.add_control(slider)
	row.add_control(value_label)
	return row


## 选项型设置项（下拉框）；[param on_changed] 收到选中项的下标（int）
##
## 下标与 `items` 一一对应，文案改了下标不变；要存的是「第几项」而不是文案。
func add_option(label_text: String, items: PackedStringArray, selected: int,
		on_changed: Callable = Callable()) -> SettingsRow:
	var row := add_row(label_text)
	var option := UiStyle.make_option_button(items)
	if option.item_count > 0:
		option.select(clampi(selected, 0, option.item_count - 1))
	if on_changed.is_valid():
		option.item_selected.connect(func(index: int) -> void: on_changed.call(index))
	row.add_control(option)
	return row


## 文本型设置项（单行输入框）；[param on_changed] 每次改动都来（逐字），
## [param on_submitted] 只在回车确认时来一次（适合记日志 / 落盘，别在逐字回调里写盘）
func add_text(label_text: String, value: String, placeholder: String = "",
		on_changed: Callable = Callable(), on_submitted: Callable = Callable()) -> SettingsRow:
	var row := add_row(label_text)
	var edit := UiStyle.make_line_edit(value, placeholder)
	if on_changed.is_valid():
		edit.text_changed.connect(func(text: String) -> void: on_changed.call(text))
	if on_submitted.is_valid():
		edit.text_submitted.connect(func(text: String) -> void: on_submitted.call(text))
	row.add_control(edit)
	return row
#endregion
