extends CanvasLayer
## 聊天框（聊天模组）：屏幕最下方一条半透明输入框 + 上方最近几条消息
##
## 从 `../Dream/mods_builtin/chat/chat_box.gd` 移植。交互照 MC 的手感：
##   · 平时只显示最近几条消息，输入框收起来
##   · 按「聊天键」（默认 T，设置面板里可改）展开输入框并聚焦
##   · 输入内容回车发送、Esc 取消（都不发送）
##   · **别的模组可以登记「带前缀快捷打开」**（`register_quick_open()`）：指令模组把 `/` 键登记进来，
##     按下就直接展开输入框并**预填 `/`**，光标停在斜杠后面
##   · **一段时间没有新消息，现有消息自动隐藏**；再来新消息就重新出现。
##     **聊天框开着时不隐藏**（正在看 / 正在打字，别把字收走）
##
## ★ 本项目没有 Dream 的 `pvz_theme.tres`：字体统一取 `UiStyle.font()`
##   （`assets/fonts/方正少儿_GBK.ttf`，中文才显示得出来），字号 / 颜色仍沿用原版常量。
##   输入框三态样式全换成 `StyleBoxEmpty` —— 主题里那套绿框一点都别露出来。
##
## ★ **不留缝**：底部这一列（`Column`）左右 / 下沿全部 `offset = 0` **贴死窗口**，
##   `Column` 与 `Log` 两个 `VBoxContainer` 的 `separation` 都是 0 ——
##   消息与消息上下相接、最后一条消息与输入条也相接，整条看起来就是一整块黑底。
##   要改留白，改 `_flat_style()` 的 `content_margin`（块**内**的留白），不要给 offset 加回来。
##
## ★ **消息再多也别把输入条顶下去**：消息列（`Log`）不直接挂在 `Column` 下 ——
##   `VBoxContainer` 的最小尺寸会跟着消息一起长，长过 `COLUMN_HEIGHT` 之后这一列自己也变高，
##   而它贴着窗口底边**往下**长，多出来的那截正好把输入条顶到屏幕外面。
##   中间夹一层 `LogClip`：高度钉死 `LOG_HEIGHT`、开 `clip_contents`，
##   消息超出就往上溢出被裁掉（最早那条被顶出去），输入条永远贴着窗口底边。
##
## ★ 为什么不能挡住键盘：输入框有焦点时 `LineEdit` 会把可打印字符当成文本吃掉
##   （事件被 accept，轮不到 `_unhandled_key_input`），所以打字时卡槽的 1-9 不会被触发；
##   Esc 不是可打印字符，得由本文件自己接（走 `_input`，早于 GUI）。
##
## ★ 消息从哪来：一律来自 `ChatService.message_added`（本文件不直接摸网络）。
##   清屏也一样：`ChatService.history_cleared` 一响就照着空历史重画。
##   关闭本模组时整颗节点被释放，屏幕上不会留下任何东西。
##
## 关联：chat_service.gd ｜ main.gd ｜ `docs/模块/聊天与指令.md`

## 消息服务脚本（只为拿它的常量与静态格式化函数；运行期的实例由 `setup()` 注入）
const ChatServiceScript := preload("chat_service.gd")

