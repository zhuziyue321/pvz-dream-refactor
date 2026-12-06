extends Node
class_name KeyBindingsClass
## 快捷键注册表 + 重绑定 + 存档（autoload: KeyBindings）
##
## 项目原本没有 `[input]` 段（全项目零 `InputMap` 动作），所有快捷键都由这里
## 在运行时注册成 InputMap 动作 —— 好处是重绑定不需要改 `project.godot`。
##
## 用法：
##   · 默认键：在 `_ready()` 里 `register_action()`，或让后续模块自己调（同 id 重复注册会被忽略）
##   · 判定：`event.is_action_pressed(KeyBindings.ACTION_TOGGLE_SETTINGS)` 或
##           `Input.is_action_just_pressed("...")`，动作名就是注册时的 id
##   · 重绑定：`set_binding(action, keycode, ctrl, shift, alt)`，会立刻写进 InputMap 并落盘
##   · 存档：`user://settings.cfg` 的 `[keybindings]` 段，一条动作一个 Dictionary
##
## 面板（autoload `SettingsPanel`）只负责展示与转交，真实数据在这里。

## 任一快捷键被改动（重绑定 / 恢复默认）后发出
signal binding_changed(action: StringName)

## 存档路径与段名
const SAVE_PATH := "user://settings.cfg"
const SECTION := "keybindings"

## 设置面板的开关动作 id（面板 `_input` 里判它）
const ACTION_TOGGLE_SETTINGS := &"settings.toggle"

## 战斗内动作 id（本工程新增：原版 `Board::KeyDown()` 只处理 RETURN / SPACE / ESCAPE）
const ACTION_SHOVEL := &"battle.shovel"
## 暂停（原版 `SPACE` / `RETURN` → `DoPauseDialog()`）
const ACTION_PAUSE := &"battle.pause"
## 游戏菜单（原版 `ESCAPE` → `DoNewOptions(false)`；本工程与暂停落到同一块面板）
const ACTION_MENU := &"battle.menu"
## 一键收集掉落物（阳光 / 钱币；不含需要亲手点开的战利品）——本工程扩展
const ACTION_COLLECT := &"battle.collect"
## 卡槽动作 id 前缀（`battle.slot.1` … `battle.slot.10`）
const ACTION_CARD_SLOT := &"battle.slot"
## 卡槽槽位数（键盘 1~9、0 一排正好 10 个）
const CARD_SLOT_COUNT := 10

## action → {keycode:int, ctrl:bool, shift:bool, alt:bool}
var _bindings: Dictionary = {}
## action → 默认值（恢复默认用）
var _defaults: Dictionary = {}
## action → 显示名
var _labels: Dictionary = {}
## 注册顺序（面板列表按它排）
var _order: Array[StringName] = []
## 存档里的覆盖值（action → binding），注册时才合并进来
var _saved: Dictionary = {}


func _ready() -> void:
	_saved = _read_saved()
	## 默认快捷键：Ctrl+M 开关设置面板
	register_action(ACTION_TOGGLE_SETTINGS, "打开 / 关闭设置面板", KEY_M, true)
	## 战斗快捷键：第 1~10 槽 = 数字 1~9、0；铲子 Q；暂停空格；游戏菜单 Esc
	for slot in range(1, CARD_SLOT_COUNT + 1):
		register_action(card_slot_action(slot), "卡槽 %d" % slot, _card_slot_keycode(slot))
	register_action(ACTION_SHOVEL, "拿起 / 放下铲子", KEY_Q)
	register_action(ACTION_PAUSE, "暂停 / 继续（战斗中）", KEY_SPACE)
	register_action(ACTION_MENU, "游戏菜单（战斗中）", KEY_ESCAPE)
	register_action(ACTION_COLLECT, "一键收集掉落物（战斗中）", KEY_A)


## 第 [param slot] 槽（1 起）的动作 id
static func card_slot_action(slot: int) -> StringName:
	return StringName("%s.%d" % [ACTION_CARD_SLOT, slot])


## 第 [param slot] 槽的默认键：1~9 槽是数字键 1~9，第 10 槽是 0（键盘上 1~0 连成一排）
static func _card_slot_keycode(slot: int) -> int:
	if slot < 1 or slot > CARD_SLOT_COUNT:
		return 0
	return KEY_0 if slot == CARD_SLOT_COUNT else KEY_1 + (slot - 1)


#region 注册与读取
## 注册一个快捷键动作（幂等：同 id 重复注册直接返回）
##
## [param label] 是面板列表里显示的名字；[param keycode] 用 `KEY_*` 常量。
## 存档里已有该动作的覆盖值时，覆盖值优先。
func register_action(action: StringName, label: String, keycode: int,
		ctrl: bool = false, shift: bool = false, alt: bool = false) -> void:
	if _bindings.has(action):
		Log.warn("KeyBindings：动作重复注册，已忽略：", action)
		return
	var fallback := _make_binding(keycode, ctrl, shift, alt)
	var stored: Variant = _saved.get(String(action))
	var binding := fallback.duplicate()
	if stored is Dictionary:
		binding = _merge_saved(stored, fallback)
	_defaults[action] = fallback
	_bindings[action] = binding
	_labels[action] = label
	_order.append(action)
	_apply_to_input_map(action)


## 所有已注册动作（注册顺序）
func get_actions() -> Array[StringName]:
	return _order.duplicate()


## 动作是否存在
func has_action(action: StringName) -> bool:
	return _bindings.has(action)


