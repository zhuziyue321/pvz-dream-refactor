class_name UserDialog
extends Control
## 用户切换 / 新建 / 改名 / 删除面板（原版 `Lawn/Widget/UserDialog.cpp` + `NewUserDialog.cpp`）
##
## 原版的用户界面是三个独立对话框（UserDialog / NewUserDialog / ConfirmDeleteUserDialog），
## 这里收进一个常驻 Control：列表页 ↔ 输入页 ↔ 删除确认页，一次只显示一页，
## 省得在主菜单里管理多个实例。
##
## 视觉边界：用户面板照搬原版 `LawnDialog` —— `dialog_*` 9-slice 石框 + `button_*` 石按钮，
## 不用 `UiStyle`；`MessageBox` / `SettingsPanel` 才走自绘 `UiStyle`。
##
## 行为对齐原版：
##   · 列表里当前用户排第一，其余按名字不区分大小写排序；选中行绿底白字（原版 ListWidget 的 mSelect）。
##   · 双击列表项 = 点「好」（原版 ListClicked 的 clickCount == 2 → FinishUserDialog(true)）。
##   · 用户少于 8 个才显示「（建立一位新用户）」那一行。
##   · 名字最长 12 个字符，空名 / 重名由 `UserManager` 拒绝，错误原因显示在输入框下方。
##   · 没有当前用户时（首次启动 / 删光）只能先建一个：隐藏取消按钮，ESC 也停在输入页。
##
## 落点：由 `start_menu.gd` 在 `_ready()` 创建并 add_child，木牌上的「换用户」调 `open_list()`。

## 面板关闭（用户点了取消 / 切换成功）
signal closed

enum Mode { LIST, CREATE, RENAME, CONFIRM_DELETE }

## 原版双击判定：Godot 默认 0.5s，够手速慢的玩家用
const DOUBLE_CLICK_INTERVAL_MSEC := 500
## 原版列表颜色（`gUserListWidgetColors`）：底 / 选中 / 正文
const LIST_BG := Color(0.090196, 0.094118, 0.137255, 1.0)
const LIST_SELECTED := Color(0.078431, 0.705882, 0.058824, 1.0)
const LIST_TEXT := Color(0.921569, 0.882353, 0.705882, 1.0)
const ERROR_COLOR := Color(1.0, 0.45, 0.35, 1.0)
## 原版输入框配色（`LawnCommon.cpp` 的 `gLawnEditWidgetColors`）：
## COLOR_BKG / COLOR_OUTLINE 是全透明（底由 IMAGE_EDITBOX 贴图提供，pak 里只有 gif、
## Godot 导不进来，这里退成暗底 + 描边），COLOR_TEXT=240,240,255，
## COLOR_HILITE=白、COLOR_HILITE_TEXT=黑。
const EDIT_TEXT := Color(0.941176, 0.941176, 1.0)
const EDIT_SELECTION := Color(1.0, 1.0, 1.0, 1.0)
const EDIT_SELECTION_TEXT := Color(0.0, 0.0, 0.0, 1.0)
## 原版对话框标题 / 正文金色（LawnDialog 的 Color(0xE0, 0xBB, 0x62)）
const GOLD_COLOR := Color(0.878431, 0.733333, 0.384314, 1.0)
const OUTLINE_COLOR := Color(0.14, 0.09, 0.05, 1.0)
const SFX_TAP := "res://pak/sounds/tap.ogg"
const SFX_BLEEP := "res://pak/sounds/bleep.ogg"

