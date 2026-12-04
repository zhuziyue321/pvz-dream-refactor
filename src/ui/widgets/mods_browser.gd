class_name ModsBrowser
extends HBoxContainer
## 设置面板「模组」页的内容：左侧列表（名字 + 启用开关）+ 右侧详情
##
## 数据全来自 `ModLoader`（红线：业务代码不扫 `res://mods/`）：
##   · 候选清单 `get_mod_ids()` / `get_manifest()`
##   · 启用状态 `is_enabled()`（清单 enabled 与用户覆盖合并后的结果）
##   · 切换       `set_enabled()` —— **只写 `user://mods.cfg`，重启后生效**，不碰运行中的实例
##
## 热重载另有 `ModLoader.reload_mods()`，本界面不调：它会清注册表与事件监听，
## 已构建的场景抓着旧内容引用会失效，属于「留给无界面流程 / 以后原地重建」的口子。
##
## 布局：左右两块都是半透明圆角面板，各自带 ScrollContainer；整块由设置页 `set_body()` 撑满。
## 右侧详情末尾接模组自己的设置项（`ModBase.set_settings_builder()`），所以模组不另开页签。

## 某个模组的启用状态被改动（参数是模组 id；面板可据此提示「重启后生效」）
signal enabled_changed(mod_id: String)

## 左侧列表宽（面板内容区约 724 宽，右边详情占剩下的）
const LIST_WIDTH := 250.0
## 列表行高
const ROW_HEIGHT := 34.0
## 「已启用 / 已禁用」按钮宽度（三个字 + 左右内边距）
const TOGGLE_WIDTH := 72.0
## 内嵌小面板：比主面板淡一点，避免和面板边框打架
const BOX_BG := Color(0.0, 0.0, 0.0, 0.35)
const BOX_BORDER := Color(1.0, 1.0, 1.0, 0.35)
## 列表选中行的底色
const ROW_SELECTED := Color(1.0, 1.0, 1.0, 0.18)

var _list: VBoxContainer
var _detail: VBoxContainer
## 列表顶部的计数（「共 N 个 · 运行中 M 个」）
var _summary: Label
## 待重启提示：跟计数**同一行**靠右，出现 / 消失都不改变行高，下方列表不会跳位
var _pending: Label
## 当前选中的模组 id（空串 = 还没选 / 一个都没有）
var _selected_id := ""


## 构建界面（由 `SettingsPage.set_body()` 挂上去后调用）
func setup() -> void:
	add_theme_constant_override("separation", 12)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_build_list_panel()
	_build_detail_panel()
	refresh()


## 重新读一遍 `ModLoader` 并重建两侧（面板打开时也调一次，对齐运行期变化）
func refresh() -> void:
	_rebuild_list()
	var ids := ModLoader.get_mod_ids()
	if _selected_id.is_empty() or not ids.has(_selected_id):
		_selected_id = ids[0] if not ids.is_empty() else ""
	_render_detail()
	_update_summary()


#region 搭建
func _build_list_panel() -> void:
	var panel := _make_panel()
	panel.custom_minimum_size = Vector2(LIST_WIDTH, 0.0)
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	panel.add_child(column)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 6)
	column.add_child(header)

	_summary = UiStyle.label("", UiStyle.FONT_SIZE_SMALL, UiStyle.TEXT_MUTED)
	_summary.clip_text = true
	_summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_summary)

	## 只占一行：`visible` 切换不占位，行高由左侧计数撑着，列表位置不动
	_pending = UiStyle.label("", UiStyle.FONT_SIZE_SMALL, UiStyle.TEXT_CAPTURING)
	_pending.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_pending.mouse_filter = Control.MOUSE_FILTER_STOP
	_pending.tooltip_text = "改动已保存，重启游戏后生效"
	_pending.visible = false
	header.add_child(_pending)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)

	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 4)
	scroll.add_child(_list)


func _build_detail_panel() -> void:
	var panel := _make_panel()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(panel)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)

	_detail = VBoxContainer.new()
	_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail.add_theme_constant_override("separation", 8)
	scroll.add_child(_detail)


func _make_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel",
		UiStyle.box(BOX_BG, UiStyle.BUTTON_RADIUS, BOX_BORDER, 1, 10.0))
	return panel
#endregion


#region 左侧列表
func _rebuild_list() -> void:
	_clear(_list)
	var ids := ModLoader.get_mod_ids()
	if ids.is_empty():
		_list.add_child(UiStyle.label("尚未扫描到模组", UiStyle.FONT_SIZE_SMALL, UiStyle.TEXT_MUTED))
		return
	for mod_id: String in ids:
		_list.add_child(_make_row(mod_id))


