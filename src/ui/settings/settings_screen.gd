class_name SettingsScreen
extends Control
## 设置面板的界面壳（由 autoload `SettingsPanel` 实例化并常驻）
##
## 样式：半透明黑底 + 白色边框 + 白字 + 圆角矩形（`UiStyle`）；
## 页签贴在面板**右侧**、由上到下竖排：「快捷键」「模组」。
##
## 只做「壳 + 页路由」，内容全在 `SettingsPage` 里拼，组件见 `src/ui/widgets/`：
##   SettingsPage / SettingsSection / SettingsRow / SettingsTabButton / KeyBindingRow
##
## 尺寸按 1066x600 基准算：面板 760x470 居中偏左，右边留 132 给页签。

signal closed
signal capture_state_changed(capturing: bool)

## 面板主体尺寸
const PANEL_SIZE := Vector2(760.0, 470.0)
## 页签列宽 / 页签之间的竖直间距
const TAB_WIDTH := 132.0
const TAB_GAP := 8.0
## 页签左边缘压进面板边框的像素（视觉上连成一体，不出现双线）
const TAB_OVERLAP := 2.0

var _frame: Control
var _body: PanelContainer
var _tabs: VBoxContainer
var _page_holder: Control
var _pages: Array[SettingsPage] = []
var _tab_buttons: Array[SettingsTabButton] = []
var _binding_rows: Array[KeyBindingRow] = []
var _active_page := 0
var _capturing_rows := 0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	## 铺满全屏并吃掉鼠标：面板开着时点不到下层的按钮 / 木牌
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_frame()
	_build_body()
	_build_tabs()
	_build_pages()
	resized.connect(_update_layout)
	_update_layout()
	visible = false


#region 开关
func open() -> void:
	_cancel_all_captures()
	visible = true
	_select_page(_active_page)


func close() -> void:
	_cancel_all_captures()
	visible = false
	closed.emit()


func is_capturing() -> bool:
	return _capturing_rows > 0
#endregion


#region 搭建
func _build_frame() -> void:
	_frame = Control.new()
	_frame.name = "Frame"
	## 只有子控件（面板 / 页签）吃鼠标，Frame 自己不吃
	_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_frame)


func _build_body() -> void:
	_body = PanelContainer.new()
	_body.name = "Body"
	_body.add_theme_stylebox_override("panel", UiStyle.panel_box())
	_frame.add_child(_body)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	_body.add_child(column)

	var header := HBoxContainer.new()
	column.add_child(header)
	var title := UiStyle.label("设置", UiStyle.FONT_SIZE_TITLE)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var close_button := UiStyle.make_button("关闭")
	close_button.pressed.connect(_on_close_pressed)
	header.add_child(close_button)

	column.add_child(UiStyle.divider())

	_page_holder = Control.new()
	_page_holder.name = "PageHolder"
	_page_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_page_holder)


func _build_tabs() -> void:
	_tabs = VBoxContainer.new()
	_tabs.name = "Tabs"
	_tabs.add_theme_constant_override("separation", TAB_GAP)
	_tabs.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.add_child(_tabs)


func _build_pages() -> void:
	_build_key_page(_add_page("快捷键"))
	## 模组页留空：等模组系统接口定稿（`docs/架构.md` §4），界面先占位
	_add_page("模组")
	_select_page(0)


func _build_key_page(page: SettingsPage) -> void:
	page.add_hint("点右侧按钮后按下新按键即可改绑，Esc 取消。改动立即生效并写入 %s。" % KeyBindings.SAVE_PATH)
	var section := page.add_section("快捷键")
	var actions := KeyBindings.get_actions()
	if actions.is_empty():
		section.add_content(UiStyle.label("暂无可用快捷键", UiStyle.FONT_SIZE, UiStyle.TEXT_MUTED))
	for action: StringName in actions:
		var row := KeyBindingRow.new()
		row.setup_key(action, KeyBindings.get_label(action), KeyBindings.get_binding(action))
		row.binding_changed.connect(_on_binding_changed)
		row.capture_state_changed.connect(_on_capture_state_changed)
		section.add_content(row)
		_binding_rows.append(row)

	var reset_all := UiStyle.make_button("全部恢复默认")
	reset_all.pressed.connect(_on_reset_all_pressed)
	page.add_footer_node(reset_all)


## 加一个页面 + 一个页签，返回页面本体
func _add_page(tab_title: String) -> SettingsPage:
	var page := SettingsPage.new()
	page.setup()
	_page_holder.add_child(page)
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pages.append(page)

	var button := SettingsTabButton.new()
	button.setup(tab_title)
	button.pressed.connect(_select_page.bind(_pages.size() - 1))
	_tabs.add_child(button)
	_tab_buttons.append(button)
	return page


func _select_page(index: int) -> void:
	if index < 0 or index >= _pages.size():
		return
	_active_page = index
	_cancel_all_captures()
	for i in _pages.size():
		_pages[i].visible = i == index
	for i in _tab_buttons.size():
		_tab_buttons[i].set_active(i == index)


## 居中摆放：面板在左、页签贴它右边；面板尺寸变了只动这里
func _update_layout() -> void:
	if _frame == null:
		return
	var total := Vector2(PANEL_SIZE.x + TAB_WIDTH, PANEL_SIZE.y)
	_frame.size = total
	_frame.position = ((size - total) * 0.5).round()
	_body.position = Vector2.ZERO
	_body.size = PANEL_SIZE
	_tabs.position = Vector2(PANEL_SIZE.x - TAB_OVERLAP, 0.0)
	_tabs.size = Vector2(TAB_WIDTH, PANEL_SIZE.y)
#endregion


#region 快捷键页
func _on_binding_changed(action: StringName, binding: Dictionary) -> void:
	KeyBindings.set_binding(action, int(binding.get("keycode", 0)),
		bool(binding.get("ctrl", false)),
		bool(binding.get("shift", false)),
		bool(binding.get("alt", false)))
	var conflict := KeyBindings.find_conflict(action)
	if conflict != &"":
		Log.warn("设置面板：快捷键冲突 —— %s 与 %s 都绑定到 %s"
			% [KeyBindings.get_label(action), KeyBindings.get_label(conflict),
			KeyBindings.action_text(action)])


func _on_reset_all_pressed() -> void:
	KeyBindings.reset_all()
	for row: KeyBindingRow in _binding_rows:
		row.set_binding(KeyBindings.get_binding(row.action))
	Log.info("设置面板：快捷键已全部恢复默认")


func _on_capture_state_changed(capturing: bool) -> void:
	_capturing_rows = maxi(_capturing_rows + (1 if capturing else -1), 0)
	capture_state_changed.emit(is_capturing())


func _cancel_all_captures() -> void:
	for row: KeyBindingRow in _binding_rows:
		row.cancel_capture()


func _on_close_pressed() -> void:
	close()
#endregion
