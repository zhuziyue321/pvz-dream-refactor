class_name SettingsScreen
extends Control
## 设置面板的界面壳（由 autoload `SettingsPanel` 实例化并常驻）
##
## 样式：半透明黑底 + 白色边框 + 白字 + 圆角矩形（`UiStyle`）；
## 页签贴在面板**右侧**、由上到下竖排：核心页「设置」「快捷键」「模组」，模组注册的页接在后面
## （`SettingsPanel.register_page()` → `add_page()`，运行期追加，key 去重）。
## 面板左上角的标题就是**当前页页签的文字**（换页跟着换），不再固定写「设置」。
##
## 只做「壳 + 页路由」，内容全在 `SettingsPage` 里拼，组件见 `src/ui/widgets/`：
##   SettingsPage / SettingsSection / SettingsRow / SettingsTabButton / KeyBindingRow / ModsBrowser
##
## 尺寸按 1066x600 基准算：面板 760x470 居中偏左，右边留 132 给页签。
## 「屏幕比例」可以选到 4:3（视口 800x600），760 + 132 就顶出屏幕了，所以 `_update_layout()`
## 里的面板尺寸是**按视口收窄**的（16:9 下算出来仍是 760x470，画面不变）。

signal closed
signal capture_state_changed(capturing: bool)

## 面板主体尺寸（视口够大时用这个；4:3 视口偏窄，按 `_update_layout()` 缩）
const PANEL_SIZE := Vector2(760.0, 470.0)
## 页签列宽 / 页签之间的竖直间距
const TAB_WIDTH := 132.0
const TAB_GAP := 8.0
## 页签左边缘压进面板边框的像素（视觉上连成一体，不出现双线）
const TAB_OVERLAP := 2.0
## 面板贴边留的余量 / 收窄后的最小尺寸（再小控件就挤不下了）
const EDGE_MARGIN := 12.0
const MIN_PANEL_SIZE := Vector2(520.0, 320.0)
## 模态登记 id（`GlobalUtils.set_modal_overlay()`；战斗 / 主菜单只问「有没有模态」）
const MODAL_ID := &"settings_panel"

var _frame: Control
var _body: PanelContainer
var _tabs: VBoxContainer
var _page_holder: Control
var _pages: Array[SettingsPage] = []
## 与 `_pages` 一一对应的页签 key（核心页 `core.*`，模组页用自己命名空间）
var _page_keys: Array[StringName] = []
var _tab_buttons: Array[SettingsTabButton] = []
var _binding_rows: Array[KeyBindingRow] = []
## 快捷键页的行容器：模组会**在面板建好之后**才注册动作（模组在标题画面安装），
## 所以这一页每次打开都要按最新 `KeyBindings.get_actions()` 重铺一遍（见 `_refresh_key_rows()`）
var _key_rows: VBoxContainer = null
## 模组页内容（左侧列表 + 右侧详情）；打开面板时刷新一次
var _mods_browser: ModsBrowser = null
## 面板左上角标题：显示当前页页签的文字（`_select_page()` 里刷新）
var _title_label: Label = null
## 设置页的下拉框（打开面板时对齐当前比例）
var _display_option: OptionButton = null
var _active_page := 0
var _capturing_rows := 0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	## 铺满全屏并吃掉鼠标：面板开着时点不到下层的按钮 / 木牌
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_frame()
	_build_body()
	_build_tabs()
	_build_pages()
	resized.connect(_update_layout)
	_update_layout()
	visible = false


#region 开关
func open() -> void:
	_cancel_all_captures()
	visible = true
	## 登记成模态：下层界面（战斗 / 主菜单）据此不响应键鼠，不认识「设置面板」这个名字
	GlobalUtils.set_modal_overlay(MODAL_ID, true)
	## 模组可能刚摘掉页签，下标要夹回合法范围
	_select_page(clampi(_active_page, 0, _pages.size() - 1))
	## 模组列表顺着运行期走：每次打开重读一遍候选 / 启用状态
	if _mods_browser != null:
		_mods_browser.refresh()
	## 快捷键页同理：模组（聊天 / 指令等）在面板建好之后才注册动作
	_refresh_key_rows()
	## 画面比例可能被别的入口改过（现在只有本页，留着不吃亏）
	_sync_display_page()


func close() -> void:
	_cancel_all_captures()
	visible = false
	GlobalUtils.set_modal_overlay(MODAL_ID, false)
	closed.emit()