## 渲染层级：压在所有游戏 UI 之上（设置面板 128）
const LAYER := 210
## 打字键的动作名（键由 `KeyBindings` 注册，本文件只认动作名）
const OPEN_ACTION := &"chat.open"
## 输入框空着时那句灰字提示
const PLACEHOLDER := "回车发送 ｜ Esc 取消"
## 消息最多留几行（超出就把最上面那行删掉）
const MAX_VISIBLE_LINES := 10
## 消息 / 输入框的字号
const FONT_SIZE := 18
## 底部那一列的高度：消息往上长，长到这个高度就到顶（更早的自动滚掉）
const COLUMN_HEIGHT := 240.0
## 输入条高度
const BAR_HEIGHT := 32.0
## 消息区高度（= 底部这一列减输入条）：这个值**钉死**，见 `_build()` 里的 `LogClip`
const LOG_HEIGHT := COLUMN_HEIGHT - BAR_HEIGHT
## 多久没有新消息就把现有消息藏起来（秒）；聊天框开着时不计这个延时
const HIDE_AFTER_SECONDS := 8.0
## 消息行左右各留多少内边距（与 `_flat_style()` 的 content_margin 一致；算宽度时要加回去）
const ROW_PADDING := 12.0
## 量字宽时多给的余量：正好等于字宽时，最后一个字会被「差一点点」挤到下一行
const WIDTH_SLACK := 4.0
## 半透明底色：**输入条与每一条消息共用这一块**
const BAR_BG := Color(0.0, 0.0, 0.0, 0.42)
## 玩家消息的字色 / 系统消息的字色（黄色）/ 描边色
const TEXT_COLOR := Color(1.0, 1.0, 1.0, 0.96)
const SYSTEM_COLOR := Color(1.0, 0.84, 0.25, 1.0)
const OUTLINE_COLOR := Color(0.0, 0.0, 0.0, 0.85)

## 消息服务（由 `main.gd` 注入）
var _service: Node = null
## 底部这一列
var _column: VBoxContainer = null
## 消息区外壳：高度钉死 `LOG_HEIGHT`、内容超出就裁掉（见 `_build()`）
var _log_clip: Control = null
## 消息行容器
var _log_box: VBoxContainer = null
## 输入条（含输入框）
var _bar: PanelContainer = null
## 输入框
var _edit: LineEdit = null
## 输入框现在是展开的吗
var _open := false
## 「一段没有新消息就把消息藏起来」的计时器（一次性；来新消息就重头计）
var _hide_timer: Timer = null
## 「带前缀快捷打开」的动作：`action → 前缀`（别的模组登记，见 `register_quick_open()`）
var _quick_open: Dictionary = {}


## 注入消息服务（必须在 `add_child()` 之前调，见 `main.gd`）
func setup(chat_service: Node) -> void:
	_service = chat_service
	if _service == null:
		return
	if _service.has_signal("message_added") \
			and not _service.is_connected("message_added", _on_message_added):
		_service.message_added.connect(_on_message_added)
	## 清屏（`/cls`）：服务把历史清掉后，这里照着空历史重画一遍 = 已显示的行一起消失
	if _service.has_signal("history_cleared") \
			and not _service.is_connected("history_cleared", _render_history):
		_service.history_cleared.connect(_render_history)


func _ready() -> void:
	layer = LAYER
	_build()
	_render_history()


#region 界面
func _build() -> void:
	var root := Control.new()
	root.name = &"Root"
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	## 底部这一列：**贴死窗口**（左右到下沿都不留白），内容从下往上长
	_column = VBoxContainer.new()
	_column.name = &"Column"
	_column.anchor_left = 0.0
	_column.anchor_top = 1.0
	_column.anchor_right = 1.0
	_column.anchor_bottom = 1.0
	_column.offset_left = 0.0
	_column.offset_top = -COLUMN_HEIGHT
	_column.offset_right = 0.0
	_column.offset_bottom = 0.0
	_column.alignment = BoxContainer.ALIGNMENT_END
	## 0：消息块与输入条之间也不留缝（否则中间会露出一条草坪）
	_column.add_theme_constant_override("separation", 0)
	_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_column)

	## 消息区外壳：**高度钉死 `LOG_HEIGHT`**（见本文件头「别把输入条顶下去」那一节）
	_log_clip = Control.new()
	_log_clip.name = &"LogClip"
	_log_clip.custom_minimum_size = Vector2(0.0, LOG_HEIGHT)
	_log_clip.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log_clip.clip_contents = true
	_log_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_column.add_child(_log_clip)

	## 消息列：**高度自己按内容长**（`_update_log_height()`），底边贴外壳下沿，
	## 长过外壳的部分在外壳上沿被裁掉 —— 最早的那条被「顶出去」，不是盖住输入框。
	_log_box = VBoxContainer.new()
	_log_box.name = &"Log"
	_log_box.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_log_box.alignment = BoxContainer.ALIGNMENT_END
	## 0：行与行之间不留缝 —— 每条消息的底块上下相接，看起来是一整块
	_log_box.add_theme_constant_override("separation", 0)
	_log_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_log_clip.add_child(_log_box)
	## 内容一变（加行 / 折行 / 换字体）高度就得跟着变：引擎自己发这个信号最准
	_log_box.minimum_size_changed.connect(_update_log_height)
	## 窗口尺寸变了：宽度上限跟着变，重新夹一次
	_column.resized.connect(_refresh_log_width)

	_column.add_child(_build_input_bar())

	_hide_timer = Timer.new()
	_hide_timer.name = &"HideTimer"
	_hide_timer.one_shot = true
	_hide_timer.wait_time = HIDE_AFTER_SECONDS
	_hide_timer.timeout.connect(_on_hide_timeout)
	add_child(_hide_timer)


