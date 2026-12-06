extends Control
class_name OptionsDialog
## 选项面板（原版 `NewOptionsDialog`，实现见 `Lawn/Widget/NewOptionsDialog.cpp`）
##
## 两种模式，对应原版构造参数 `theFromGameSelector`：
##   · **主菜单**（默认，`true`）：没有「重新开始关卡」/「查看图鉴」，
##     底部大按钮是「好的」；「主菜单」那一格原版在没通关冒险时也隐藏 ——
##     这里一律隐藏，因为制作人员（`CreditScreen`）还没移植。
##   · **战斗中**（`setup_in_game()`，`false`）：多出「查看图鉴 / 重新开始关卡 / 主菜单」三格，
##     底部大按钮是「返回游戏」；三格只发信号，动作由宿主（`battle_screen`）执行。
##
## 尺寸 / 坐标照 C++：面板 423x498（`options_menuback_.png`），滑条 `(199,116)` /
## `(199,143)`，勾选框 `(283,175)` / `(284,206)`，菜单按钮列 `(107,241/284/327)`，
## 底部大按钮 `(30,381)`；`theFromGameSelector` 时滑条与勾选框分别再 +5/+10/+15/+20。
##
## 音量落 `SoundManager`（写 `user://settings.cfg` 的 `[audio]`），
## 全屏 / 垂直同步直接改 `DisplayServer`（与 Dream 一样不落盘，靠引擎默认值）。

## 面板关闭（「好的」/「返回游戏」/`Esc`）
signal closed
## 战斗中点了「查看图鉴」（宿主把图鉴当覆盖层叠上来）
signal almanac_requested
## 战斗中点了「重新开始关卡」
signal restart_requested
## 战斗中点了「主菜单」
signal main_menu_requested

const SFX_GRAVEBUTTON := "res://pak/sounds/gravebutton.ogg"
const SFX_BUTTONCLICK := "res://pak/sounds/buttonclick.ogg"
## 三格菜单按钮的落点（原版 `Resize()`，主菜单 / 战斗共用）
const MENU_BUTTON_Y: Array[float] = [241.0, 284.0, 327.0]

## 主菜单模式下的控件位置（原版 +5/+10/+15/+20 之后的值）
const MENU_MODE_SLIDER_Y: Array[float] = [121.0, 153.0]
const MENU_MODE_CHECK_Y: Array[float] = [190.0, 226.0]
const MENU_MODE_LABEL_Y: Array[float] = [118.0, 150.0, 192.0, 224.0]
## 战斗模式下的控件位置（偏移全部归零，即原版 `theFromGameSelector = false`）
const GAME_MODE_SLIDER_Y: Array[float] = [116.0, 143.0]
const GAME_MODE_CHECK_Y: Array[float] = [175.0, 206.0]
const GAME_MODE_LABEL_Y: Array[float] = [113.0, 140.0, 177.0, 204.0]

@onready var _music_slider: HSlider = $Panel/MusicSlider
@onready var _sfx_slider: HSlider = $Panel/SfxSlider
@onready var _vsync_check: TextureButton = $Panel/VsyncCheck
@onready var _fullscreen_check: TextureButton = $Panel/FullscreenCheck
@onready var _back_button: TextureButton = $Panel/BackButton
@onready var _back_label: Label = $Panel/BackButton/Label
@onready var _almanac_button: PvzStoneButton = $Panel/AlmanacButton
@onready var _restart_button: PvzStoneButton = $Panel/RestartButton
@onready var _main_menu_button: PvzStoneButton = $Panel/MainMenuButton
@onready var _labels: Array[Label] = [
	$Panel/MusicLabel, $Panel/SfxLabel, $Panel/VsyncLabel, $Panel/FullscreenLabel,
]

## 是否战斗中打开（原版 `theFromGameSelector = false`）
var _in_game := false
## 额外认的关闭动作（战斗里的「暂停 / 游戏菜单」由宿主写进来；默认空 = 只认 ui_cancel / ui_accept）
var close_actions: Array[StringName] = []


func _ready() -> void:
	_refresh_values()
	_connect_controls()
	_apply_mode()
	visible = false
	Log.info("选项面板：已就绪")