## 原版 UserDialog 的尺寸：宽 107+93*2+120=413；
## 列表页高 45+97+54*4+148=506，输入 / 删除确认页用 45+97+54*1+148=344（比原版 290 多留一行给错误提示）
const PANEL_WIDTH := 413.0
const PANEL_HEIGHT_LIST := 506.0
const PANEL_HEIGHT_FORM := 344.0
const PANEL_HEIGHT_CONFIRM := 344.0
## 列表区：原版 `GetWidth()-60` 宽、200 高；放到 9-slice 中段
const LIST_RECT := Rect2(71.0, 146.0, 271.0, 200.0)
const LIST_ERROR_RECT := Rect2(71.0, 348.0, 271.0, 20.0)
const BUTTON_GRID_POS := Vector2(84.0, 370.0)
const BUTTON_SIZE := Vector2(117.0, 46.0)
const CONTENT_LEFT := 36.0
const CONTENT_TOP := 146.0
const CONTENT_WIDTH := 331.0
## 输入 / 删除确认页内容区高度：面板高 - 标题下沿 - 底部留白（左右留白取同值）
const CONTENT_HEIGHT_FORM := PANEL_HEIGHT_FORM - CONTENT_TOP - CONTENT_LEFT
const ROW_HEIGHT := 24.0
const FONT_TITLE := 24
const FONT_BODY := 18
const FONT_LIST := 16

var _mode: Mode = Mode.LIST
var _selected_name := ""
var _rename_old_name := ""
var _last_clicked_name := ""
var _last_clicked_msec := 0

var _panel: PvzDialogFrame
var _title_label: Label
var _list_view: VBoxContainer
var _action_grid: GridContainer
var _rows: VBoxContainer
var _list_error: Label
var _button_create: Button
var _button_rename: PvzStoneButton
var _button_delete: PvzStoneButton
var _button_ok: PvzStoneButton
var _button_cancel: PvzStoneButton
var _form_view: VBoxContainer
var _form_prompt: Label
var _name_edit: LineEdit
var _form_error: Label
var _form_ok: PvzStoneButton
var _form_cancel: PvzStoneButton
var _confirm_view: VBoxContainer
var _confirm_label: Label
var _confirm_yes: PvzStoneButton
var _confirm_no: PvzStoneButton
## 用户名 → 行按钮；`_row_order` 保证列表顺序不依赖 Dictionary 的键序
var _row_buttons: Dictionary = {}
var _row_order: Array[String] = []


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build_ui()
	_show_mode(Mode.LIST)


#region 对外入口
## 打开用户列表，默认选中当前用户
func open_list() -> void:
	visible = true
	_set_header("你是谁？")
	_open_list(UserManager.get_current_user_name())


## 打开「建立新用户」。首次启动没有任何用户时由主菜单直接调这个
func open_create() -> void:
	visible = true
	_set_header("建立新用户")
	_rename_old_name = ""
	_form_prompt.text = "请输入你的名字："
	_form_error.visible = false
	_name_edit.text = ""
	## 没有当前用户时不允许取消（原版会再弹「请输入名字」，这里直接不给退路）
	_form_cancel.visible = UserManager.get_current_profile() != null
	_show_mode(Mode.CREATE)
	_name_edit.call_deferred("grab_focus")


## 打开改名页，预填旧名字并把光标放到末尾（原版 NewUserDialog::SetName）
func open_rename(user_name: String) -> void:
	visible = true
	_set_header("重命名用户")
	_rename_old_name = user_name
	_form_prompt.text = "请输入新的名字："
	_form_error.visible = false
	_name_edit.text = user_name
	_form_cancel.visible = true
	_show_mode(Mode.RENAME)
	_name_edit.grab_focus()
	_name_edit.caret_column = user_name.length()


func close() -> void:
	visible = false
	_mode = Mode.LIST
	_list_error.visible = false
	_form_error.visible = false
	closed.emit()
#endregion


#region 输入
func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed(&"ui_cancel"):
		_handle_cancel()
		get_viewport().set_input_as_handled()
		return
	## 输入页的回车也在这里统一收口：`_input` 早于 GUI，标记已处理就不会再触发
	## LineEdit 的 text_submitted，避免提交两次。
	if event.is_action_pressed(&"ui_accept"):
		match _mode:
			Mode.LIST:
				_on_ok_pressed()
			Mode.CREATE, Mode.RENAME:
				_submit_form()
			Mode.CONFIRM_DELETE:
				_on_delete_yes()
		get_viewport().set_input_as_handled()


func _handle_cancel() -> void:
	match _mode:
		Mode.LIST:
			_on_cancel_pressed()
		Mode.CREATE:
			_on_create_cancel_pressed()
		Mode.RENAME:
			_open_list(_rename_old_name)
		Mode.CONFIRM_DELETE:
			_open_list(_selected_name)
#endregion


