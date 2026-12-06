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
## 动作口径照原版 `LawnApp::CrazyDave*()`（见 `docs/模块/关卡1-5~1-9.md` §2）：
##   · reanim 自带 fps=24，原版 `mAnimRate` 是「帧/秒」，所以 Godot 倍速 = 原版速率 / 24：
##     出场 / 离场 24（1.0 倍）、待机 / 说话 12（0.5 倍）、眨眼 15（0.625 倍）；
##   · 说话动作按「花括号之外的字符数」选：< 23 smalltalk / < 52 mediumtalk / 其余 blahblah，
##     且**播一次就停在末帧**（原版 `REANIM_PLAY_ONCE_AND_HOLD`），不是循环；
##   · 说话 / 待机时随机眨眼（原版 400~800 tick ≈ 4~8 秒一次，`anim_blink` 15 fps）；
##   · 台词里的 `{...}` 是控制词（`{SCREAM}` / `{SHOW_WALLNUT}` / `{MOUTH_*}` …）：
##     显示时整段丢掉（原版 `TodDrawStringWrapped` 跳过花括号），这里按词换动作 / 音效；
##     `{SHOW_WALLNUT}` 会把坚果举到手里（原版 `AttachReanim(手部轨道, 坚果, 100, 393)`，缩放 1.2）。
##     唯一例外是 `{PLAYER_NAME}`（原版 `TodReplaceString` 的替换项，2-1 的问候句用），
##     显示时换成当前用户名。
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
## 念到带 `hold` 的那一句时发：这一句不等点击，宿主处理完（弹是 / 否框之类）
## 再调 [method resume_after_hold] 接着往下念
signal hold_reached(index: int)

const REANIM_SCENE := "res://assets/reanim/dave/CrazyDave.tscn"
const BUBBLE_TEXTURE := "res://pak/images/Store_SpeechBubble2.png"
const FONT_PATH := "res://assets/fonts/方正少儿_GBK.ttf"
## 原版 `{SHOW_WALLNUT}` 举在手里的坚果：`AttachReanim(手部轨道, REANIM_WALLNUT, 100, 393)`，缩放 1.2
const WALLNUT_SCENE := "res://assets/reanim/plants/wall_nut/Wallnut.tscn"
const WALLNUT_ANIM := &"Wallnut_idle"
const WALLNUT_POSITION := Vector2(100.0, 393.0)
const WALLNUT_SCALE := 1.2
## 表情覆盖：原版 `UpdateCrazyDave()` 在 idle 时给 `Dave_mouths` 换的图（嘴型编号同原版枚举）
const MOUTH_TEXTURES := {
	"MOUTH_BIG_SMILE": "res://pak/reanim/CrazyDave_mouth1.png",
	"MOUTH_SMALL_SMILE": "res://pak/reanim/CrazyDave_mouth5.png",
	"MOUTH_BIG_OH": "res://pak/reanim/CrazyDave_mouth4.png",
	"MOUTH_SMALL_OH": "res://pak/reanim/CrazyDave_mouth6.png",
}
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
## 没有用户档案时 `{PLAYER_NAME}` 的兜底（与 `battle_screen.gd` / `start_menu.gd` 同口径）
const PLACEHOLDER_PLAYER_NAME := "玩家"

## 动画名（R2GA 转出的完整名 = `CrazyDave_<原版层名>`）
const ANIM_ENTER := &"CrazyDave_enter"
const ANIM_LEAVE := &"CrazyDave_leave"
const ANIM_IDLE := &"CrazyDave_idle"
const ANIM_SMALLTALK := &"CrazyDave_smalltalk"
const ANIM_MEDIUMTALK := &"CrazyDave_mediumtalk"
const ANIM_BLAHBLAH := &"CrazyDave_blahblah"
const ANIM_TALK_HANDING := &"CrazyDave_talk_handing"
const ANIM_CRAZY := &"CrazyDave_crazy"
## 说话动作（播完补表情用）
const TALK_ANIMS: Array[StringName] = [
	ANIM_SMALLTALK, ANIM_MEDIUMTALK, ANIM_BLAHBLAH, ANIM_CRAZY,
]

