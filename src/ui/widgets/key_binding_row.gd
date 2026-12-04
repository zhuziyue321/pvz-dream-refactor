class_name KeyBindingRow
extends SettingsRow
## 快捷键设置行：名称 + 「当前按键」按钮 + 「恢复默认」按钮（`src/ui/widgets/` 的组件）
##
## 交互：点当前按键按钮进入捕获态（文字变「按下新按键…」），下一次按键即新绑定，
## Esc 取消；捕获期间所有按键都被这一行吞掉，不会触发面板开关或穿透到下层界面。
##
## 本组件不写数据，只发信号：
##   · `binding_changed(action, binding)` —— 由宿主转交给 `KeyBindings.set_binding()`
##   · `capture_state_changed(capturing)` —— 宿主据此决定要不要放行按键

signal binding_changed(action: StringName, binding: Dictionary)
signal capture_state_changed(capturing: bool)

const TEXT_CAPTURING := "按下新按键…"
const KEY_BUTTON_WIDTH := 132.0

## 这个行对应的动作 id（宿主按它回写）
var action: StringName

var _binding: Dictionary = {}
var _key_button: Button
var _reset_button: Button
var _capturing := false


## 注意：不能叫 `setup()` —— 子类重写父类方法必须签名一致，这里参数多一个 action
func setup_key(row_action: StringName, label_text: String, binding: Dictionary) -> void:
	action = row_action
	super.setup(label_text)
	_key_button = UiStyle.make_button("", KEY_BUTTON_WIDTH)
	_key_button.pressed.connect(_start_capture)
	add_control(_key_button)
	_reset_button = UiStyle.make_button("恢复默认")
	_reset_button.pressed.connect(_on_reset_pressed)
	add_control(_reset_button)
	set_binding(binding)


## 外部同步绑定（恢复默认 / 别人改了键之后）
func set_binding(binding: Dictionary) -> void:
	_binding = binding.duplicate()
	if _capturing:
		return
	_key_button.text = KeyBindings.binding_to_text(_binding)
	_key_button.add_theme_color_override("font_color", UiStyle.TEXT)


func is_capturing() -> bool:
	return _capturing


## 强制退出捕获态（面板关闭 / 切页签时调，否则下次打开还停在「按下新按键…」）
func cancel_capture() -> void:
	if not _capturing:
		return
	_capturing = false
	set_binding(_binding)
	capture_state_changed.emit(false)


#region 捕获
func _start_capture() -> void:
	if _capturing:
		return
	_capturing = true
	_key_button.text = TEXT_CAPTURING
	_key_button.add_theme_color_override("font_color", UiStyle.TEXT_CAPTURING)
	capture_state_changed.emit(true)


func _input(event: InputEvent) -> void:
	if not _capturing:
		return
	var key := event as InputEventKey
	if key == null or not key.pressed:
		return
	## 捕获期间吞掉按键：既不让它触发面板开关，也不让它穿透到下层界面
	get_viewport().set_input_as_handled()
	if key.echo:
		return
	var keycode := int(key.keycode)
	if keycode == 0:
		keycode = int(key.physical_keycode)
	if keycode == 0:
		return
	## 单按修饰键本身不算快捷键，继续等主键
	if keycode == KEY_CTRL or keycode == KEY_SHIFT or keycode == KEY_ALT or keycode == KEY_META:
		return
	if keycode == KEY_ESCAPE and not (key.ctrl_pressed or key.shift_pressed or key.alt_pressed):
		cancel_capture()
		return
	_capturing = false
	var binding := {
		"keycode": keycode,
		"ctrl": key.ctrl_pressed,
		"shift": key.shift_pressed,
		"alt": key.alt_pressed,
	}
	set_binding(binding)
	capture_state_changed.emit(false)
	binding_changed.emit(action, binding)
#endregion


func _on_reset_pressed() -> void:
	var fallback := KeyBindings.get_default(action)
	if fallback.is_empty():
		return
	cancel_capture()
	set_binding(fallback)
	binding_changed.emit(action, fallback)
