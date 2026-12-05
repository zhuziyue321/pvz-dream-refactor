class_name UserDialog
extends Control
## 用户切换列表（原版 `Lawn/Widget/UserDialog.cpp`）
##
## 三页拆成三个场景，各自一个脚本：
##   · 本文件 / `user_dialog.tscn` —— 列表页 + 编排（选中 / 双击 / 四个按钮）
##   · `new_user_dialog.tscn` / `new_user_dialog.gd` —— 新建 / 改名输入页（原版 `NewUserDialog`）
##   · `confirm_delete_user_dialog.tscn` / `confirm_delete_user_dialog.gd` —— 删除确认页
##
## 后两个在 `_ready()` 里预建成**兄弟节点**（`add_sibling()`）：本页 `visible = false` 时它们
## 照常显示，三页各带自己的全屏 blocker，谁显示谁挡鼠标；场景切换时随父节点一起销毁。
##
## 视觉边界：照搬原版 `LawnDialog` —— `dialog_*` 9-slice 石框 + `button_*` 石按钮。
## **节点、静态样式、行背景全部在 `.tscn` 里**（行背景是 6 个 `StyleBoxFlat` 子资源，
## 经下面的导出变量接进脚本）；本文件只做「选中用哪一套」「行文本填什么」。

## 面板关闭（用户点了取消 / 切换成功）
signal closed

## 原版双击判定：Godot 默认 0.5s，够手速慢的玩家用
const DOUBLE_CLICK_INTERVAL_MSEC := 500
const SCENE_NEW_USER := "res://src/menus/start_menu/new_user_dialog.tscn"
const SCENE_CONFIRM_DELETE := "res://src/menus/start_menu/confirm_delete_user_dialog.tscn"
const SFX_TAP := "res://pak/sounds/tap.ogg"
const SFX_BLEEP := "res://pak/sounds/bleep.ogg"

## 列表行背景（原版 `gUserListWidgetColors`）：六套 StyleBoxFlat 在 `user_dialog.tscn` 里定义，
## 未选中深蓝底 / 选中绿底，各带 hover / pressed 一档提亮
@export var row_style: StyleBox
@export var row_style_hover: StyleBox
@export var row_style_pressed: StyleBox
@export var row_style_selected: StyleBox
@export var row_style_selected_hover: StyleBox
@export var row_style_selected_pressed: StyleBox
## 行文字色（未选中米色 / 选中白），值与 `.tscn` 里的行模板一致
@export var row_text_color := Color(0.921569, 0.882353, 0.705882, 1.0)
@export var row_text_color_selected := Color(1.0, 1.0, 1.0, 1.0)

@onready var _title_label: Label = $Panel/Title
@onready var _rows: VBoxContainer = $Panel/ListView/ListFrame/Scroll/Rows
@onready var _list_error: Label = $Panel/ListView/ListError
@onready var _button_create: Button = $Panel/ListView/ListFrame/Scroll/Rows/CreateRow
@onready var _button_rename: PvzStoneButton = $Panel/ActionGrid/Rename
@onready var _button_delete: PvzStoneButton = $Panel/ActionGrid/Delete
@onready var _button_ok: PvzStoneButton = $Panel/ActionGrid/Ok
@onready var _button_cancel: PvzStoneButton = $Panel/ActionGrid/Cancel

var _selected_name := ""
var _last_clicked_name := ""
var _last_clicked_msec := 0
## 打开新建页之前有没有档：没有的话建完直接关面板（原版 `FinishUserDialog` 的走向）
var _had_current_before_create := false
var _new_user_dialog: NewUserDialog
var _confirm_dialog: ConfirmDeleteUserDialog
## 用户名 → 行按钮；`_row_order` 保证列表顺序不依赖 Dictionary 的键序
var _row_buttons: Dictionary = {}
var _row_order: Array[String] = []


func _ready() -> void:
	visible = false
	_style_row(_button_create, false)
	_button_create.pressed.connect(_on_create_pressed)
	_button_rename.pressed.connect(_on_rename_pressed)
	_button_delete.pressed.connect(_on_delete_pressed)
	_button_ok.pressed.connect(_confirm_switch)
	_button_cancel.pressed.connect(_on_cancel_pressed)
	for button: BaseButton in [_button_create, _button_rename, _button_delete, _button_ok, _button_cancel]:
		button.mouse_entered.connect(_play_sfx.bind(SFX_BLEEP))
		button.pressed.connect(_play_sfx.bind(SFX_TAP))
	_build_sibling_dialogs()


#region 对外入口
## 打开用户列表，默认选中当前用户
func open_list() -> void:
	visible = true
	_title_label.text = "你是谁？"
	_open_list(UserManager.get_current_user_name())


## 打开「建立新用户」。首次启动没有任何用户时由主菜单直接调这个
func open_create() -> void:
	_had_current_before_create = UserManager.get_current_profile() != null
	_open_new_user(false, "")


func close() -> void:
	visible = false
	_list_error.visible = false
	closed.emit()
#endregion


#region 输入
func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed(&"ui_cancel"):
		_on_cancel_pressed()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed(&"ui_accept"):
		_confirm_switch()
		get_viewport().set_input_as_handled()
#endregion