#region 列表页
func _open_list(preferred_name: String) -> void:
	_set_header("你是谁？")
	_rebuild_rows()
	_last_clicked_name = ""

	var target := preferred_name
	if target.is_empty() or not _row_buttons.has(target):
		target = UserManager.get_current_user_name()
	if target.is_empty() or not _row_buttons.has(target):
		target = _row_order[0] if not _row_order.is_empty() else ""
	_select_name(target)
	_list_error.visible = false
	_show_mode(Mode.LIST)


## 重建用户行：保留「建立新用户」那一行，其余行按 `UserManager` 的顺序重造
func _rebuild_rows() -> void:
	for child: Node in _rows.get_children():
		if child != _button_create:
			child.free()
	_row_buttons.clear()
	_row_order.clear()

	## 原版列表当前用户排第一，其余按名字不区分大小写排序（ProfileMgr 的 StringLessNoCase）
	var names := UserManager.get_user_names()
	var current_name := UserManager.get_current_user_name()
	var has_current := not current_name.is_empty() and names.has(current_name)
	if has_current:
		names.erase(current_name)
	names.sort_custom(_name_less)
	if has_current:
		names.insert(0, current_name)
	for user_name: String in names:
		var row := _make_row_button(user_name)
		row.pressed.connect(_on_row_pressed.bind(user_name))
		_rows.add_child(row)
		_row_buttons[user_name] = row
		_row_order.append(user_name)

	if _button_create.get_parent() == null:
		_rows.add_child(_button_create)
	_button_create.visible = _row_order.size() < UserManager.MAX_USERS
	_rows.move_child(_button_create, -1)


func _select_name(user_name: String) -> void:
	_selected_name = user_name
	for row_name: String in _row_order:
		var button := _row_buttons.get(row_name) as Button
		if button != null:
			_style_row(button, row_name == user_name)
	_refresh_action_buttons()


func _refresh_action_buttons() -> void:
	var has_selection := not _selected_name.is_empty() and _row_buttons.has(_selected_name)
	_set_action_enabled(_button_rename, has_selection)
	_set_action_enabled(_button_delete, has_selection)
	_set_action_enabled(_button_ok, has_selection)


func _set_action_enabled(button: PvzStoneButton, enabled: bool) -> void:
	button.disabled = not enabled
	button.queue_redraw()


func _show_list_error(text: String) -> void:
	_list_error.text = text
	_list_error.visible = true


func _on_row_pressed(user_name: String) -> void:
	var now := Time.get_ticks_msec()
	var is_double_click := _last_clicked_name == user_name \
		and now - _last_clicked_msec <= DOUBLE_CLICK_INTERVAL_MSEC
	## 触发过双击就清记录，免得连点三下又算一次双击
	_last_clicked_name = "" if is_double_click else user_name
	_last_clicked_msec = now

	_select_name(user_name)
	if is_double_click:
		_confirm_switch()


func _on_create_pressed() -> void:
	open_create()


func _on_rename_pressed() -> void:
	if _selected_name.is_empty():
		_show_list_error("请选择一个用户")
		return
	open_rename(_selected_name)


func _on_delete_pressed() -> void:
	if _selected_name.is_empty():
		_show_list_error("请选择一个用户")
		return
	_confirm_label.text = "确定要删除用户 \"" + _selected_name + "\" 吗？\n该操作无法撤销！"
	_set_header("删除用户")
	_show_mode(Mode.CONFIRM_DELETE)


func _on_ok_pressed() -> void:
	_confirm_switch()


## 点「好」/ 双击：切到选中用户并关面板
func _confirm_switch() -> void:
	if _selected_name.is_empty():
		_show_list_error("请选择一个用户")
		return
	var error := UserManager.switch_user(_selected_name)
	if not error.is_empty():
		_show_list_error(error)
		return
	close()


func _on_cancel_pressed() -> void:
	## 原版没有当前用户时点取消会弹创建提示；这里直接回到创建页
	if UserManager.get_current_profile() == null:
		open_create()
		return
	close()
#endregion