func is_capturing() -> bool:
	return _capturing_rows > 0
#endregion


#region 搭建
func _build_frame() -> void:
	_frame = Control.new()
	_frame.name = "Frame"
	## 只有子控件（面板 / 页签）吃鼠标，Frame 自己不吃
	_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_frame)


func _build_body() -> void:
	_body = PanelContainer.new()
	_body.name = "Body"
	_body.add_theme_stylebox_override("panel", UiStyle.panel_box())
	_frame.add_child(_body)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	_body.add_child(column)

	var header := HBoxContainer.new()
	column.add_child(header)
	## 标题 = 当前页页签的文字，进 `_select_page()` 时改
	_title_label = UiStyle.label("", UiStyle.FONT_SIZE_TITLE)
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title_label)
	var close_button := UiStyle.make_button("关闭")
	close_button.pressed.connect(_on_close_pressed)
	header.add_child(close_button)

	column.add_child(UiStyle.divider())

	_page_holder = Control.new()
	_page_holder.name = "PageHolder"
	_page_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_page_holder)


func _build_tabs() -> void:
	_tabs = VBoxContainer.new()
	_tabs.name = "Tabs"
	_tabs.add_theme_constant_override("separation", TAB_GAP)
	_tabs.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.add_child(_tabs)


func _build_pages() -> void:
	_build_display_page(_add_page("设置", &"core.display"))
	_build_key_page(_add_page("快捷键", &"core.key_bindings"))
	_build_mods_page(_add_page("模组", &"core.mods"))
	_select_page(0)


## 设置页：屏幕比例 + 收集开关 + 操作提示（改动立即生效并落盘）
##
## 不写说明文字、不套页面标题 —— 标题在面板左上角（= 页签文字）。
## 只转交 `DisplaySettings` / `GameplaySettings`，真数据 / 落盘都在那两个 autoload 里。
func _build_display_page(page: SettingsPage) -> void:
	var row := page.add_row("屏幕比例")
	_display_option = UiStyle.make_option_button(DisplaySettings.get_options())
	_display_option.select(DisplaySettings.get_ratio_index())
	_display_option.item_selected.connect(_on_ratio_selected)
	row.add_control(_display_option)

	var collect := page.add_section("收集")
	collect.add_content(_setting_toggle("滑动收集掉落物", GameplaySettings.is_slide_collect(),
		Callable(GameplaySettings, "set_slide_collect")))
	collect.add_content(_setting_toggle("自动收集阳光", GameplaySettings.is_auto_collect_sun(),
		Callable(GameplaySettings, "set_auto_collect_sun")))
	collect.add_content(_setting_toggle("自动收集钱币", GameplaySettings.is_auto_collect_coin(),
		Callable(GameplaySettings, "set_auto_collect_coin")))

	var operation := page.add_section("操作")
	operation.add_content(_setting_toggle("操作提示", GameplaySettings.is_operation_hint(),
		Callable(GameplaySettings, "set_operation_hint")))
	## 快捷键开关：关掉后对应按键不响应；键位本身仍在「快捷键」页改
	operation.add_content(_setting_toggle("允许使用卡槽快捷键", GameplaySettings.is_hotkey_card_slots(),
		Callable(GameplaySettings, "set_hotkey_card_slots")))
	operation.add_content(_setting_toggle("允许使用铲子快捷键", GameplaySettings.is_hotkey_shovel(),
		Callable(GameplaySettings, "set_hotkey_shovel")))
	operation.add_content(_setting_toggle("一键收集掉落物", GameplaySettings.is_hotkey_collect(),
		Callable(GameplaySettings, "set_hotkey_collect")))

	var battle_show := page.add_section("战斗显示")
	battle_show.add_content(_setting_toggle("显示僵尸受伤", GameplaySettings.is_show_damage(),
		Callable(GameplaySettings, "set_show_damage")))

	var debug_show := page.add_section("调试显示")
	debug_show.add_content(_setting_toggle("显示植物血量", GameplaySettings.is_show_plant_health(),
		Callable(GameplaySettings, "set_show_plant_health")))
	debug_show.add_content(_setting_toggle("显示僵尸血量", GameplaySettings.is_show_zombie_health(),
		Callable(GameplaySettings, "set_show_zombie_health")))
	debug_show.add_content(_setting_toggle("显示植物碰撞箱", GameplaySettings.is_show_plant_box(),
		Callable(GameplaySettings, "set_show_plant_box")))
	debug_show.add_content(_setting_toggle("显示僵尸碰撞箱", GameplaySettings.is_show_zombie_box(),
		Callable(GameplaySettings, "set_show_zombie_box")))


