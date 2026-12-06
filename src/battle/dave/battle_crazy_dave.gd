class_name BattleCrazyDave
extends Node2D
## 关卡里的疯狂戴夫：站在屏幕左下的角色 + 对话气泡 + 「点一下 / 空格 / 回车」推进。
##
## 本类只负责「把一段台词念完、播离场」，台词内容与触发事件由关卡脚本给
## （1-5 的开场 7 句 / 惊喜 6 句见 `adventure_01_05.gd`）。
##
## 资源口径：
##   · 角色 = R2GA 从 `pak/reanim/CrazyDave.reanim` 转出的
##     `assets/reanim/dave/CrazyDave.tscn`（每个动作一个 AnimationPlayer，由 `ReanimAnimator` 播）；
##   · 气泡 = 原版 `Store_SpeechBubble2.png`（280x183，按原尺寸画，不拉伸）；
##   · 版面照原版 `LawnApp::DrawCrazyDave()`：图钉在棋盘 (285, 20)，
##     文字框 = 图 +(25, 6)、233x144、框内水平 + 垂直居中（`FONT_BRIANNETOD16` → 16 号）；
##     底下再画一行「点击继续」（原版 `_S("click to continue")` / `FONT_PICO129`，
##     中文版就地翻成「点击继续」），中心 x = 图左 + 139、顶部 y = 图顶 + 140。
##
## 本节点挂在**棋盘原点**（`BattleScreen.play_dave_dialog()` 把 `position` 设成
## `BattleMap.get_battle_origin()`），所以上面全部用原版 800x600 棋盘坐标；
## 点击板反向铺回整屏（含宽屏左右黑边）。
##
## 台词数组每项是 `{"text": String, "event": StringName}`，`event` 可省：
## 念到这一句时通过 `talk_event` 信号把事件名发给宿主（1-5 的「我们去玩保龄球！」→ 显示红线）。

## 全部台词念完、离场动画也播完
signal finished
## 念到带 `event` 的那一句时发（宿主自己解释事件名）
signal talk_event(event_name: StringName)

const REANIM_SCENE := "res://assets/reanim/dave/CrazyDave.tscn"
const BUBBLE_TEXTURE := "res://pak/images/Store_SpeechBubble2.png"
const FONT_PATH := "res://assets/fonts/方正少儿_GBK.ttf"

## 气泡在棋盘坐标里的位置（原版 `LawnApp::DrawCrazyDave()`：`aPosX = 285` / `aPosY = 20`），
## 尺寸直接用贴图原尺寸（280x183）
const BUBBLE_POSITION := Vector2(285.0, 20.0)
## 气泡内文字框：原版 `Rect(aPosX + 25, aPosY + 6, 233, 144)`，框内水平 + 垂直居中
const TEXT_RECT := Rect2(25.0, 6.0, 233.0, 144.0)
const LABEL_FONT_SIZE := 16
## 底部「点击继续」：原版 `TodDrawString(_S("click to continue"), aPosX + 139, aPosY + 140,
## FONT_PICO129, Color::Black, DS_ALIGN_CENTER)`；中文版这一行写「点击继续」
const CLICK_TEXT := "点击继续"
const CLICK_CENTER_X := 139.0
const CLICK_TOP := 140.0
const CLICK_FONT_SIZE := 12

## 台词动画档：< 8 字 smalltalk / < 16 字 mediumtalk / 其余 blahblah（Dream `_speech_anim_from_dialog_detail`）
const TALK_SHORT_CHARS := 8
const TALK_MEDIUM_CHARS := 16

var _animator: ReanimAnimator = null
var _bubble: Panel = null
var _label: Label = null
var _click_label: Label = null
var _press_panel: Control = null

var _lines: Array = []
var _index := -1
## 当前这一句是否在等玩家推进（离场 / 出场动画期间为 false）
var _waiting_press := false
## 是否已经 `start()` 过（防止 `_ready` 与调用方抢时序）
var _started := false
var _leaving := false


func _ready() -> void:
	z_index = 4090
	_build_press_panel()
	_build_animator()
	_build_bubble()


## 开始播一段台词；调用前必须已经 `add_child()`（节点已进树、`_ready` 已跑过）
func start(lines: Array) -> void:
	if _started:
		return
	_started = true
	_lines = lines
	## 延后一帧再开演：调用方紧接着 `await finished`，同步 emit 会漏掉这次 await
	call_deferred("_begin")


func _begin() -> void:
	if _animator == null:
		Log.error("BattleCrazyDave：角色场景没建起来，跳过对话")
		finished.emit()
		return
	## 出场动画；播完 `_on_anim_finished` 里接第一句
	if not _animator.play(&"CrazyDave_enter", false):
		## 没有出场动画时直接站到 idle，别让整段对话卡住
		_animator.play(&"CrazyDave_idle", true)
		_show_line(0)


func _build_press_panel() -> void:
	_press_panel = Control.new()
	_press_panel.name = "PressPanel"
	## 本节点挂在棋盘原点，点击板反向挪回去，再补上让出去的那截（宽屏时左右各 |origin|），
	## 保证左右黑边（1066 视口时每边 133）和超宽屏都能点
	var view := get_viewport_rect().size
	_press_panel.position = -position - Vector2(4.0, 4.0)
	_press_panel.size = view + Vector2(8.0, 8.0) + position.abs()
	_press_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_press_panel.gui_input.connect(_on_press_gui_input)
	_press_panel.hide()
	add_child(_press_panel)