## 切成战斗中模式（必须在 `_ready()` 之前或 `_ready()` 之后都能生效）
func setup_in_game() -> void:
	_in_game = true
	if is_node_ready():
		_apply_mode()


func _connect_controls() -> void:
	_music_slider.value_changed.connect(_on_music_changed)
	_sfx_slider.value_changed.connect(_on_sfx_changed)
	_sfx_slider.drag_ended.connect(_on_sfx_drag_ended)
	_vsync_check.toggled.connect(_on_vsync_toggled)
	_fullscreen_check.toggled.connect(_on_fullscreen_toggled)
	_back_button.pressed.connect(_on_back_pressed)
	_almanac_button.pressed.connect(_on_almanac_pressed)
	_restart_button.pressed.connect(_on_restart_pressed)
	_main_menu_button.pressed.connect(_on_main_menu_pressed)


## 每次打开都重新读当前音量 / 显示状态（原版每次 `new` 一份对话框，值总是最新的）
func _refresh_values() -> void:
	if _music_slider == null:
		return
	_music_slider.set_value_no_signal(SoundManager.get_music_volume())
	_sfx_slider.set_value_no_signal(SoundManager.get_sfx_volume())
	_vsync_check.set_pressed_no_signal(
		DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED)
	_fullscreen_check.set_pressed_no_signal(
		DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN)


## 按模式摆控件 / 开关三格菜单按钮、换底部按钮文字（原版 `Resize()` + 构造里的分支）
func _apply_mode() -> void:
	var slider_y := GAME_MODE_SLIDER_Y if _in_game else MENU_MODE_SLIDER_Y
	var check_y := GAME_MODE_CHECK_Y if _in_game else MENU_MODE_CHECK_Y
	var label_y := GAME_MODE_LABEL_Y if _in_game else MENU_MODE_LABEL_Y
	_music_slider.position.y = slider_y[0]
	_sfx_slider.position.y = slider_y[1]
	_vsync_check.position.y = check_y[0]
	_fullscreen_check.position.y = check_y[1]
	for i in _labels.size():
		_labels[i].position.y = label_y[i]
	_almanac_button.position.y = MENU_BUTTON_Y[0]
	_restart_button.position.y = MENU_BUTTON_Y[1]
	_main_menu_button.position.y = MENU_BUTTON_Y[2]
	if _in_game:
		_back_label.text = "返回游戏"
		_main_menu_button.label_text = "主菜单"
		for button: BaseButton in [_almanac_button, _restart_button, _main_menu_button]:
			button.visible = true
	else:
		_back_label.text = "好的"
		for button: BaseButton in [_almanac_button, _restart_button, _main_menu_button]:
			button.visible = false


## 原版 `NewOptionsDialog::KeyDown()`：SPACE / RETURN / ESC 都等于按「返回游戏 / 好的」
##
## 另外认宿主给的 [member close_actions]：战斗里把「暂停 / 游戏菜单」的当前绑定写进来，
## 这样玩家把这两个键改掉之后，停了树暂停仍然能用新键关掉这块面板。
func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("ui_accept") \
			or _matches_close_action(event):
		close()
		get_viewport().set_input_as_handled()


func _matches_close_action(event: InputEvent) -> bool:
	for action: StringName in close_actions:
		if event.is_action_pressed(action):
			return true
	return false


#region 开关
func open() -> void:
	_refresh_values()
	visible = true
	_music_slider.grab_focus()


func close() -> void:
	if not visible:
		return
	visible = false
	closed.emit()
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


## 三格菜单按钮（只有战斗中模式可见）：原版直接动作，这里只发信号，由宿主执行
func _on_almanac_pressed() -> void:
	_play_sfx(SFX_GRAVEBUTTON)
	almanac_requested.emit()


func _on_restart_pressed() -> void:
	_play_sfx(SFX_GRAVEBUTTON)
	restart_requested.emit()


func _on_main_menu_pressed() -> void:
	_play_sfx(SFX_GRAVEBUTTON)
	main_menu_requested.emit()


func _play_sfx(path: String) -> void:
	SoundManager.play_sfx_with_pool(AssetRegistry.get_audio(path))
#endregion