## 底部那条半透明输入框（收起状态）
func _build_input_bar() -> PanelContainer:
	_bar = PanelContainer.new()
	_bar.name = &"Bar"
	_bar.custom_minimum_size = Vector2(0.0, BAR_HEIGHT)
	## 点输入条 = 点聊天框：别让这一下穿透到草坪上
	_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	_bar.visible = false
	_bar.add_theme_stylebox_override("panel", _flat_style())

	_edit = LineEdit.new()
	_edit.name = &"Input"
	_edit.placeholder_text = PLACEHOLDER
	_edit.max_length = ChatServiceScript.MAX_TEXT_LENGTH
	_edit.add_theme_font_size_override("font_size", FONT_SIZE)
	var face := UiStyle.font()
	if face != null:
		_edit.add_theme_font_override("font", face)
	_edit.add_theme_color_override("font_color", TEXT_COLOR)
	_edit.add_theme_color_override("font_placeholder_color", Color(1.0, 1.0, 1.0, 0.40))
	_edit.add_theme_color_override("caret_color", Color(1.0, 1.0, 1.0, 0.90))
	## 主题里 LineEdit 那套绿框 / 绿字全换成空样式 + 白字
	var empty := StyleBoxEmpty.new()
	empty.content_margin_left = 8.0
	empty.content_margin_right = 8.0
	for state in [&"normal", &"focus", &"read_only"]:
		_edit.add_theme_stylebox_override(state, empty)
	_edit.text_submitted.connect(_on_text_submitted)
	_bar.add_child(_edit)
	return _bar


## 半透明、**无边框**：四边描边宽度全为 0，也不做圆角 / 阴影
##
## ★ **输入条与每一条消息共用这一块**：两处都走这个函数，改底色只改一处。
func _flat_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = BAR_BG
	style.set_border_width_all(0)
	style.set_corner_radius_all(0)
	style.content_margin_left = 6.0
	style.content_margin_right = 6.0
	style.content_margin_top = 2.0
	style.content_margin_bottom = 2.0
	return style
#endregion


#region 消息
func _on_message_added(entry: Dictionary) -> void:
	_add_line(entry)
	while _log_box.get_child_count() > MAX_VISIBLE_LINES:
		var oldest := _log_box.get_child(0)
		_log_box.remove_child(oldest)
		oldest.queue_free()
	## 新消息一到就重新露出来，并重新开始计「多久没新消息」
	_show_log()
	_restart_hide_timer()
	## 可能这一条就是最长的那条：宽度跟着变（宽度一变，高度也跟着重算）
	_refresh_log_width()
	_update_log_height()