## reanim 文件 fps=24；原版 `mAnimRate` 是「帧/秒」 → Godot 倍速 = 原版速率 / 24
const REANIM_FPS := 24.0
const RATE_ENTER := 24.0
const RATE_IDLE := 12.0
const RATE_TALK := 12.0
const RATE_LEAVE := 24.0
const RATE_BLINK := 15.0
## 原版 `CrazyDaveTalkMessage()` 的字数档：< 23 smalltalk / < 52 mediumtalk / 其余 blahblah
## （中文版 1-5 的 13 句都在 23 以下，所以整关只会播 smalltalk）
const TALK_MEDIUM_CHARS := 23
const TALK_LONG_CHARS := 52
## 原版 `PlayReanim(..., theBlendTime = 50)`：50 tick ≈ 0.5 秒的姿势混合
const TALK_BLEND_SECONDS := 0.5
## 原版眨眼：`mCrazyDaveBlinkCounter = RandRangeInt(400, 800)` tick（100 tick/秒）
const BLINK_MIN_SECONDS := 4.0
const BLINK_MAX_SECONDS := 8.0

var _animator: DaveAnimator = null
var _bubble: Panel = null
var _label: Label = null
var _click_label: Label = null
var _press_panel: Control = null
## `{SHOW_WALLNUT}` 举在手里的坚果（只在那一句存在）
var _wallnut: ReanimAnimator = null

var _lines: Array = []
var _index := -1
## 当前停在「等宿主处理」的那一句（`-1` = 没有）；这期间点击 / 空格不推进
var _hold_index := -1
## 当前这一句是否在等玩家推进（离场 / 出场动画期间为 false）
var _waiting_press := false
## 是否已经 `start()` 过（防止 `_ready` 与调用方抢时序）
var _started := false
var _leaving := false
## 当前这句的控制含义（`_parse_line()` 的结果）
var _line := {}
## 当前这句要覆盖的嘴型贴图（没有就是 null）
var _mouth_texture: Texture2D = null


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
	## 出场动画（原版 `PlayReanim("anim_enter", PLAY_ONCE_AND_HOLD, 0, 24.0)`）
	_animator.sleeping = true
	if not _animator.play(ANIM_ENTER, false, RATE_ENTER / REANIM_FPS):
		## 没有出场动画时直接站到 idle，别让整段对话卡住
		_animator.sleeping = false
		_play_idle()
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
	## 手动推进：戴夫的眨眼 / 表情覆盖要压在动画每帧写的 `visible` / `texture` 之后
	_animator = DaveAnimator.new()
	_animator.name = "Body"
	add_child(_animator)
	if not _animator.setup_scene(REANIM_SCENE, "CrazyDave", true):
		_animator.queue_free()
		_animator = null
		return
	_animator.animation_finished.connect(_on_anim_finished)
	_animator.setup_blink(RATE_BLINK / REANIM_FPS,
			randf_range(BLINK_MIN_SECONDS, BLINK_MAX_SECONDS))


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
	if anim_name == ANIM_ENTER:
		## 出场结束：原版进 `anim_idle` 循环（12 fps），这时才开始眨眼
		_animator.sleeping = false
		_play_idle()
		_show_line(0)
	elif anim_name == ANIM_LEAVE:
		finished.emit()
		queue_free()
	elif TALK_ANIMS.has(anim_name):
		## 说话播一次停在末帧，这时才贴表情（原版 idle 分支里的 `Dave_mouths` 覆盖）
		_apply_mouth_override()


## 待机：原版 `PlayReanim("anim_idle", REANIM_LOOP, 20, 12.0)`（12 / 24 = 0.5 倍速）
func _play_idle() -> void:
	_animator.play(ANIM_IDLE, true, RATE_IDLE / REANIM_FPS)


func _show_line(index: int) -> void:
	if index < 0 or index >= _lines.size():
		_finish_dialog()
		return
	_index = index
	var raw: Dictionary = _lines[index]
	var hold := bool(raw.get("hold", false))
	_line = _parse_line(String(raw.get("text", "")))
	_mouth_texture = null
	var mouth_tag := String(_line.get("mouth", ""))
	if MOUTH_TEXTURES.has(mouth_tag):
		_mouth_texture = AssetRegistry.get_texture(MOUTH_TEXTURES[mouth_tag])
	if _label != null:
		_label.text = String(_line["text"])
	## `{NO_CLICK}`：原版不画「点击继续」（1-5 用不到，留给后面的关卡）；
	## `hold` 那几句由宿主接管（报价框），同样不画
	if _click_label != null:
		_click_label.visible = not _line.get("no_click", false) and not hold
	if _bubble != null:
		_bubble.show()
	if _press_panel != null:
		_press_panel.show()
	## `hold` 不加 `_waiting_press`：点击 / 空格都推不动，等宿主调 `resume_after_hold()`
	_waiting_press = not hold
	_hold_index = index if hold else -1
	## `{SHOW_WALLNUT}`：这一句才把坚果举到手里，下一句收掉（原版 `CrazyDaveDoneHanding()`）
	if _line.get("wallnut", false):
		_show_wallnut()
	else:
		_hide_wallnut()
	_play_talk()
	_play_voice()
	var event_name := StringName(raw.get("event", &""))
	if event_name != &"":
		talk_event.emit(event_name)
	if hold:
		hold_reached.emit(index)


