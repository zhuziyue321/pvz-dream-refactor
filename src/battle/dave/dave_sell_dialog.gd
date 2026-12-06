class_name DaveSellDialog
extends Control
## 戴夫推销卡槽时的「是 / 否」框（原版 `DoDialog(DIALOG_STORE_PURCHASE, ..., BUTTONS_YES_NO)`）
##
## 只负责问一句 + 收回「买 / 不买」；扣钱、扩容、台词分支都在
## `BattleScreen.play_dave_sell()`，这里不碰存档。
##
## 视觉：石框 + 石按钮全在 `dave_sell_dialog.tscn`（与用户面板同款 413x308 普通底）。

## 玩家作答（`true` = 买）
signal answered(accepted: bool)

const SFX_TAP := "res://pak/sounds/tap.ogg"
const SFX_BLEEP := "res://pak/sounds/bleep.ogg"

@onready var _title: Label = $Panel/Title
@onready var _prompt: Label = $Panel/Prompt
@onready var _yes: PvzStoneButton = $Panel/Yes
@onready var _no: PvzStoneButton = $Panel/No


func _ready() -> void:
	visible = false
	_yes.pressed.connect(_answer.bind(true))
	_no.pressed.connect(_answer.bind(false))
	for button: PvzStoneButton in [_yes, _no]:
		button.mouse_entered.connect(_play_sfx.bind(SFX_BLEEP))
		button.pressed.connect(_play_sfx.bind(SFX_TAP))


## 打开：`next_slots` = 买完后的格数，`price_text` 已经带 `$` 与千分位
func open(next_slots: int, price_text: String) -> void:
	## 原版 `DoDialog` 的标题与正文：「买下这个物品？」+ `UPGRADE_DIALOG_BODY`
	_title.text = "买下这个物品？"
	_prompt.text = "升级到 %d 个卡片槽？\n价格：%s" % [next_slots, price_text]
	visible = true


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		_answer(false)
	elif event.is_action_pressed(&"ui_accept"):
		get_viewport().set_input_as_handled()
		_answer(true)


## 作答：先收面板，延后一帧再发信号
##
## 延后一帧是为了别让「回车确认」这同一下按键继续传下去、把戴夫刚接上的下一句
## 直接翻过去（`BattleCrazyDave._input` 也在听回车）。
func _answer(accepted: bool) -> void:
	if not visible:
		return
	visible = false
	_emit_answer.call_deferred(accepted)


func _emit_answer(accepted: bool) -> void:
	answered.emit(accepted)


func _play_sfx(path: String) -> void:
	var stream := AssetRegistry.get_audio(path)
	if stream != null:
		SoundManager.play_sfx_with_pool(stream)
