extends Control
class_name OptionsDialog
## 选项面板（原版 `NewOptionsDialog`，实现见 `Lawn/Widget/NewOptionsDialog.cpp`）
##
## 只在**主菜单**里用（原版 `theFromGameSelector = true` 那一支），所以：
##   · 没有「重新开始关卡」（没关卡可重开）
##   · 没有「查看图鉴」（主菜单里原版就把它藏了）
##   · 底部大按钮是「好的」而不是「返回游戏」
##   · 「主菜单」那一格原版在没通关冒险时也是隐藏的 —— 这里一律隐藏，
##     因为制作人员（`CreditScreen`）还没移植
##
## 尺寸 / 坐标照 C++：面板 423x498（`options_menuback_.png`），滑条 `(199,116)` /
## `(199,143)`，勾选框 `(283,175)` / `(284,206)`，菜单按钮列 `(107,241/284/327)`，
## 底部大按钮 `(30,381)`；`theFromGameSelector` 时滑条与勾选框分别再 +5/+10/+15/+20。
##
## 音量落 `SoundManager`（写 `user://settings.cfg` 的 `[audio]`），
## 全屏 / 垂直同步直接改 `DisplayServer`（与 Dream 一样不落盘，靠引擎默认值）。

const SFX_GRAVEBUTTON := "res://pak/sounds/gravebutton.ogg"
const SFX_BUTTONCLICK := "res://pak/sounds/buttonclick.ogg"

@onready var _music_slider: HSlider = $Panel/MusicSlider
@onready var _sfx_slider: HSlider = $Panel/SfxSlider
@onready var _vsync_check: TextureButton = $Panel/VsyncCheck
@onready var _fullscreen_check: TextureButton = $Panel/FullscreenCheck
@onready var _back_button: TextureButton = $Panel/BackButton
@onready var _almanac_button: BaseButton = $Panel/AlmanacButton
@onready var _restart_button: BaseButton = $Panel/RestartButton
@onready var _main_menu_button: BaseButton = $Panel/MainMenuButton


func _ready() -> void:
	_music_slider.value = SoundManager.get_music_volume()
	_sfx_slider.value = SoundManager.get_sfx_volume()
	_vsync_check.button_pressed = DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED
	_fullscreen_check.button_pressed = DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN

	_music_slider.value_changed.connect(_on_music_changed)
	_sfx_slider.value_changed.connect(_on_sfx_changed)
	_sfx_slider.drag_ended.connect(_on_sfx_drag_ended)
	_vsync_check.toggled.connect(_on_vsync_toggled)
	_fullscreen_check.toggled.connect(_on_fullscreen_toggled)
	_back_button.pressed.connect(_on_back_pressed)

	## 主菜单模式下这三格原版都不可用
	for button: BaseButton in [_almanac_button, _restart_button, _main_menu_button]:
		button.visible = false

	visible = false
	Log.info("选项面板：已就绪")


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()


#region 开关
func open() -> void:
	visible = true
	_music_slider.grab_focus()


func close() -> void:
	visible = false
#endregion


#region 交互
func _on_music_changed(value: float) -> void:
	SoundManager.set_music_volume(value)


func _on_sfx_changed(value: float) -> void:
	SoundManager.set_sfx_volume(value)


## 松开滑条时试听一声（原版只在非拖动状态下响）
func _on_sfx_drag_ended(value_changed: bool) -> void:
	if value_changed:
		_play_sfx(SFX_BUTTONCLICK)


func _on_vsync_toggled(pressed: bool) -> void:
	_play_sfx(SFX_BUTTONCLICK)
	DisplayServer.window_set_vsync_mode(
		DisplayServer.VSYNC_ENABLED if pressed else DisplayServer.VSYNC_DISABLED)


func _on_fullscreen_toggled(pressed: bool) -> void:
	_play_sfx(SFX_BUTTONCLICK)
	DisplayServer.window_set_mode(
		DisplayServer.WINDOW_MODE_FULLSCREEN if pressed else DisplayServer.WINDOW_MODE_WINDOWED)


func _on_back_pressed() -> void:
	_play_sfx(SFX_GRAVEBUTTON)
	close()


func _play_sfx(path: String) -> void:
	SoundManager.play_sfx_with_pool(AssetRegistry.get_audio(path))
#endregion