## 一行 = 名字按钮（点击看详情）+ 启用/禁用键；选中行底色更亮
func _make_row(mod_id: String) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)

	var enabled := ModLoader.is_enabled(mod_id)
	var name_button := UiStyle.make_button("")
	name_button.text = String(ModLoader.get_manifest(mod_id).get("name", mod_id))
	name_button.tooltip_text = mod_id
	name_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	name_button.clip_text = true
	name_button.custom_minimum_size = Vector2(0.0, ROW_HEIGHT)
	name_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if mod_id == _selected_id:
		name_button.add_theme_stylebox_override("normal", UiStyle.button_box(ROW_SELECTED))
	if not enabled:
		## 名字一起压暗，禁用状态不用看右边也知道
		for color_key: String in ["font_color", "font_hover_color", "font_pressed_color"]:
			name_button.add_theme_color_override(color_key, UiStyle.TEXT_MUTED)
	name_button.pressed.connect(_on_row_pressed.bind(mod_id))
	row.add_child(name_button)

	var toggle := _make_toggle_button(enabled)
	toggle.pressed.connect(_toggle.bind(mod_id))
	row.add_child(toggle)
	return row


## 「已启用 / 已禁用」文字按钮：状态自己说清楚
##
## 不用 `CheckBox`：未勾选的方框在暗底上几乎看不见，玩家会以为那一格没有控件。
func _make_toggle_button(enabled: bool) -> Button:
	var toggle := UiStyle.make_button("已启用" if enabled else "已禁用", TOGGLE_WIDTH)
	toggle.tooltip_text = "点击%s（重启后生效）" % ("禁用" if enabled else "启用")
	if not enabled:
		for color_key: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			toggle.add_theme_color_override(color_key, UiStyle.TEXT_MUTED)
	return toggle


func _on_row_pressed(mod_id: String) -> void:
	if mod_id == _selected_id:
		return
	_selected_id = mod_id
	## 重建是为了换选中底色（按钮的 normal 样式是构建期定死的）
	_rebuild_list()
	_render_detail()


## 切换启用状态：只落盘、重启后生效，运行中的实例不动
func _toggle(mod_id: String) -> void:
	if not ModLoader.set_enabled(mod_id, not ModLoader.is_enabled(mod_id)):
		return
	## 名字明暗 / 按钮文案都跟着状态走，整行重建成最简单的做法（行数就几个）
	_rebuild_list()
	_update_summary()
	enabled_changed.emit(mod_id)
	if mod_id == _selected_id:
		## 详情里的开关也要跟上；信号回调里直接 free 掉自己不安全，延到帧末重建
		_render_detail.call_deferred()


func _update_summary() -> void:
	var ids := ModLoader.get_mod_ids()
	var running := 0
	for mod_id: String in ids:
		if ModLoader.is_loaded(mod_id):
			running += 1
	_summary.text = "共 %d 个 · 运行中 %d 个" % [ids.size(), running]
	## 提示固定在同一行右侧：文案要短，出现 / 消失都只换文字不换行
	var pending := ModLoader.get_pending_changes().size()
	_pending.text = "待重启 %d 处" % pending
	_pending.visible = pending > 0
#endregion