## 宿主处理完 `hold` 那一句后调用：把 [param extra_lines] 插到当前句之后，接着往下念。
## 决定「同意 / 拒绝」的分支台词由宿主拼好传进来，本类不关心语义。
func resume_after_hold(extra_lines: Array = []) -> void:
	if _hold_index < 0 or _hold_index != _index:
		return
	_hold_index = -1
	if not extra_lines.is_empty():
		var merged: Array = _lines.slice(0, _index + 1)
		merged.append_array(extra_lines)
		merged.append_array(_lines.slice(_index + 1))
		_lines = merged
	_show_line(_index + 1)


## 把一句原文拆成「显示文本 + 控制含义」
##
## 原版把 `{SCREAM}` / `{MOUTH_BIG_SMILE}` 这类控制词塞在台词里：
## `TodDrawStringWrapped` 画的时候跳过整段 `{...}`，`CrazyDaveTalkMessage` 按词选动作 / 音效，
## 字数也按「花括号之外」的字符数（含空格）算 —— 这里同一口径。
func _parse_line(raw: String) -> Dictionary:
	var tags: Array[String] = []
	var shown := ""
	var count := 0
	var i := 0
	var length := raw.length()
	while i < length:
		var ch := raw[i]
		if ch == "{":
			var close := raw.find("}", i + 1)
			if close < 0:
				shown += ch
				count += 1
				i += 1
				continue
			var tag := raw.substr(i + 1, close - i - 1)
			if tag == "PLAYER_NAME":
				## 原版 `TodReplaceString` 的替换项：直接写进正文，字数也跟着算
				var user_name := _player_name()
				shown += user_name
				count += user_name.length()
			else:
				tags.append(tag)
			i = close + 1
			continue
		shown += ch
		count += 1
		i += 1
	var parsed := {"text": shown, "count": count}
	for tag in tags:
		match tag:
			"SCREAM":
				parsed["scream"] = true
			"SCREAM2":
				parsed["scream2"] = true
			"SHAKE":
				parsed["shake"] = true
			"HANDING":
				parsed["handing"] = true
			"SHOW_WALLNUT":
				parsed["wallnut"] = true
				parsed["handing"] = true
			"NO_SOUND":
				parsed["no_sound"] = true
			"NO_CLICK":
				parsed["no_click"] = true
			"SHORT_SOUND":
				parsed["short_sound"] = true
			_:
				if MOUTH_TEXTURES.has(tag):
					parsed["mouth"] = tag
	return parsed


## 原版 `{PLAYER_NAME}` 的取值：当前用户名；没有用户档案时用「玩家」
func _player_name() -> String:
	var profile := UserManager.get_current_profile()
	return profile.name if profile != null else PLACEHOLDER_PLAYER_NAME


## 按原版口径挑说话动作：带手持 → `anim_talk_handing` 循环；`{SHAKE}` → `anim_crazy`；
## `{SCREAM}` → smalltalk、`{SCREAM2}` → mediumtalk；其余按字数档 —— 都「播一次停在末帧」
func _play_talk() -> void:
	if _animator == null:
		return
	var speed := RATE_TALK / REANIM_FPS
	if _line.get("handing", false):
		_animator.play(ANIM_TALK_HANDING, true, speed)
		return
	if _line.get("shake", false):
		_animator.play(ANIM_CRAZY, false, speed, 0.0, TALK_BLEND_SECONDS)
		return
	if _line.get("scream", false):
		_animator.play(ANIM_SMALLTALK, false, speed, 0.0, TALK_BLEND_SECONDS)
		return
	if _line.get("scream2", false):
		_animator.play(ANIM_MEDIUMTALK, false, speed, 0.0, TALK_BLEND_SECONDS)
		return
	var count := int(_line.get("count", 0))
	if count < TALK_MEDIUM_CHARS:
		_animator.play(ANIM_SMALLTALK, false, speed, 0.0, TALK_BLEND_SECONDS)
	elif count < TALK_LONG_CHARS:
		_animator.play(ANIM_MEDIUMTALK, false, speed, 0.0, TALK_BLEND_SECONDS)
	else:
		_animator.play(ANIM_BLAHBLAH, false, speed, 0.0, TALK_BLEND_SECONDS)


