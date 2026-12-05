extends Control
## 禅境花园（原版是 `Board` 的 `GAMEMODE_ZEN_GARDEN`，没有独立界面类）
##
## **框架版**：进门看到温室背景 + 返回按钮 + 提示。花园玩法本身依赖尚未移植的
## `Board` / `Plant` / 商店道具，所以不建棋盘，只留场景与入口，后续把 `Board` 搬过来时
## 直接把本场景换成一个 `GAMEMODE_ZEN_GARDEN` 的关卡即可。
##
## 背景：原版温室用 `Background_Greenhouse.jpg`（800x600），蘑菇园用
## `Background_MushroomGarden.jpg`；这里默认温室。

const START_MENU_SCENE := "res://src/menus/start_menu/start_menu.tscn"
const GREENHOUSE_BG := "res://pak/images/Background_Greenhouse.jpg"

const SFX_GRAVEBUTTON := "res://pak/sounds/gravebutton.ogg"
const SFX_BLEEP := "res://pak/sounds/bleep.ogg"

@onready var _back_button: BaseButton = $Stage/BackButton


func _ready() -> void:
	_back_button.pressed.connect(_on_back_pressed)
	_back_button.mouse_entered.connect(_play_sfx.bind(SFX_BLEEP))
	Log.info("禅境花园：框架界面（棋盘玩法未移植）")


func _on_back_pressed() -> void:
	_play_sfx(SFX_GRAVEBUTTON)
	GlobalUtils.change_scene(START_MENU_SCENE)


func _play_sfx(path: String) -> void:
	SoundManager.play_sfx_with_pool(AssetRegistry.get_audio(path))