## 一行「名称 + 勾选框」，勾选结果交给 [param setter]（`GameplaySettings` 的 setter）
func _setting_toggle(label_text: String, value: bool, setter: Callable) -> SettingsRow:
	var row := SettingsRow.new()
	row.setup(label_text)
	var check := UiStyle.make_check_box("")
	check.button_pressed = value
	check.toggled.connect(func(pressed: bool) -> void: setter.call(pressed))
	row.add_control(check)
	return row


## 模组页：左侧列表 + 右侧详情（`ModsBrowser`），开关只写配置、重启后生效
func _build_mods_page(page: SettingsPage) -> void:
	var browser := ModsBrowser.new()
	browser.name = "ModsBrowser"
	browser.setup()
	page.set_body(browser)
	browser.enabled_changed.connect(_on_mod_enabled_changed)
	_mods_browser = browser


func _build_key_page(page: SettingsPage) -> void:
	var section := page.add_section("快捷键")
	## 行不直接挂在 section 下：打开面板时要整批重铺（模组后注册的动作也要露出来）
	_key_rows = VBoxContainer.new()
	_key_rows.name = "KeyRows"
	_key_rows.add_theme_constant_override("separation", 6)
	section.add_content(_key_rows)
	_refresh_key_rows()

	var reset_all := UiStyle.make_button("全部恢复默认")
	reset_all.pressed.connect(_on_reset_all_pressed)
	page.add_footer_node(reset_all)


## 按当前 `KeyBindings.get_actions()` 重铺快捷键行（打开面板时调；动作可能比面板晚注册）
##
## 收藏 / 全部恢复默认这类按钮不在这里重建 —— 它们挂在页脚上，和行无关。
func _refresh_key_rows() -> void:
	if _key_rows == null:
		return
	_cancel_all_captures()
	for child in _key_rows.get_children():
		_key_rows.remove_child(child)
		child.queue_free()
	_binding_rows.clear()
	var actions := KeyBindings.get_actions()
	if actions.is_empty():
		_key_rows.add_child(UiStyle.label("暂无可用快捷键", UiStyle.FONT_SIZE, UiStyle.TEXT_MUTED))
		return
	for action: StringName in actions:
		var row := KeyBindingRow.new()
		row.setup_key(action, KeyBindings.get_label(action), KeyBindings.get_binding(action))
		row.binding_changed.connect(_on_binding_changed)
		row.capture_state_changed.connect(_on_capture_state_changed)
		_key_rows.add_child(row)
		_binding_rows.append(row)


## 加一个页面 + 一个页签，返回页面本体；`key` 用于去重与卸载
func _add_page(tab_title: String, key: StringName) -> SettingsPage:
	var page := SettingsPage.new()
	page.setup()
	_page_holder.add_child(page)
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pages.append(page)
	_page_keys.append(key)

	var button := SettingsTabButton.new()
	button.setup(tab_title)
	## 绑 key 而不是下标：摘页签时下标会挪，key 不会
	button.pressed.connect(_select_page_by_key.bind(key))
	_tabs.add_child(button)
	_tab_buttons.append(button)
	return page


#region 页签注册（模组用）
## 追加一个页签 + 一个空页，返回是否成功；`builder` 收到 `SettingsPage`，往里拼内容
##
## `key` 全局唯一（建议 `<模组id>:<用途>`）：重复注册只告警并返回 false，
## 卸载用同一个 key 调 `remove_page()`。`builder` 留空就是一个空页。
func add_page(key: StringName, tab_title: String, builder: Callable = Callable()) -> bool:
	if key == &"":
		Log.error("设置面板：页签 key 不能为空（页签「%s」）" % tab_title)
		return false
	if find_page(key) >= 0:
		Log.warn("设置面板：页签 key「%s」重复注册，忽略（页签「%s」）" % [key, tab_title])
		return false
	var page := _add_page(tab_title, key)
	if builder.is_valid():
		builder.call(page)
	Log.info("设置面板：新增页签「%s」（key=%s）" % [tab_title, key])
	return true