#region 输入页
func _submit_form() -> void:
	var entered := UserManager.normalize_name(_name_edit.text)
	if _mode == Mode.CREATE:
		var had_current := UserManager.get_current_profile() != null
		var error := UserManager.add_user(entered)
		if not error.is_empty():
			_show_form_error(error)
			return
		if had_current:
			_open_list(_canonical_name(entered))
		else:
			close()
		return

	if _mode == Mode.RENAME:
		var error := UserManager.rename_user(_rename_old_name, entered)
		if not error.is_empty():
			_show_form_error(error)
			return
		_open_list(_canonical_name(entered))


## 用户名的实际大小写（大小写只改一次的改名 / 输入大小写不一致时，列表键要对得上）
func _canonical_name(user_name: String) -> String:
	var profile := UserManager.get_profile(user_name)
	return profile.name if profile != null else user_name


## 原版 `StringLessNoCase` 的排序口径
func _name_less(a: String, b: String) -> bool:
	return a.to_lower() < b.to_lower()


func _show_form_error(text: String) -> void:
	_form_error.text = text
	_form_error.visible = true


func _on_name_changed(_text: String) -> void:
	_form_error.visible = false


func _on_name_submitted(_text: String) -> void:
	_submit_form()


func _on_create_cancel_pressed() -> void:
	if UserManager.get_current_profile() == null:
		_show_form_error("请先创建一个用户")
		return
	_open_list("")
#endregion


#region 删除确认页
func _on_delete_yes() -> void:
	var deleting_name := _selected_name
	var previous_name := _previous_name(deleting_name)
	var error := UserManager.delete_user(deleting_name)
	if not error.is_empty():
		_open_list(deleting_name)
		_show_list_error(error)
		return
	## 删光之后只能先建一个（原版 FinishConfirmDeleteUserDialog 里 DoCreateUserDialog）
	if UserManager.get_current_profile() == null:
		open_create()
		return
	_open_list(previous_name)


## 删除后选中上一行（原版 FinishDeleteUser 的 aSelIdx--），第一行则回到第一行
func _previous_name(user_name: String) -> String:
	var index := _row_order.find(user_name)
	return _row_order[index - 1] if index > 0 else ""
#endregion


#region 构建界面
func _build_ui() -> void:
	# 原版对话框是模态的，但没有压暗背景：用一层全屏透明 Control 拦住下面的按钮
	var blocker := Control.new()
	blocker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	blocker.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(blocker)

	_panel = PvzDialogFrame.new()
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(_panel)
	_apply_panel_size(Mode.LIST)

	_title_label = _make_label("你是谁？", FONT_TITLE, GOLD_COLOR)
	_title_label.position = Vector2(0.0, 4.0)
	_title_label.size = Vector2(PANEL_WIDTH, 60.0)
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_title_label.add_theme_constant_override("outline_size", 2)
	_title_label.add_theme_color_override("font_outline_color", OUTLINE_COLOR)
	_panel.add_child(_title_label)

	_build_list_view()
	_build_form_view()
	_build_confirm_view()


func _build_list_view() -> void:
	_list_view = VBoxContainer.new()
	_list_view.position = LIST_RECT.position
	_list_view.size = Vector2(LIST_RECT.size.x, LIST_RECT.size.y + 22.0)
	_list_view.add_theme_constant_override("separation", 2)
	_panel.add_child(_list_view)

	var list_frame := PanelContainer.new()
	list_frame.custom_minimum_size = LIST_RECT.size
	list_frame.size = LIST_RECT.size
	list_frame.add_theme_stylebox_override("panel", _make_list_style())
	_list_view.add_child(list_frame)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list_frame.add_child(scroll)

	_rows = VBoxContainer.new()
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", 0)
	scroll.add_child(_rows)

	_button_create = _make_row_button("（建立一位新用户）")
	_button_create.pressed.connect(_on_create_pressed)
	_rows.add_child(_button_create)

	_list_error = _make_label("", FONT_BODY - 2, ERROR_COLOR)
	_list_error.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_list_error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_list_error.custom_minimum_size = Vector2(0.0, 20.0)
	_list_error.visible = false
	_list_view.add_child(_list_error)

	_action_grid = GridContainer.new()
	_action_grid.columns = 2
	_action_grid.position = BUTTON_GRID_POS
	_action_grid.size = Vector2(BUTTON_SIZE.x * 2.0 + 12.0, BUTTON_SIZE.y * 2.0 + 8.0)
	_action_grid.add_theme_constant_override("h_separation", 12)
	_action_grid.add_theme_constant_override("v_separation", 8)
	_panel.add_child(_action_grid)

	_button_rename = _make_action_button("重命名")
	_button_delete = _make_action_button("删除")
	_button_ok = _make_action_button("好")
	_button_cancel = _make_action_button("取消")
	_button_rename.pressed.connect(_on_rename_pressed)
	_button_delete.pressed.connect(_on_delete_pressed)
	_button_ok.pressed.connect(_on_ok_pressed)
	_button_cancel.pressed.connect(_on_cancel_pressed)
	for button: PvzStoneButton in [_button_rename, _button_delete, _button_ok, _button_cancel]:
		_action_grid.add_child(button)