#region 右侧详情
func _render_detail() -> void:
	_clear(_detail)
	if _selected_id.is_empty():
		_detail.add_child(UiStyle.label("左侧没有可选的模组", UiStyle.FONT_SIZE, UiStyle.TEXT_MUTED))
		return

	var mod_id := _selected_id
	var manifest := ModLoader.get_manifest(mod_id)
	var name_text := String(manifest.get("name", mod_id))
	var version := String(manifest.get("version", "0.0.0"))

	## 顶部一行：名字在左，状态与启停键贴右边（状态属于「这个模组怎么样」，跟名字同一视线）
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	_detail.add_child(header)

	var title := UiStyle.label(name_text, UiStyle.FONT_SIZE_SECTION)
	title.clip_text = true
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)

	var status := UiStyle.label(_status_text(mod_id),
		UiStyle.FONT_SIZE_SMALL, _status_color(mod_id))
	status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	status.mouse_filter = Control.MOUSE_FILTER_STOP
	status.tooltip_text = _status_hint(mod_id)
	header.add_child(status)

	var toggle := _make_toggle_button(ModLoader.is_enabled(mod_id))
	toggle.pressed.connect(_toggle.bind(mod_id))
	header.add_child(toggle)

	_detail.add_child(UiStyle.label("v%s · %s" % [version, mod_id], UiStyle.FONT_SIZE_SMALL, UiStyle.TEXT_MUTED))
	_detail.add_child(UiStyle.divider())

	var author := String(manifest.get("author", ""))
	if not author.is_empty():
		_detail.add_child(UiStyle.label("作者：%s" % author, UiStyle.FONT_SIZE_SMALL, UiStyle.TEXT_MUTED))

	var description := String(manifest.get("description", ""))
	_detail.add_child(_wrapped(description if not description.is_empty() else "（这个模组没有写简介）",
		description.is_empty()))

	## 依赖接在简介后面：都是「这个模组是什么」的一部分，不再单独起一段
	var deps := ModLoader.get_dependencies(mod_id)
	var dependents := ModLoader.get_dependents(mod_id)
	if not deps.is_empty():
		_detail.add_child(_wrapped("依赖：%s" % "、".join(PackedStringArray(deps)), true))
	if not dependents.is_empty():
		_detail.add_child(_wrapped("被依赖：%s" % "、".join(PackedStringArray(dependents)), true))

	## 被跳过的原因放在最后：顶部那行只放一个词，长原因塞不下
	var reason := ModLoader.get_skip_reason(mod_id)
	if not reason.is_empty():
		_detail.add_child(_wrapped("跳过原因：%s" % reason, true))

	## 模组自己的设置项接在最底下：先看清「这是什么」，再动手改
	_add_settings(mod_id)


## 详情的「设置」一段：模组在 `on_load()` 里交出的构建器往 `SettingsPage` 里拼行
##
## 走 `ModLoader.get_mod()` 拿实例（不扫模组目录）；没加载 / 被禁用的模组没有实例，
## 也就不画这一段 —— 免得给「重启后才会出现」的控件做一份假界面。
func _add_settings(mod_id: String) -> void:
	var mod := ModLoader.get_mod(mod_id)
	if mod == null or not mod.has_settings():
		return
	_detail.add_child(UiStyle.divider())
	_detail.add_child(UiStyle.label("设置", UiStyle.FONT_SIZE_SECTION))
	## 详情本身在 ScrollContainer 里，这里用内嵌模式，不再套一层滚动
	var page := SettingsPage.new()
	page.setup_inline()
	_detail.add_child(page)
	mod.build_settings(page)


## 顶部状态文案：只放一个短词，细节进 tooltip / 下方的跳过原因
func _status_text(mod_id: String) -> String:
	if ModLoader.is_loaded(mod_id):
		return "运行中" if ModLoader.is_enabled(mod_id) else "重启后卸载"
	if not ModLoader.is_enabled(mod_id):
		return "已禁用"
	return "加载失败" if not ModLoader.get_skip_reason(mod_id).is_empty() else "未加载"


## 状态颜色：正常态次要色，需要玩家注意的（待重启 / 失败）用提示色
func _status_color(mod_id: String) -> Color:
	var loaded := ModLoader.is_loaded(mod_id)
	var enabled := ModLoader.is_enabled(mod_id)
	if loaded and enabled:
		return UiStyle.TEXT_MUTED
	if not loaded and not enabled:
		return UiStyle.TEXT_MUTED
	return UiStyle.TEXT_CAPTURING


## 状态的长说明（tooltip 用）
func _status_hint(mod_id: String) -> String:
	var loaded := ModLoader.is_loaded(mod_id)
	var enabled := ModLoader.is_enabled(mod_id)
	if loaded and enabled:
		return "已在本次运行中加载"
	if loaded:
		return "本次仍在运行，重启游戏后卸载"
	if not enabled:
		return "已禁用，重启后也不会加载"
	var reason := ModLoader.get_skip_reason(mod_id)
	if reason.is_empty():
		return "尚未加载"
	return "加载失败：%s" % reason


func _wrapped(text: String, muted: bool = false) -> Label:
	var label := UiStyle.label(text,
		UiStyle.FONT_SIZE_SMALL if muted else UiStyle.FONT_SIZE,
		UiStyle.TEXT_MUTED if muted else UiStyle.TEXT)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label
#endregion


## 清空容器：先摘出树再排队释放，免得同一帧里新旧节点叠在一起
func _clear(container: VBoxContainer) -> void:
	for child: Node in container.get_children():
		container.remove_child(child)
		child.queue_free()