## 音效照原版 `CrazyDaveTalkMessage()` 的分支：`{SHOW_WALLNUT}` → scream2，
## `{HANDING}` 里 `{SHORT_SOUND}` / `{SCREAM}` / 默认 long，`{SHAKE}` → crazy，
## 其余按字数档在 short / long / extralong 三套里随机挑一条（原版 foley 各带 3 个变体）
func _play_voice() -> void:
	if _line.get("no_sound", false):
		return
	var stream: AudioStream = null
	if _line.get("wallnut", false):
		stream = AssetRegistry.get_audio("res://pak/sounds/crazydavescream2.ogg")
	elif _line.get("handing", false):
		if _line.get("short_sound", false):
			stream = AssetRegistry.get_audio("res://pak/sounds/crazydaveshort%d.ogg" % randi_range(1, 3))
		elif _line.get("scream", false):
			stream = AssetRegistry.get_audio("res://pak/sounds/crazydavescream.ogg")
		else:
			stream = AssetRegistry.get_audio("res://pak/sounds/crazydavelong%d.ogg" % randi_range(1, 3))
	elif _line.get("shake", false):
		stream = AssetRegistry.get_audio("res://pak/sounds/crazydavecrazy.ogg")
	elif _line.get("scream", false):
		stream = AssetRegistry.get_audio("res://pak/sounds/crazydavescream.ogg")
	elif _line.get("scream2", false):
		stream = AssetRegistry.get_audio("res://pak/sounds/crazydavescream2.ogg")
	else:
		var count := int(_line.get("count", 0))
		var folder := "short" if count < TALK_MEDIUM_CHARS \
				else ("long" if count < TALK_LONG_CHARS else "extralong")
		stream = AssetRegistry.get_audio("res://pak/sounds/crazydave%s%d.ogg" % [folder, randi_range(1, 3)])
	if stream != null:
		SoundManager.play_sfx_with_pool(stream)


## 说话播完才贴表情：原版 idle 时按 `{MOUTH_*}` 给 `Dave_mouths` 设置覆盖图
func _apply_mouth_override() -> void:
	if _mouth_texture == null or _animator == null:
		return
	var mouths := _animator.get_sprite(&"Dave_mouths")
	if mouths != null:
		mouths.texture = _mouth_texture


## 举起坚果（原版 `{SHOW_WALLNUT}` 分支：`anim_talk_handing` + 手部轨道挂坚果，缩放 1.2）
func _show_wallnut() -> void:
	if _wallnut != null:
		return
	_wallnut = ReanimAnimator.new()
	_wallnut.name = "HeldWallnut"
	add_child(_wallnut)
	if not _wallnut.setup_scene(WALLNUT_SCENE, "Wallnut"):
		_wallnut.queue_free()
		_wallnut = null
		return
	_wallnut.position = WALLNUT_POSITION
	_wallnut.scale = Vector2.ONE * WALLNUT_SCALE
	## 原版举着坚果时坚果 `anim_idle` 走 12 fps
	if not _wallnut.play(WALLNUT_ANIM, true, RATE_TALK / REANIM_FPS):
		_wallnut.queue_free()
		_wallnut = null


func _hide_wallnut() -> void:
	if _wallnut == null:
		return
	_wallnut.queue_free()
	_wallnut = null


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
		## 停在 `hold` 那句（宿主弹框）时不要把回车 / 空格吃掉，否则框上的
		## 「回车 = 是」收不到按键
		if not _waiting_press:
			return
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
	_hold_index = -1
	_hide_wallnut()
	if _bubble != null:
		_bubble.hide()
	if _press_panel != null:
		_press_panel.hide()
	## 离场：原版 `PlayReanim("anim_leave", PLAY_ONCE_AND_HOLD, 20, 24.0)`
	if _animator == null or not _animator.play(ANIM_LEAVE, false, RATE_LEAVE / REANIM_FPS):
		finished.emit()
		queue_free()


