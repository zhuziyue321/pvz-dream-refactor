class_name NewUserDialog
extends Control
## 新建 / 改名输入页（原版 `Lawn/Widget/NewUserDialog.cpp`）
##
## 新建与改名共用一个场景：原版就是同一个 `NewUserDialog`（改名时 `SetName()` 预填旧名字），
## 标题与提示行换字，提交时按 `_mode` 走 `UserManager.add_user()` / `rename_user()`。
##
## 校验（空名 / 重名 / 超长）由 `UserManager` 判，错误原样显示在输入框下方；
## 提交成功先收起自己再发信号，让调用方（`UserDialog`）回到列表时不会闪一帧输入页。
##
## 视觉：节点与静态样式全在 `new_user_dialog.tscn`（原版石框 413x344 + 石按钮），
## 本文件只管状态与校验；不用 `UiStyle`（那套是 `MessageBox` / 设置面板的）。

## 建好了一个用户（参数是落库后的实际名字）
signal created(user_name: String)
## 改名成功（旧名 → 新名）。不能叫 `renamed`：`Node` 自 4.x 起自带同名信号
signal user_renamed(old_name: String, new_name: String)
## 玩家取消（没有当前档时不会发：那时取消按钮隐藏、ESC 只提示）
signal canceled

enum Mode { CREATE, RENAME }

## 原版输入框正文色 / 选中态照 `gLawnEditWidgetColors`（颜色本体写在 .tscn 的 theme_override）
const SFX_TAP := "res://pak/sounds/tap.ogg"
const SFX_BLEEP := "res://pak/sounds/bleep.ogg"

var _mode: Mode = Mode.CREATE
var _old_name := ""

@onready var _title: Label = $Panel/Title
@onready var _prompt: Label = $Panel/Prompt
@onready var _name_edit: LineEdit = $Panel/NameEdit
@onready var _error: Label = $Panel/Error
@onready var _ok: PvzStoneButton = $Panel/Ok
@onready var _cancel: PvzStoneButton = $Panel/Cancel


func _ready() -> void:
	visible = false
	_name_edit.max_length = UserManager.MAX_NAME_LENGTH
	_ok.pressed.connect(_submit)
	_cancel.pressed.connect(_on_cancel)
	_name_edit.text_changed.connect(_on_text_changed)
	_name_edit.text_submitted.connect(_on_text_submitted)
	for button: PvzStoneButton in [_ok, _cancel]:
		button.mouse_entered.connect(_play_sfx.bind(SFX_BLEEP))
		button.pressed.connect(_play_sfx.bind(SFX_TAP))


#region 对外入口
func open_create() -> void:
	_mode = Mode.CREATE
	_old_name = ""
	visible = true
	_title.text = "建立新用户"
	_prompt.text = "请输入你的名字："
	_error.visible = false
	_name_edit.text = ""
	## 没有当前用户时不允许取消（原版会再弹「请输入名字」，这里直接不给退路）
	var has_current := UserManager.get_current_profile() != null
	_cancel.visible = has_current
	_layout_buttons(not has_current)
	_name_edit.call_deferred("grab_focus")


## 原版 `LawnDialog` 的按钮摆法：两个按钮时左 31 / 右 207、宽 163；只剩「好」时居中
func _layout_buttons(single: bool) -> void:
	var width := _ok.custom_minimum_size.x
	_ok.offset_left = 125.0 if single else 31.0
	_ok.offset_right = _ok.offset_left + width


func open_rename(user_name: String) -> void:
	_mode = Mode.RENAME
	_old_name = user_name
	visible = true
	_title.text = "重命名用户"
	_prompt.text = "请输入新的名字："
	_error.visible = false
	_name_edit.text = user_name
	_cancel.visible = true
	_layout_buttons(false)
	_name_edit.grab_focus()
	_name_edit.caret_column = user_name.length()
#endregion


func _input(event: InputEvent) -> void:
	if not visible:
		return
	## 回车在这里统一收口：`_input` 早于 GUI，标记已处理就不会再触发 LineEdit 的
	## `text_submitted`，避免提交两次。
	if event.is_action_pressed(&"ui_cancel"):
		_on_cancel()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"ui_accept"):
		_submit()
		get_viewport().set_input_as_handled()


#region 提交
func _submit() -> void:
	var entered := UserManager.normalize_name(_name_edit.text)
	if _mode == Mode.CREATE:
		var error := UserManager.add_user(entered)
		if not error.is_empty():
			_show_error(error)
			return
		_finish()
		created.emit(_canonical_name(entered))
		return

	var error := UserManager.rename_user(_old_name, entered)
	if not error.is_empty():
		_show_error(error)
		return
	var new_name := _canonical_name(entered)
	_finish()
	user_renamed.emit(_old_name, new_name)


## 用户名的实际大小写（输入大小写不一致时，列表键要对得上）
func _canonical_name(user_name: String) -> String:
	var profile := UserManager.get_profile(user_name)
	return profile.name if profile != null else user_name


func _on_cancel() -> void:
	## 首次启动没有档：原版会再弹一次，这里留在输入页并说明原因
	if UserManager.get_current_profile() == null:
		_show_error("请先创建一个用户")
		return
	_finish()
	canceled.emit()


func _on_text_changed(_text: String) -> void:
	_error.visible = false


func _on_text_submitted(_text: String) -> void:
	_submit()


func _show_error(text: String) -> void:
	_error.text = text
	_error.visible = true


func _finish() -> void:
	visible = false
	_error.visible = false
#endregion


func _play_sfx(path: String) -> void:
	var stream := AssetRegistry.get_audio(path)
	if stream != null:
		SoundManager.play_sfx_with_pool(stream)