## 一条消息 = 一块**和输入条同款半透明底**的面板 + 里面一行字
##
## 面板宽度跟着 `_log_box` 走（= 最长那条消息的宽度，见 `_refresh_log_width()`），
## 所以每条消息的底色一样长、一样宽；长消息在面板里换行（宽度顶到屏幕上限时）。
func _add_line(entry: Dictionary) -> void:
	var is_system := bool(entry.get("system", false))
	var row := PanelContainer.new()
	row.name = &"Line"
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_stylebox_override("panel", _flat_style())

	var label := Label.new()
	label.text = ChatServiceScript.format_entry(entry)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", FONT_SIZE)
	var face := UiStyle.font()
	if face != null:
		label.add_theme_font_override("font", face)
	label.add_theme_color_override("font_color", SYSTEM_COLOR if is_system else TEXT_COLOR)
	label.add_theme_color_override("font_outline_color", OUTLINE_COLOR)
	label.add_theme_constant_override("outline_size", 4)
	row.add_child(label)
	_log_box.add_child(row)


## 服务里已经攒下的消息照着补一遍（界面比消息晚造 / 重建时用）
func _render_history() -> void:
	for child in _log_box.get_children():
		_log_box.remove_child(child)
		child.queue_free()
	if _service != null:
		var entries: Array = _service.history
		var start := maxi(0, entries.size() - MAX_VISIBLE_LINES)
		for i in range(start, entries.size()):
			_add_line(entries[i])
	## 有旧消息就按「刚收到的」算一次：先露出来，再起隐藏延时
	if _log_box.get_child_count() > 0:
		_show_log()
	_restart_hide_timer()
	_refresh_log_width()
	_update_log_height()


## 消息区的宽度 = **当前显示的最长那条消息**（不是整屏宽）
##
## 为什么要自己量：`Label` 开了 autowrap，它的最小宽度只是「最长的一个不可断块」，
## 拿它当宽度会让每行各宽各的。这里按字体实测每一行的字宽取最大值，
## 加上内边距与一点余量，再夹到屏幕可用宽度之内（超长消息就按屏宽折行，宽度顶到上限）。
func _refresh_log_width() -> void:
	if _log_box == null or _column == null:
		return
	var widest := 0.0
	for child in _log_box.get_children():
		var row := child as PanelContainer
		if row == null or row.get_child_count() == 0:
			continue
		var label := row.get_child(0) as Label
		if label != null:
			widest = maxf(widest, _measure_label_width(label))
	var target := 0.0
	if widest > 0.0:
		## 上限 = 底部这一列的可用宽度（它贴死窗口两侧，所以就是整屏宽；
		## 还没布局出来时按视口算）
		var cap := _column.size.x
		if cap <= 0.0:
			var viewport := get_viewport()
			if viewport == null:
				return
			cap = viewport.get_visible_rect().size.x
		if cap <= 0.0:
			return
		target = minf(widest + ROW_PADDING + WIDTH_SLACK, cap)
	## 宽度写在 offset 上：消息列的父是普通 `Control`，尺寸由 anchor / offset 给（不吃最小尺寸）
	if absf(_log_box.offset_right - target) < 0.5:
		return
	_log_box.offset_right = target
	## 宽度一变，折行数就可能变：高度跟着重算一次
	_update_log_height()


## 消息列的高度 = **内容的高度**（底边钉在外壳下沿）
##
## 内容比外壳高时多出来的部分**往上溢出**、被外壳裁掉 ——
## 所以消息再多，下面的输入条也还是贴着窗口底边。
func _update_log_height() -> void:
	if _log_box == null:
		return
	var top := -_log_box.get_combined_minimum_size().y
	## 值没变就别写：写 offset 会再触发一次 `minimum_size_changed`，省掉这一圈
	if absf(_log_box.offset_top - top) < 0.5:
		return
	_log_box.offset_top = top


## 一行消息的实际字宽（用它自己的主题字体 / 字号量，换字体不用改这里）
func _measure_label_width(label: Label) -> float:
	var font := label.get_theme_font("font")
	if font == null:
		return 0.0
	return font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1,
		label.get_theme_font_size("font_size")).x