func _build_form_view() -> void:
	_form_view = VBoxContainer.new()
	_form_view.position = Vector2(CONTENT_LEFT, CONTENT_TOP)
	_form_view.size = Vector2(CONTENT_WIDTH, CONTENT_HEIGHT_FORM)
	_form_view.alignment = BoxContainer.ALIGNMENT_CENTER
	_form_view.add_theme_constant_override("separation", 12)
	_form_view.visible = false
	_panel.add_child(_form_view)

	_form_prompt = _make_label("", FONT_BODY, GOLD_COLOR)
	_form_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_form_view.add_child(_form_prompt)

	_name_edit = _make_line_edit()
	_name_edit.text_changed.connect(_on_name_changed)
	_name_edit.text_submitted.connect(_on_name_submitted)
	_form_view.add_child(_name_edit)

	_form_error = _make_label("", FONT_BODY - 3, ERROR_COLOR)
	_form_error.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_form_error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_form_error.visible = false
	_form_view.add_child(_form_error)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 12)
	_form_view.add_child(buttons)

	_form_ok = _make_action_button("好")
	_form_cancel = _make_action_button("取消")
	_form_ok.pressed.connect(_submit_form)
	_form_cancel.pressed.connect(_on_create_cancel_pressed)
	buttons.add_child(_form_ok)
	buttons.add_child(_form_cancel)


func _build_confirm_view() -> void:
	_confirm_view = VBoxContainer.new()
	_confirm_view.position = Vector2(CONTENT_LEFT, CONTENT_TOP)
	_confirm_view.size = Vector2(CONTENT_WIDTH, CONTENT_HEIGHT_FORM)
	_confirm_view.alignment = BoxContainer.ALIGNMENT_CENTER
	_confirm_view.add_theme_constant_override("separation", 18)
	_confirm_view.visible = false
	_panel.add_child(_confirm_view)

	_confirm_label = _make_label("", FONT_BODY, LIST_TEXT)
	_confirm_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_confirm_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_confirm_view.add_child(_confirm_label)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 12)
	_confirm_view.add_child(buttons)

	_confirm_yes = _make_action_button("是")
	_confirm_no = _make_action_button("否")
	_confirm_yes.pressed.connect(_on_delete_yes)
	_confirm_no.pressed.connect(func() -> void: _open_list(_selected_name))
	buttons.add_child(_confirm_yes)
	buttons.add_child(_confirm_no)


## 每页的面板高度：列表页 4 个中部块，输入 / 删除确认页 1 个
func _panel_height(mode: Mode) -> float:
	match mode:
		Mode.LIST:
			return PANEL_HEIGHT_LIST
		Mode.CONFIRM_DELETE:
			return PANEL_HEIGHT_CONFIRM
		_:
			return PANEL_HEIGHT_FORM


## 改尺寸后重新按中心对齐：9-slice 的重复次数由 size 推出，所以只变高不变宽
func _apply_panel_size(mode: Mode) -> void:
	var panel_size := Vector2(PANEL_WIDTH, _panel_height(mode))
	_panel.custom_minimum_size = panel_size
	_panel.offset_left = -panel_size.x * 0.5
	_panel.offset_top = -panel_size.y * 0.5
	_panel.offset_right = panel_size.x * 0.5
	_panel.offset_bottom = panel_size.y * 0.5


