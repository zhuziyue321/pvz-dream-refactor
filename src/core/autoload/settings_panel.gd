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
##   · 模组 —— 走 `register_page()` 挂自己的页签（`unregister_page()` 摘）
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


#region 页签注册（模组用）
## 给设置面板加一个页签 + 一页，返回是否成功
##
## 模组在自己的 `on_load()` 里调；`key` 全局唯一（建议 `<模组id>:<用途>`），
## 重复注册只告警不覆盖。`builder` 收到 `SettingsPage`，用它的 `add_*` 拼内容；
## 不传就是一个空页（内容以后再补）。
func register_page(key: StringName, tab_title: String, builder: Callable = Callable()) -> bool:
	if screen == null:
		Log.error("设置面板：界面尚未就绪，无法注册页签「%s」" % tab_title)
		return false
	return screen.add_page(key, tab_title, builder)


## 摘掉模组注册的页签（模组 `on_unload()` 里调；核心页签不能用这个摘）
func unregister_page(key: StringName) -> bool:
	if screen == null:
		return false
	if not screen.remove_page(key):
		Log.warn("设置面板：页签 key「%s」不存在，无法移除" % key)
		return false
	return true
#endregion