## 按 key 摘掉页签与页面；摘的是当前页时回落到首页
func remove_page(key: StringName) -> bool:
	var index := find_page(key)
	if index < 0:
		return false
	var tab_title := _tab_buttons[index].text
	var was_active := _active_page == index
	var page := _pages[index]
	var button := _tab_buttons[index]
	_pages.remove_at(index)
	_page_keys.remove_at(index)
	_tab_buttons.remove_at(index)
	page.queue_free()
	button.queue_free()
	## 下标挪了：活动页跟着左移，被摘掉就回首页
	if _active_page > index:
		_active_page -= 1
	elif was_active:
		_active_page = 0
	_select_page(_active_page)
	Log.info("设置面板：移除页签「%s」（key=%s）" % [tab_title, key])
	return true


## 页签 key 的下标；没有返回 -1
func find_page(key: StringName) -> int:
	return _page_keys.find(key)
#endregion


func _select_page(index: int) -> void:
	if index < 0 or index >= _pages.size():
		return
	_active_page = index
	_cancel_all_captures()
	for i in _pages.size():
		_pages[i].visible = i == index
	for i in _tab_buttons.size():
		_tab_buttons[i].set_active(i == index)
	## 标题跟着活动页走（文字取自页签，模组注册的页也一样）
	if _title_label != null and index < _tab_buttons.size():
		_title_label.text = _tab_buttons[index].text


func _select_page_by_key(key: StringName) -> void:
	_select_page(find_page(key))


## 居中摆放：面板在左、页签贴它右边；面板尺寸变了只动这里
##
## 面板尺寸按视口收窄：4:3 视口只有 800 宽，760 + 132 顶不住，得压到 644。
## 16:9（1066x600）下算出来仍是 760x470，画面与以前一致。
func _update_layout() -> void:
	if _frame == null:
		return
	var panel := Vector2(
		minf(PANEL_SIZE.x, maxf(size.x - TAB_WIDTH - EDGE_MARGIN * 2.0, MIN_PANEL_SIZE.x)),
		minf(PANEL_SIZE.y, maxf(size.y - EDGE_MARGIN * 2.0, MIN_PANEL_SIZE.y)))
	var total := Vector2(panel.x + TAB_WIDTH, panel.y)
	_frame.size = total
	_frame.position = ((size - total) * 0.5).round()
	_body.position = Vector2.ZERO
	_body.size = panel
	_tabs.position = Vector2(panel.x - TAB_OVERLAP, 0.0)
	_tabs.size = Vector2(TAB_WIDTH, panel.y)
#endregion


#region 设置页
func _on_ratio_selected(index: int) -> void:
	DisplaySettings.set_ratio_index(index)


## 下拉框对齐 `DisplaySettings` 的当前值（打开面板时调）
func _sync_display_page() -> void:
	if _display_option == null:
		return
	_display_option.select(DisplaySettings.get_ratio_index())
#endregion


#region 快捷键页
func _on_binding_changed(action: StringName, binding: Dictionary) -> void:
	KeyBindings.set_binding(action, int(binding.get("keycode", 0)),
		bool(binding.get("ctrl", false)),
		bool(binding.get("shift", false)),
		bool(binding.get("alt", false)))
	var conflict := KeyBindings.find_conflict(action)
	if conflict != &"":
		Log.warn("设置面板：快捷键冲突 —— %s 与 %s 都绑定到 %s"
			% [KeyBindings.get_label(action), KeyBindings.get_label(conflict),
			KeyBindings.action_text(action)])


func _on_reset_all_pressed() -> void:
	KeyBindings.reset_all()
	for row: KeyBindingRow in _binding_rows:
		row.set_binding(KeyBindings.get_binding(row.action))
	Log.info("设置面板：快捷键已全部恢复默认")


func _on_capture_state_changed(capturing: bool) -> void:
	_capturing_rows = maxi(_capturing_rows + (1 if capturing else -1), 0)
	capture_state_changed.emit(is_capturing())


func _cancel_all_captures() -> void:
	for row: KeyBindingRow in _binding_rows:
		row.cancel_capture()


func _on_close_pressed() -> void:
	close()
#endregion


#region 模组页
## 启用开关只落盘、重启生效；这里记一条，方便和启动日志里的「被跳过」对上
func _on_mod_enabled_changed(mod_id: String) -> void:
	Log.info("设置面板：模组「%s」的启用状态已改（待重启 %d 处）"
		% [mod_id, ModLoader.get_pending_changes().size()])
#endregion