## 面板显示名
func get_label(action: StringName) -> String:
	return String(_labels.get(action, String(action)))


## 当前绑定（副本；空字典 = 未注册）
func get_binding(action: StringName) -> Dictionary:
	var binding: Variant = _bindings.get(action)
	if binding is Dictionary:
		return (binding as Dictionary).duplicate()
	return {}


## 默认绑定（副本；恢复默认用）
func get_default(action: StringName) -> Dictionary:
	var binding: Variant = _defaults.get(action)
	if binding is Dictionary:
		return (binding as Dictionary).duplicate()
	return {}


## 当前绑定的文字形式，如 "Ctrl + M"
func action_text(action: StringName) -> String:
	return binding_to_text(get_binding(action))


## 绑定 → 文字（面板按钮上显示）
func binding_to_text(binding: Dictionary) -> String:
	if binding.is_empty():
		return "未设置"
	var parts: Array[String] = []
	if bool(binding.get("ctrl", false)):
		parts.append("Ctrl")
	if bool(binding.get("shift", false)):
		parts.append("Shift")
	if bool(binding.get("alt", false)):
		parts.append("Alt")
	var keycode := int(binding.get("keycode", 0))
	parts.append(OS.get_keycode_string(keycode) if keycode != 0 else "未设置")
	return " + ".join(parts)
#endregion


#region 修改与重置
## 改绑一个动作：立即写进 InputMap、落盘、发 `binding_changed`
func set_binding(action: StringName, keycode: int,
		ctrl: bool = false, shift: bool = false, alt: bool = false) -> bool:
	if not _bindings.has(action):
		Log.warn("KeyBindings：未注册的动作，无法改键：", action)
		return false
	if keycode == 0:
		Log.warn("KeyBindings：按键无效（keycode=0），忽略：", action)
		return false
	_bindings[action] = _make_binding(keycode, ctrl, shift, alt)
	_apply_to_input_map(action)
	_save()
	binding_changed.emit(action)
	CoreEvents.emit(CoreEvents.KEY_BINDING_CHANGED, {
		"action": action,
		"binding": get_binding(action),
	})
	return true


## 单个动作恢复默认
func reset_action(action: StringName) -> bool:
	if not _bindings.has(action) or not _defaults.has(action):
		return false
	_bindings[action] = (_defaults[action] as Dictionary).duplicate()
	_apply_to_input_map(action)
	_save()
	binding_changed.emit(action)
	CoreEvents.emit(CoreEvents.KEY_BINDING_CHANGED, {
		"action": action,
		"binding": get_binding(action),
	})
	return true


## 全部恢复默认（逐个发 `binding_changed`）
func reset_all() -> void:
	for action: StringName in _order:
		if not _defaults.has(action):
			continue
		_bindings[action] = (_defaults[action] as Dictionary).duplicate()
		_apply_to_input_map(action)
		binding_changed.emit(action)
		CoreEvents.emit(CoreEvents.KEY_BINDING_CHANGED, {
			"action": action,
			"binding": get_binding(action),
		})
	_save()


## 与 [param action] 撞键的其它动作（没有冲突返回空 StringName）
func find_conflict(action: StringName) -> StringName:
	var binding := get_binding(action)
	if binding.is_empty():
		return &""
	for other: StringName in _order:
		if other == action:
			continue
		if get_binding(other) == binding:
			return other
	return &""
#endregion


#region 内部
func _make_binding(keycode: int, ctrl: bool, shift: bool, alt: bool) -> Dictionary:
	return {"keycode": keycode, "ctrl": ctrl, "shift": shift, "alt": alt}


## 存档值 → 绑定；缺字段 / 非法 keycode 时逐项回落到默认
func _merge_saved(stored: Dictionary, fallback: Dictionary) -> Dictionary:
	var keycode := int(stored.get("keycode", fallback["keycode"]))
	if keycode == 0:
		return fallback.duplicate()
	return _make_binding(keycode,
		bool(stored.get("ctrl", fallback["ctrl"])),
		bool(stored.get("shift", fallback["shift"])),
		bool(stored.get("alt", fallback["alt"])))


## 把绑定写进 InputMap：没动作就建，有就清空事件再挂一条
func _apply_to_input_map(action: StringName) -> void:
	var binding: Dictionary = _bindings.get(action, {})
	if binding.is_empty():
		return
	if InputMap.has_action(action):
		InputMap.action_erase_events(action)
	else:
		InputMap.add_action(action)
	var event := InputEventKey.new()
	## keycode 与 physical_keycode 一起给：非 QWERTY 布局下物理键位也能命中
	event.keycode = int(binding["keycode"])
	event.physical_keycode = int(binding["keycode"])
	event.ctrl_pressed = bool(binding["ctrl"])
	event.shift_pressed = bool(binding["shift"])
	event.alt_pressed = bool(binding["alt"])
	InputMap.action_add_event(action, event)


func _save() -> void:
	var cfg := ConfigFile.new()
	for action: StringName in _order:
		cfg.set_value(SECTION, String(action), _bindings[action])
	var err := cfg.save(SAVE_PATH)
	if err != OK:
		Log.warn("KeyBindings：写入 %s 失败(%d)" % [SAVE_PATH, err])


func _read_saved() -> Dictionary:
	var result: Dictionary = {}
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return result
	if not cfg.has_section(SECTION):
		return result
	for key: String in cfg.get_section_keys(SECTION):
		var value: Variant = cfg.get_value(SECTION, key)
		if value is Dictionary:
			result[key] = value
	return result
#endregion