func _build_animator() -> void:
	_animator = ReanimAnimator.new()
	_animator.name = "Body"
	add_child(_animator)
	if not _animator.setup_scene(REANIM_SCENE, "CrazyDave"):
		_animator.queue_free()
		_animator = null
		return
	_animator.animation_finished.connect(_on_anim_finished)


func _build_bubble() -> void:
	var texture := AssetRegistry.get_texture(BUBBLE_TEXTURE)
	if texture == null:
		Log.error("BattleCrazyDave：气泡贴图缺失（%s）" % BUBBLE_TEXTURE)
		return
	var style := StyleBoxTexture.new()
	style.texture = texture

	_bubble = Panel.new()
	_bubble.name = "SpeechBubble"
	_bubble.position = BUBBLE_POSITION
	## 原版按贴图原尺寸画（280x183），不做 291x201 拉伸
	_bubble.size = texture.get_size()
	_bubble.add_theme_stylebox_override("panel", style)
	_bubble.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bubble.hide()
	add_child(_bubble)

	## 中文字体：项目唯一中文 TTF（原版这一档 `FONT_BRIANNETOD16`，字号 16）
	var font := AssetRegistry.get_font(FONT_PATH)
	if font == null:
		Log.warn("BattleCrazyDave：中文字体缺失（%s），气泡用默认字体" % FONT_PATH)

	## 文字框照原版 233x144，框内水平 + 垂直居中、自动换行；
	## 不铺满整张气泡 —— 底下要留出「点击继续」那一行，文字整体偏上
	_label = Label.new()
	_label.name = "Text"
	_label.position = TEXT_RECT.position
	_label.size = TEXT_RECT.size
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.add_theme_font_size_override("font_size", LABEL_FONT_SIZE)
	_label.add_theme_color_override("font_color", Color.BLACK)
	if font != null:
		_label.add_theme_font_override("font", font)
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bubble.add_child(_label)

	## 底部「点击继续」（原版 `FONT_PICO129` 那一行，中心对齐到气泡左 + 139）
	_click_label = Label.new()
	_click_label.name = "ClickHint"
	_click_label.position = Vector2(0.0, CLICK_TOP)
	_click_label.size = Vector2(CLICK_CENTER_X * 2.0, CLICK_FONT_SIZE + 6.0)
	_click_label.text = CLICK_TEXT
	_click_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_click_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_click_label.add_theme_font_size_override("font_size", CLICK_FONT_SIZE)
	_click_label.add_theme_color_override("font_color", Color.BLACK)
	if font != null:
		_click_label.add_theme_font_override("font", font)
	_click_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bubble.add_child(_click_label)


func _on_anim_finished(anim_name: StringName) -> void:
	if anim_name == &"CrazyDave_enter":
		_animator.play(&"CrazyDave_idle", true)
		_show_line(0)
	elif anim_name == &"CrazyDave_leave":
		finished.emit()
		queue_free()


func _show_line(index: int) -> void:
	if index < 0 or index >= _lines.size():
		_finish_dialog()
		return
	_index = index
	var line: Dictionary = _lines[index]
	var text := String(line.get("text", ""))
	if _label != null:
		_label.text = text
	if _bubble != null:
		_bubble.show()
	if _press_panel != null:
		_press_panel.show()
	_waiting_press = true
	_play_talk(text)
	_play_voice(text)
	var event_name := StringName(line.get("event", &""))
	if event_name != &"":
		talk_event.emit(event_name)


## 按文本长度选说话动作（原版按台词长度挑 short / long / extralong 语音，动画同档）
func _play_talk(text: String) -> void:
	if _animator == null:
		return
	var length := text.length()
	if length < TALK_SHORT_CHARS:
		_animator.play(&"CrazyDave_smalltalk", true)
	elif length < TALK_MEDIUM_CHARS:
		_animator.play(&"CrazyDave_mediumtalk", true)
	else:
		_animator.play(&"CrazyDave_blahblah", true)


## 随便挑一条同档语音；原版每句对应固定 foley，这里只求「戴夫在说话」的听感
func _play_voice(text: String) -> void:
	var length := text.length()
	var folder := "short" if length < TALK_SHORT_CHARS else ("long" if length < TALK_MEDIUM_CHARS else "extralong")
	var pick := randi_range(1, 3)
	var stream := AssetRegistry.get_audio("res://pak/sounds/crazydave%s%d.ogg" % [folder, pick])
	if stream != null:
		SoundManager.play_sfx_with_pool(stream)


func _on_press_gui_input(event: InputEvent) -> void:
	var mouse := event as InputEventMouseButton
	if mouse == null or not mouse.pressed or mouse.button_index != MOUSE_BUTTON_LEFT:
		return
	_advance()
	_press_panel.accept_event()


func _input(event: InputEvent) -> void:
	if not _started:
		return
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.keycode == KEY_SPACE or key.keycode == KEY_ENTER or key.keycode == KEY_KP_ENTER:
		_advance()
		get_viewport().set_input_as_handled()


func _advance() -> void:
	if not _waiting_press:
		return
	_waiting_press = false
	_show_line(_index + 1)


func _finish_dialog() -> void:
	if _leaving:
		return
	_leaving = true
	_waiting_press = false
	if _bubble != null:
		_bubble.hide()
	if _press_panel != null:
		_press_panel.hide()
	if _animator == null or not _animator.play(&"CrazyDave_leave", false):
		finished.emit()
		queue_free()
