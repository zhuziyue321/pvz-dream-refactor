class_name HouseNameNotice
extends Control
## 进关的「{用户名}的房子」白字（原版 `MessageWidget` 的 `MESSAGE_STYLE_HOUSE_NAME` 档）。
##
## 出现时机与文案照 `../stabledecompile-master/Lawn/CutScene.cpp` 的 `CutScene::StartLevelIntro()`：
## 过场一开始就 `DisplayAdvice(名字 + 房子/后院/屋顶, HOUSE_NAME)`，名字是当前用户（`{PLAYER}`）。
## 文案与场地后缀由宿主拼好传进来，本类只管「摆在哪、长什么样、怎么淡出」。
##
## 落点照 `MessageWidget::Draw()` 的 HOUSE_NAME 分支（`GetFont()` / `Draw()`）：
##   · `aPosX = BOARD_WIDTH / 2`、`aPosY = 550`；
##     绘制矩形 `aRect = (aPosX - mBoard->mX - BOARD_WIDTH/2, aPosY - ascent, BOARD_WIDTH, BOARD_HEIGHT)`。
##     原版 `Board` 这个控件是按 `mBoard->mX` 平移画的，这个 `-mBoard->mX` 正好把平移抵掉 →
##     文字钉在**屏幕**上（原版屏幕宽就是 800，等于整屏水平居中），镜头右移看僵尸时字不动。
##     所以本类挂在 `UILayer`（CanvasLayer 10，屏幕坐标），**不要**挂世界层。
##   · `TodDrawStringWrapped` 的基线 = 框顶 + `ascent - ascentPadding`，框顶又是 `aPosY - ascent`，
##     所以基线 = `550 - ascentPadding`；`HouseofTerror28.txt` 里 `LayerSetAscentPadding = 3` → **547**。
##   · 字体 `FONT_HOUSEOFTERROR28`：`pak/data/HouseofTerror28.png` 是白色字芯 + 约 3px 黑描边、
##     黑边在右下再多出约 (2,3)（`<A>` 字模实测：上 3 / 下 6 / 左 3 / 右 5）。位图字本工程没接
##     （转换口径见 `docs/模块/关卡1-1.md`），这里用 `方正少儿_GBK` 28 号 + 3px 黑描边 +
##     偏移 (2,3) 的黑色副本复刻同一观感（`Shadow` 节点先画、`Text` 压在上面）。
##     `Shadow` 自己也带 3px 黑描边：不加的话副本整块落在 `Text` 的描边范围内（2,3 < 3），
##     等于没画，下 / 右就只剩 3px 而不是字模实测的 6 / 5。
##
## 时长：原版 `mDuration = 250` tick（100 tick = 1 秒 → 2.5 秒），
## 显示期 `aColor.mAlpha = ClampInt(mDuration * 15, 0, 255)` → 只剩最后 17 tick（0.17 秒）在淡出。

## 文字基线（原版 `aPosY = 550` 再减 `ascentPadding = 3`，见 `HouseofTerror28.txt`）
const BASELINE_Y := 547.0
## 第二行（生存模式「N面旗帜完成」）的基线：原版 `aPosY + 26` = 576
const SUB_BASELINE_Y := 576.0
## 黑色副本相对白字的偏移（原版字模的黑边在右下更厚）
const SHADOW_OFFSET := Vector2(2.0, 3.0)
## 显示总时长（原版 `SetLabel()` 的 `mDuration = 250` tick）
const SHOW_SECONDS := 2.5
## 末尾淡出时长（原版 `mDuration * 15` 从 255 降到 0 的那 17 tick）
const FADE_SECONDS := 0.17
## 层级：在阳光（世界层 `Sun.Z_INDEX` = 4002）与卡槽栏（`HudLayer` -1）之上，
## 在跟手光标（`HandSystem` 4092）与全屏面板（`Overlay` 4096）之下
## （原版 `DrawUITop()` 里先 `mAdvice->Draw()`，再画 `mCursorObject`）
const Z_INDEX := 4091

var _text_label: Label = null
var _shadow_label: Label = null
var _sub_label: Label = null

var _tween: Tween = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	## 横向铺满视口（.tscn 里 anchor_left/right = 0/1）+ 居中对齐 = 原版以屏幕中线为轴
	z_index = Z_INDEX
	## 初始隐藏写在 `.tscn` 里，这里不要再 `hide()`：宿主可能在本节点 `_ready` 之前就调了
	## `show_house_name()`（`add_child()` 之后立刻调），那一下会被 `_ready` 里的 hide 抹掉
	_ensure_labels()
	_layout()


## 子 Label 惰性取（宿主可能在 `_ready` 之前就调 `show_house_name()`，那时 `@onready` 还是 null）
func _ensure_labels() -> void:
	if _text_label == null:
		_text_label = get_node_or_null("Text") as Label
	if _shadow_label == null:
		_shadow_label = get_node_or_null("Shadow") as Label
	if _sub_label == null:
		_sub_label = get_node_or_null("Sub") as Label


## 按字体度量把一行字摆到原版基线上（Label 没有基线对齐，只能从框顶反推）
func _layout() -> void:
	_ensure_labels()
	if _text_label == null or _shadow_label == null:
		return
	var font := _text_label.get_theme_font("font")
	if font == null:
		return
	var font_size := _text_label.get_theme_font_size("font_size")
	var ascent := font.get_ascent(font_size)
	var line_height := ascent + font.get_descent(font_size)
	offset_top = BASELINE_Y - ascent
	offset_bottom = offset_top + line_height
	_text_label.offset_left = 0.0
	_text_label.offset_right = 0.0
	_text_label.offset_top = 0.0
	_text_label.offset_bottom = line_height
	_shadow_label.offset_left = SHADOW_OFFSET.x
	_shadow_label.offset_right = SHADOW_OFFSET.x
	_shadow_label.offset_top = SHADOW_OFFSET.y
	_shadow_label.offset_bottom = SHADOW_OFFSET.y + line_height
	## 第二行（生存模式）：原版 `TodDrawString(aPosY + 26, FONT_HOUSEOFTERROR16)`，
	## 屏幕居中、色 `(224, 187, 62)`，跟着主行的 alpha 一起淡出
	if _sub_label != null:
		var sub_font := _sub_label.get_theme_font("font")
		if sub_font != null:
			var sub_size := _sub_label.get_theme_font_size("font_size")
			var sub_ascent := sub_font.get_ascent(sub_size)
			var sub_top := SUB_BASELINE_Y - sub_ascent - offset_top
			_sub_label.offset_left = 0.0
			_sub_label.offset_right = 0.0
			_sub_label.offset_top = sub_top
			_sub_label.offset_bottom = sub_top + sub_ascent + sub_font.get_descent(sub_size)


## 显示一句房屋名（空串 = 不显示）；[param sub_text] 是第二行的生存旗数，留空就不画
func show_house_name(text: String, sub_text: String = "") -> void:
	if text.is_empty():
		hide()
		return
	_ensure_labels()
	if _text_label == null or _shadow_label == null:
		return
	_layout()
	_text_label.text = text
	_shadow_label.text = text
	if _sub_label != null:
		_sub_label.text = sub_text
		_sub_label.visible = not sub_text.is_empty()
	modulate.a = 1.0
	show()
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = create_tween()
	_tween.tween_interval(SHOW_SECONDS - FADE_SECONDS)
	_tween.tween_property(self, "modulate:a", 0.0, FADE_SECONDS)
	_tween.tween_callback(hide)


func _exit_tree() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = null