## 戴夫的角色播放器：手动推进 + 每帧游标之后的眨眼 / 眼睑覆盖
##
## 为什么手动推进：待机 / 说话动画每帧都会写 `Dave_eye.visible` / `Dave_blink.visible`，
## 眨眼要在这些写入之后覆盖，否则会闪一帧。
class DaveAnimator extends ReanimAnimator:
	## 原版 `anim_blink` 的贴图帧（时间已按 24 fps 烘进 `.tres`）
	var blink_textures: Array = []
	## `Dave_blink:visible` 的关键帧
	var blink_visible: Array = []
	## `Dave_blink` 这段动画的时长（烘进 `.tres` 的秒数）与播放倍速
	var blink_length := 0.0
	var blink_speed := 1.0
	## 距离下一次眨眼还剩几秒；`blink_time < 0` 表示没在眨
	var blink_wait := 0.0
	var blink_time := -1.0
	## 出场 / 离场期间不眨眼（原版只在 IDLING / TALKING 状态数眨眼计时）
	var sleeping := true
	## 眼睑相对 `Dave_head` 的固定偏移（原版眨眼 reanim 是挂在 `Dave_head` 上的）
	var blink_offset := Vector2.ZERO

	var _head: Sprite2D = null
	var _blink: Sprite2D = null


	## 取出眨眼动画的贴图 / 可见性 / 眼睑坐标关键帧，并让眼睑节点压到 `Dave_head` 之上
	##
	## 原版 `anim_blink` 只动 `dave_blink` 一条轨道（盖住头贴图里那只眼），挂在 `Dave_head`
	## 上跟着头动；R2GA 把坐标烘成绝对值，这里减去同一姿势的 `Dave_head` 位置，还原成偏移。
	func setup_blink(speed: float, first_wait: float) -> void:
		blink_speed = speed
		blink_wait = first_wait
		_head = get_sprite(&"Dave_head")
		_blink = get_sprite(&"Dave_blink")
		if _head == null or _blink == null:
			Log.warn("BattleCrazyDave：角色里没有头 / 眼睑节点，跳过眨眼")
			return
		## 场景是扁平结构（Sprite2D 都挂在根下），眼睑要排在头之后才画得上去
		var body := _blink.get_parent()
		if body != null:
			body.move_child(_blink, _head.get_index() + 1)
		_blink.visible = false

		var anim := get_animation(&"CrazyDave_blink")
		if anim == null:
			Log.warn("BattleCrazyDave：角色里没有 CrazyDave_blink 动作，跳过眨眼")
			return
		blink_length = anim.length
		var blink_pos := Vector2.ZERO
		var head_pos := Vector2.ZERO
		for i in anim.get_track_count():
			var path := String(anim.track_get_path(i))
			if path == "Dave_blink:texture":
				for k in anim.track_get_key_count(i):
					blink_textures.append({
						"time": anim.track_get_key_time(i, k),
						"texture": anim.track_get_key_value(i, k),
					})
			elif path == "Dave_blink:visible":
				for k in anim.track_get_key_count(i):
					blink_visible.append({
						"time": anim.track_get_key_time(i, k),
						"visible": bool(anim.track_get_key_value(i, k)),
					})
			elif path == "Dave_blink:position":
				blink_pos = anim.track_get_key_value(i, anim.track_get_key_count(i) - 1)
			elif path == "Dave_head:position":
				head_pos = anim.track_get_key_value(i, anim.track_get_key_count(i) - 1)
		blink_offset = blink_pos - head_pos


	func _process(delta: float) -> void:
		super._process(delta)
		_tick_blink(delta)


	func _tick_blink(delta: float) -> void:
		if _blink == null or _head == null or blink_length <= 0.0:
			return
		if sleeping:
			if _blink.visible:
				_blink.visible = false
			return
		if blink_time >= 0.0:
			blink_time += delta * blink_speed
			if blink_time >= blink_length:
				blink_time = -1.0
				blink_wait = randf_range(BLINK_MIN_SECONDS, BLINK_MAX_SECONDS)
				_blink.visible = false
				return
			_apply_blink_frame(blink_time)
			return
		blink_wait -= delta
		if blink_wait <= 0.0:
			blink_time = 0.0
			_apply_blink_frame(0.0)


	## 眼睑跟着头走：位置 = 头当前位置 + 原版偏移，缩放 / 旋转也跟头
	func _apply_blink_frame(time: float) -> void:
		var texture: Texture2D = null
		for entry in blink_textures:
			if float(entry["time"]) <= time:
				texture = entry["texture"] as Texture2D
		var shown := false
		for entry in blink_visible:
			if float(entry["time"]) <= time:
				shown = bool(entry["visible"])
		if texture == null:
			shown = false
		_blink.texture = texture
		_blink.position = _head.position + blink_offset
		_blink.rotation = _head.rotation
		_blink.scale = _head.scale
		_blink.skew = _head.skew
		_blink.self_modulate = _head.self_modulate
		_blink.visible = shown
