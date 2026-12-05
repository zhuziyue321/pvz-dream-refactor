extends Control
## 图鉴（原版 `AlmanacDialog`，实现见 `Lawn/Widget/AlmanacDialog.cpp`）
##
## **框架版**：整本书的骨架按原版摆好 —— 植物页 / 僵尸页两种底图、两个翻页签、
## 关闭与索引按钮 —— 但图鉴条目依赖尚未移植的 `Plant` / `Zombie` 定义，所以格子里是空的。
## 接数据时在 `_refresh_page()` 里按 `AlmanacDialog::DrawPlants` 的网格
## （`(296 + 96 * (i % 6), 106 + 116 * (i / 6))` 那一套）往里放种子包即可。
##
## 坐标照 C++：
##   · 底图整屏 `BOARD_WIDTH x BOARD_HEIGHT`，植物页 `Almanac_PlantBack.jpg`、
##     僵尸页 `Almanac_ZombieBack.jpg`
##   · 关闭 `(676,567)` 89x26、索引 `(32,567)` 164x26
##   · 「植物」`(130,345)` 156x42、「僵尸」`(487,345)` 210x48

const START_MENU_SCENE := "res://src/menus/start_menu/start_menu.tscn"

const PLANT_BACK := "res://pak/images/Almanac_PlantBack.jpg"
const ZOMBIE_BACK := "res://pak/images/Almanac_ZombieBack.jpg"

const SFX_TAP := "res://pak/sounds/tap.ogg"
const SFX_GRAVEBUTTON := "res://pak/sounds/gravebutton.ogg"
const SFX_BLEEP := "res://pak/sounds/bleep.ogg"

@onready var _back_texture: TextureRect = $Stage/Back
@onready var _hint: Label = $Stage/Hint
@onready var _close_button: TextureButton = $Stage/CloseButton
@onready var _index_button: TextureButton = $Stage/IndexButton
@onready var _plant_button: BaseButton = $Stage/PlantButton
@onready var _zombie_button: BaseButton = $Stage/ZombieButton

## 是否在看僵尸页（原版 `mPage == ALMANAC_PAGE_ZOMBIE`）
var _zombie_page := false
## 覆盖层模式：由战斗暂停菜单实例化时置 true，关闭只销毁自己、不切场景
## （原版图鉴是模态子对话框，关掉回到暂停菜单；独立进图鉴才回主菜单）
var overlay_mode := false


## 由宿主在 `add_child()` 前调用（战斗暂停菜单里的「查看图鉴」）
func set_overlay_mode(value: bool) -> void:
	overlay_mode = value


func _ready() -> void:
	_close_button.pressed.connect(_on_close_pressed)
	_index_button.pressed.connect(_on_index_pressed)
	_plant_button.pressed.connect(_show_page.bind(false))
	_zombie_button.pressed.connect(_show_page.bind(true))
	for button: BaseButton in [_close_button, _index_button, _plant_button, _zombie_button]:
		button.mouse_entered.connect(_play_sfx.bind(SFX_BLEEP))
	_show_page(false)
	Log.info("图鉴：框架界面（植物 / 僵尸数据未移植）")


## 覆盖层模式下 `Esc` 也能收起来（回到下面的暂停菜单）
func _unhandled_input(event: InputEvent) -> void:
	if overlay_mode and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_on_close_pressed()


func _show_page(zombie: bool) -> void:
	_zombie_page = zombie
	_back_texture.texture = AssetRegistry.get_texture(ZOMBIE_BACK if zombie else PLANT_BACK)
	_hint.text = "僵尸图鉴数据尚未移植" if zombie else "植物图鉴数据尚未移植"


func _on_index_pressed() -> void:
	_play_sfx(SFX_TAP)
	_hint.text = "索引页尚未移植"


func _on_close_pressed() -> void:
	_play_sfx(SFX_GRAVEBUTTON)
	if overlay_mode:
		queue_free()
		return
	GlobalUtils.change_scene(START_MENU_SCENE)


func _play_sfx(path: String) -> void:
	SoundManager.play_sfx_with_pool(AssetRegistry.get_audio(path))