#region 列表页
func _open_list(preferred_name: String) -> void:
	_title_label.text = "你是谁？"
	_rebuild_rows()
	_last_clicked_name = ""

	var target := preferred_name
	if target.is_empty() or not _row_buttons.has(target):
		target = UserManager.get_current_user_name()
	if target.is_empty() or not _row_buttons.has(target):
		target = _row_order[0] if not _row_order.is_empty() else ""
	_select_name(target)
	_list_error.visible = false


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
	_open_new_user(true, _selected_name)


func _on_delete_pressed() -> void:
	if _selected_name.is_empty():
		_show_list_error("请选择一个用户")
		return
	if _confirm_dialog == null:
		Log.error("用户面板：删除确认页尚未就绪")
		return
	visible = false
	_confirm_dialog.open(_selected_name)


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
	## 原版没有当前用户时点取消会弹创建提示；这里直接转去创建页
	if UserManager.get_current_profile() == null:
		open_create()
		return
	close()
#endregion


#region 另两页的开关与回传
## 预建另两页：放在本节点的父节点下（兄弟），本页隐藏时它们不受 `visible` 牵连
func _build_sibling_dialogs() -> void:
	if get_parent() == null:
		Log.error("用户面板：需挂进场景树后再用（另两页要作为兄弟节点摆放）")
		return

	_new_user_dialog = AssetRegistry.instantiate(SCENE_NEW_USER) as NewUserDialog
	if _new_user_dialog == null:
		Log.error("用户面板：新建用户页加载失败（%s）" % SCENE_NEW_USER)
	else:
		_new_user_dialog.name = "NewUserDialog"
		add_sibling(_new_user_dialog)
		_new_user_dialog.created.connect(_on_user_created)
		_new_user_dialog.user_renamed.connect(_on_user_renamed)
		_new_user_dialog.canceled.connect(_on_new_user_canceled)

	_confirm_dialog = AssetRegistry.instantiate(SCENE_CONFIRM_DELETE) as ConfirmDeleteUserDialog
	if _confirm_dialog == null:
		Log.error("用户面板：删除确认页加载失败（%s）" % SCENE_CONFIRM_DELETE)
	else:
		_confirm_dialog.name = "ConfirmDeleteUserDialog"
		add_sibling(_confirm_dialog)
		_confirm_dialog.confirmed.connect(_on_user_deleted)
		_confirm_dialog.canceled.connect(_on_delete_canceled)


func _open_new_user(is_rename: bool, old_name: String) -> void:
	if _new_user_dialog == null:
		Log.error("用户面板：新建用户页尚未就绪")
		return
	visible = false
	if is_rename:
		_new_user_dialog.open_rename(old_name)
	else:
		_new_user_dialog.open_create()


func _on_user_created(user_name: String) -> void:
	visible = true
	if _had_current_before_create:
		_open_list(user_name)
	else:
		close()


func _on_user_renamed(_old_name: String, new_name: String) -> void:
	visible = true
	_open_list(new_name)


func _on_new_user_canceled() -> void:
	visible = true
	_open_list(_selected_name)


## 删除成功：回到列表并选中上一行；删光之后只能先建一个（原版 `FinishConfirmDeleteUserDialog`）
func _on_user_deleted(deleted_name: String) -> void:
	visible = true
	if UserManager.get_current_profile() == null:
		open_create()
		return
	_open_list(_previous_name(deleted_name))


func _on_delete_canceled(error: String) -> void:
	visible = true
	_open_list(_selected_name)
	if not error.is_empty():
		_show_list_error(error)


## 删除后选中上一行（原版 FinishDeleteUser 的 aSelIdx--），第一行则回到第一行
func _previous_name(user_name: String) -> String:
	var index := _row_order.find(user_name)
	return _row_order[index - 1] if index > 0 else ""
#endregion


#region 动态行
## 原版 `StringLessNoCase` 的排序口径
func _name_less(a: String, b: String) -> bool:
	return a.to_lower() < b.to_lower()


## 动态用户行：尺寸 / 对齐 / 字体 / focus 样式全从 `.tscn` 里那行「建立一位新用户」复刻，
## 只有文本是按用户名填的
func _make_row_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = _button_create.focus_mode
	button.alignment = _button_create.alignment
	button.custom_minimum_size = _button_create.custom_minimum_size
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var face := _button_create.get_theme_font("font")
	if face != null:
		button.add_theme_font_override("font", face)
	button.add_theme_font_size_override("font_size", _button_create.get_theme_font_size("font_size"))
	var focus_style := _button_create.get_theme_stylebox("focus")
	if focus_style != null:
		button.add_theme_stylebox_override("focus", focus_style.duplicate())
	button.mouse_entered.connect(_play_sfx.bind(SFX_BLEEP))
	button.pressed.connect(_play_sfx.bind(SFX_TAP))
	_style_row(button, false)
	return button


## 换一套行背景：6 个 StyleBoxFlat 都在 `.tscn` 里，这里只挑「选中 / 未选中」
func _style_row(button: Button, selected: bool) -> void:
	button.add_theme_stylebox_override("normal", row_style_selected if selected else row_style)
	button.add_theme_stylebox_override("hover", row_style_selected_hover if selected else row_style_hover)
	button.add_theme_stylebox_override("pressed", row_style_selected_pressed if selected else row_style_pressed)
	var text_color := row_text_color_selected if selected else row_text_color
	for key: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(key, text_color)


func _play_sfx(path: String) -> void:
	var stream := AssetRegistry.get_audio(path)
	if stream != null:
		SoundManager.play_sfx_with_pool(stream)
#endregion
