extends Control
## 商店（原版 `StoreScreen`，实现见 `Lawn/Widget/StoreScreen.cpp`）
##
## **框架版**：背景、翻页、返回、页码都按原版摆好，商品格子的位置也照
## `STORESCREEN_ITEMOFFSET_*` 预留，但商品数据（价格 / 已购 / 解锁）依赖尚未移植的
## `PlayerInfo::mPurchases` 与金币系统，所以这一版只做空列表 + 提示。
## 后续接数据时只要在 `_refresh_page()` 里往 `_slots` 里塞图标即可。
##
## 坐标照 C++：
##   · 背景 `Store_Background.jpg`（800x600）
##   · 「主菜单」按钮 `(366,512)`（`Store_MainMenuButton.png` 138x80）
##   · 上一页 `(252,402)`（96x75）、下一页 `(596,402)`（136x83）
##   · 商品 8 格：第 0~3 格 `(422 + 66*i, 206)`；第 4~7 格 `(372 + 66*(i-4), 310)`

const START_MENU_SCENE := "res://src/menus/start_menu/start_menu.tscn"

const SFX_TAP := "res://pak/sounds/tap.ogg"
const SFX_GRAVEBUTTON := "res://pak/sounds/gravebutton.ogg"
const SFX_BLEEP := "res://pak/sounds/bleep.ogg"

## 原版 `NUM_STORE_PAGES`（升级 / 植物 / 花园 1 / 花园 2）
const PAGE_COUNT := 4
const PAGE_NAMES: Array[String] = ["卡槽与道具", "植物升级", "花园道具", "花园与树"]

## 商品格：前 4 格一排在上，后 4 格一排在下
const SLOT_SIZE := Vector2(66.0, 66.0)
const SLOT_ROW1_ORIGIN := Vector2(422.0, 206.0)
const SLOT_ROW2_ORIGIN := Vector2(372.0, 310.0)
const SLOT_STEP := 66.0

@onready var _page_label: Label = $Stage/PageLabel
@onready var _slots: Control = $Stage/Slots
@onready var _prev_button: TextureButton = $Stage/PrevButton
@onready var _next_button: TextureButton = $Stage/NextButton
@onready var _back_button: TextureButton = $Stage/BackButton

## 当前页（0 ~ PAGE_COUNT-1，原版 `StorePages`）
var _page := 0


func _ready() -> void:
	_prev_button.pressed.connect(_on_prev_pressed)
	_next_button.pressed.connect(_on_next_pressed)
	_back_button.pressed.connect(_on_back_pressed)
	for button: TextureButton in [_prev_button, _next_button, _back_button]:
		button.mouse_entered.connect(_play_sfx.bind(SFX_BLEEP))
	_refresh_page()
	Log.info("商店：框架界面（商品数据未移植）")


#region 翻页
func _refresh_page() -> void:
	_page_label.text = "%s　%d / %d" % [PAGE_NAMES[_page], _page + 1, PAGE_COUNT]
	_prev_button.disabled = _page <= 0
	_next_button.disabled = _page >= PAGE_COUNT - 1
	for child: Node in _slots.get_children():
		child.queue_free()
	## 商品格子：数据接进来之前只留空槽（原版 `GetStorePosition` 的坐标）
	for i: int in 8:
		var slot := ColorRect.new()
		slot.size = SLOT_SIZE
		if i < 4:
			slot.position = SLOT_ROW1_ORIGIN + Vector2(SLOT_STEP * float(i), 0.0)
		else:
			slot.position = SLOT_ROW2_ORIGIN + Vector2(SLOT_STEP * float(i - 4), 0.0)
		slot.color = Color(0.0, 0.0, 0.0, 0.12)
		_slots.add_child(slot)


func _on_prev_pressed() -> void:
	if _page <= 0:
		return
	_play_sfx(SFX_TAP)
	_page -= 1
	_refresh_page()


func _on_next_pressed() -> void:
	if _page >= PAGE_COUNT - 1:
		return
	_play_sfx(SFX_TAP)
	_page += 1
	_refresh_page()
#endregion


func _on_back_pressed() -> void:
	_play_sfx(SFX_GRAVEBUTTON)
	GlobalUtils.change_scene(START_MENU_SCENE)


func _play_sfx(path: String) -> void:
	SoundManager.play_sfx_with_pool(AssetRegistry.get_audio(path))
