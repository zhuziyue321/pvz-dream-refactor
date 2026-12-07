class_name PvzConfirmDialog
extends Control
## 原版 `LawnDialog` 的两按钮确认框（`DIALOG_CONFIRM_RESTART` / `DIALOG_CONFIRM_BACK_TO_MAIN`）。
##
## 只做「是 / 否」：`open()` 换三行文字，点按钮发 `confirmed` / `canceled`，
## 具体动作由宿主接（战斗场景里分别是重开关卡 / 回主菜单）。
## 视觉：节点与静态样式全在 `pvz_confirm_dialog.tscn`（同款石框 413x344 + 石按钮）。
##
## 键盘照原版 `LawnDialog::KeyDown()`：`空格 / 回车 / Y` = 是，`Esc / N` = 否。
## 注意暂停中也要能点：场景根节点的 `process_mode` 是 ALWAYS，别改回继承。

## 点了「是」
signal confirmed
## 点了「否」/ 键盘取消
signal canceled

const SFX_HOVER := "res://pak/sounds/bleep.ogg"
const SFX_PRESS := "res://pak/sounds/gravebutton.ogg"

@onready var _title: Label = $Panel/Title
@onready var _body: Label = $Panel/Body
@onready var _yes: PvzStoneButton = $Panel/Yes
@onready var _no: PvzStoneButton = $Panel/No


func _ready() -> void:
	visible = false
	_yes.pressed.connect(_on_yes)
	_no.pressed.connect(_on_no)
	for button: PvzStoneButton in [_yes, _no]:
		button.mouse_entered.connect(_play_sfx.bind(SFX_HOVER))
		button.pressed.connect(_play_sfx.bind(SFX_PRESS))


## 打开并换文案；[param yes_text] / [param no_text] 传给两颗石按钮
func open(header: String, body: String, yes_text: String, no_text: String) -> void:
	_title.text = header
	_body.text = body
	_yes.label_text = yes_text
	_no.label_text = no_text
	visible = true


func close() -> void:
	visible = false


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed(&"ui_cancel"):
		_on_no()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed(&"ui_accept"):
		_on_yes()
		get_viewport().set_input_as_handled()
		return
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	match key.keycode:
		KEY_Y:
			_on_yes()
			get_viewport().set_input_as_handled()
		KEY_N:
			_on_no()
			get_viewport().set_input_as_handled()


func _on_yes() -> void:
	if not visible:
		return
	visible = false
	confirmed.emit()


func _on_no() -> void:
	if not visible:
		return
	visible = false
	canceled.emit()


func _play_sfx(path: String) -> void:
	var stream := AssetRegistry.get_audio(path)
	if stream != null:
		SoundManager.play_sfx_with_pool(stream)
