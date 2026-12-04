extends CanvasLayer
class_name SettingsPanelClass
## 设置面板（autoload: SettingsPanel）
##
## 为什么是 autoload 而不是场景：`GlobalUtils.change_scene()` 会把 `current_scene` 整棵换掉，
## 挂在场景里的面板会随之销毁；做成常驻层才能在任何界面 Ctrl+M 呼出、关掉后回到原状态。
##
## 分工：
##   · 本文件 —— 生命周期、层号、输入拦截（开关 / 面板开着时吃掉按键）
##   · `SettingsScreen` —— 界面壳（样式、页签、页路由）
##   · `KeyBindings` —— 快捷键数据（默认值 / 改绑 / 存档）
##
## 输入拦截的两个要点：
##   1. 开关走 `_input`（早于下层的 `_unhandled_input`），否则标题画面「任意按键进主菜单」
##      会抢在面板前面把场景切走；
##   2. 面板打开时把按键全部吃掉，避免穿透 —— 鼠标靠 `SettingsScreen` 铺满全屏的
##      `MOUSE_FILTER_STOP` 拦截。

## 画布层号：盖在所有场景与弹窗之上
const LAYER := 128

var screen: SettingsScreen


func _ready() -> void:
	layer = LAYER
	## 以后进关卡暂停时（`get_tree().paused`）面板和它的输入仍然可用
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process_input(true)
	screen = SettingsScreen.new()
	screen.name = "SettingsScreen"
	screen.visible = false
	add_child(screen)
	Log.info("设置面板：已就绪（%s 呼出）" % KeyBindings.action_text(KeyBindings.ACTION_TOGGLE_SETTINGS))


func _input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if key.echo or not key.pressed:
		return
	## 正在等玩家按新键：按键归 `KeyBindingRow`，这里不插手
	if screen.is_capturing():
		return
	if key.is_action_pressed(KeyBindings.ACTION_TOGGLE_SETTINGS):
		toggle()
		get_viewport().set_input_as_handled()
		return
	## 面板开着时吃掉其它按键，免得穿透到下层界面
	if screen.visible:
		get_viewport().set_input_as_handled()


#region 开关
func toggle() -> void:
	if screen.visible:
		close()
	else:
		open()


func open() -> void:
	screen.open()
	Log.info("设置面板：打开（%s 关闭）" % KeyBindings.action_text(KeyBindings.ACTION_TOGGLE_SETTINGS))


func close() -> void:
	if not screen.visible:
		return
	screen.close()
	Log.info("设置面板：关闭")


func is_open() -> bool:
	return screen.visible
#endregion