func _show_mode(mode: Mode) -> void:
	_mode = mode
	_apply_panel_size(mode)
	_list_view.visible = mode == Mode.LIST
	_action_grid.visible = mode == Mode.LIST
	_form_view.visible = mode == Mode.CREATE or mode == Mode.RENAME
	_confirm_view.visible = mode == Mode.CONFIRM_DELETE


## 原版三个对话框各有自己的标题（WHO ARE YOU? / NEW USER / RENAME USER），这里用同一个石拱换字
func _set_header(text: String) -> void:
	if _title_label != null:
		_title_label.text = text


func _make_action_button(text: String) -> PvzStoneButton:
	var button := PvzStoneButton.new()
	button.label_text = text
	button.custom_minimum_size = BUTTON_SIZE
	button.mouse_entered.connect(_play_sfx.bind(SFX_BLEEP))
	button.pressed.connect(_play_sfx.bind(SFX_TAP))
	return button


func _make_row_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.custom_minimum_size = Vector2(0.0, ROW_HEIGHT)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size", FONT_LIST)
	var face := UiStyle.font()
	if face != null:
		button.add_theme_font_override("font", face)
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	button.mouse_entered.connect(_play_sfx.bind(SFX_BLEEP))
	button.pressed.connect(_play_sfx.bind(SFX_TAP))
	_style_row(button, false)
	return button


func _style_row(button: Button, selected: bool) -> void:
	var bg := LIST_SELECTED if selected else LIST_BG
	var text_color := Color.WHITE if selected else LIST_TEXT
	button.add_theme_stylebox_override("normal", _make_row_style(bg))
	button.add_theme_stylebox_override("hover", _make_row_style(bg.lightened(0.08)))
	button.add_theme_stylebox_override("pressed", _make_row_style(bg.lightened(0.04)))
	for key: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(key, text_color)


func _make_row_style(bg: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.set_corner_radius_all(0)
	style.content_margin_left = 8.0
	style.content_margin_right = 8.0
	style.content_margin_top = 2.0
	style.content_margin_bottom = 2.0
	style.anti_aliasing = true
	return style


func _make_list_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = LIST_BG
	style.border_color = Color(0.0, 0.0, 0.0, 1.0)
	style.set_border_width_all(2)
	style.set_corner_radius_all(0)
	style.content_margin_left = 2.0
	style.content_margin_right = 2.0
	style.content_margin_top = 2.0
	style.content_margin_bottom = 2.0
	style.anti_aliasing = true
	return style


func _make_label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	var face := UiStyle.font()
	if face != null:
		label.add_theme_font_override("font", face)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _make_line_edit() -> LineEdit:
	var edit := LineEdit.new()
	edit.max_length = UserManager.MAX_NAME_LENGTH
	edit.custom_minimum_size = Vector2(0.0, 32.0)
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var face := UiStyle.font()
	if face != null:
		edit.add_theme_font_override("font", face)
	edit.add_theme_font_size_override("font_size", FONT_BODY)
	edit.add_theme_color_override("font_color", EDIT_TEXT)
	edit.add_theme_color_override("caret_color", EDIT_SELECTION)
	edit.add_theme_color_override("selection_color", EDIT_SELECTION)
	edit.add_theme_color_override("font_selected_color", EDIT_SELECTION_TEXT)
	edit.add_theme_stylebox_override("normal", _make_edit_style(false))
	edit.add_theme_stylebox_override("focus", _make_edit_style(true))
	return edit


func _make_edit_style(focused: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.04, 0.05, 0.08, 1.0)
	style.border_color = GOLD_COLOR.darkened(0.35) if focused else Color(0.0, 0.0, 0.0, 1.0)
	style.set_border_width_all(2)
	style.set_corner_radius_all(0)
	style.content_margin_left = 8.0
	style.content_margin_right = 8.0
	style.content_margin_top = 4.0
	style.content_margin_bottom = 4.0
	style.anti_aliasing = true
	return style


func _play_sfx(path: String) -> void:
	var stream := AssetRegistry.get_audio(path)
	if stream != null:
		SoundManager.play_sfx_with_pool(stream)
#endregion