## 消息露出来（新消息到 / 打开聊天框时）
func _show_log() -> void:
	_log_box.visible = true
	## 藏起来的那会儿最小尺寸是按 0 算的，露出来之后补一次高度
	_update_log_height()


## 重头开始计「多久没有新消息」
##
## 聊天框开着、或者一条消息都没有时不计 —— 那两种情况下「藏起来」都没有意义。
func _restart_hide_timer() -> void:
	if _hide_timer == null:
		return
	_hide_timer.stop()
	if _open or _log_box.get_child_count() == 0:
		return
	_hide_timer.start()


## 一段时间没新消息：把现有消息藏起来（不是删，来新消息立刻再露出来）
func _on_hide_timeout() -> void:
	if _open:
		return
	_log_box.visible = false
#endregion


#region 快捷打开（别的模组登记）
## 登记一个「带前缀快捷打开」的动作：**聊天框收起时**按这个键 = 展开输入框并预填 [param prefix]
##
## 唯一的现役调用方是指令模组（`/` 键 → 预填 `/`）—— 键本身由 `KeyBindings` 注册，
## 所以玩家能在设置面板里改键；本文件只认动作名，不认识任何具体模组。
## 模组关掉时调 `unregister_quick_open()` 撤掉。
func register_quick_open(action: StringName, prefix: String) -> void:
	if action == &"" or prefix.is_empty():
		return
	_quick_open[action] = prefix


func unregister_quick_open(action: StringName) -> void:
	_quick_open.erase(action)


## 这一下按键是不是某个「快捷打开」动作：是就返回要预填的前缀，否则空串
func _match_quick_open() -> String:
	for action in _quick_open:
		if not InputMap.has_action(action):
			continue
		if Input.is_action_just_pressed(action):
			return str(_quick_open[action])
	return ""
#endregion


#region 交互
## 打字键：展开 / 收起输入框（输入框有焦点时这行收不到 —— LineEdit 把字符吃掉了）
func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or event.is_echo() or not event.pressed:
		return
	## 收起时才认「快捷打开」（开着的时候那个字符归 LineEdit，别再抢一次）
	if not _open:
		var prefix := _match_quick_open()
		if not prefix.is_empty():
			get_viewport().set_input_as_handled()
			open_box(prefix)
			return
	if not InputMap.has_action(OPEN_ACTION):
		return
	if not Input.is_action_just_pressed(OPEN_ACTION):
		return
	get_viewport().set_input_as_handled()
	if _open:
		close_box()
	else:
		open_box()


## Esc 取消（`LineEdit` 不接这个键，必须在这里吃掉，免得漏给别的界面）
func _input(event: InputEvent) -> void:
	if not _open:
		return
	var key := event as InputEventKey
	if key == null or key.echo or not key.pressed:
		return
	if key.keycode != KEY_ESCAPE:
		return
	get_viewport().set_input_as_handled()
	close_box()


## 展开输入框并聚焦；[param prefix] 是要**预填**进输入框的开头（默认空 = 清空，
## 指令模组的 `/` 键传 `"/"`，等于玩家自己敲了一个斜杠），光标停在它后面继续打字
func open_box(prefix := "") -> void:
	if _open:
		return
	_open = true
	_bar.visible = true
	## 打开着的时候消息不藏：正在看 / 正在打字，别把字收走
	_show_log()
	if _hide_timer != null:
		_hide_timer.stop()
	_edit.text = prefix
	_edit.grab_focus()
	_edit.caret_column = _edit.text.length()


func close_box() -> void:
	if not _open:
		return
	_open = false
	_bar.visible = false
	_edit.text = ""
	_edit.release_focus()
	## 收起来之后再按「多久没新消息」计一次，到点才藏
	_restart_hide_timer()


func _on_text_submitted(text: String) -> void:
	close_box()
	if _service != null and _service.has_method("submit"):
		_service.submit(text)
#endregion
