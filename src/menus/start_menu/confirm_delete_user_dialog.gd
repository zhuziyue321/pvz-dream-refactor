class_name ConfirmDeleteUserDialog
extends Control
## 删除用户确认页（原版 `Lawn/Widget/UserDialog.cpp` 的 `ConfirmDeleteUserDialog`）
##
## 只做「是 / 否」：删除动作在这里调 `UserManager.delete_user()`，成功发 `confirmed`，
## 失败发 `canceled(错误)` 让列表页把原因显示在列表下方（原版删除失败也是回 `UserDialog` 报错）。
## 「删光之后只能先建一个」属于流程，归 `UserDialog` 管，这里不碰。
##
## 视觉：节点与静态样式全在 `confirm_delete_user_dialog.tscn`（同款石框 413x344）。

## 删除成功（参数是被删掉的名字）
signal confirmed(user_name: String)
## 玩家点了「否」，或删除被 `UserManager` 拒绝（[param error] 为空表示是主动取消）
signal canceled(error: String)

const SFX_TAP := "res://pak/sounds/tap.ogg"
const SFX_BLEEP := "res://pak/sounds/bleep.ogg"

var _user_name := ""

@onready var _prompt: Label = $Panel/Prompt
@onready var _yes: PvzStoneButton = $Panel/Yes
@onready var _no: PvzStoneButton = $Panel/No


func _ready() -> void:
	visible = false
	_yes.pressed.connect(_on_yes)
	_no.pressed.connect(_on_no)
	for button: PvzStoneButton in [_yes, _no]:
		button.mouse_entered.connect(_play_sfx.bind(SFX_BLEEP))
		button.pressed.connect(_play_sfx.bind(SFX_TAP))


func open(user_name: String) -> void:
	_user_name = user_name
	visible = true
	## 原版 `DoConfirmDeleteUserDialog`：This will permanently remove '%s' from the player roster!
	_prompt.text = "这会把「" + user_name + "」从玩家名册里永久删除！"


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed(&"ui_cancel"):
		_on_no()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"ui_accept"):
		_on_yes()
		get_viewport().set_input_as_handled()


func _on_yes() -> void:
	var error := UserManager.delete_user(_user_name)
	if not error.is_empty():
		visible = false
		canceled.emit(error)
		return
	visible = false
	confirmed.emit(_user_name)


func _on_no() -> void:
	visible = false
	canceled.emit("")


func _play_sfx(path: String) -> void:
	var stream := AssetRegistry.get_audio(path)
	if stream != null:
		SoundManager.play_sfx_with_pool(stream)
