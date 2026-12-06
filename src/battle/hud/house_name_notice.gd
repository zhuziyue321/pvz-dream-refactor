class_name HouseNameNotice
extends Label
## 进关的「{用户名}的房子」白字（原版 `MessageWidget` 的 `MESSAGE_STYLE_HOUSE_NAME` 档）。
##
## 出现时机与文案照 `../stabledecompile-master/Lawn/CutScene.cpp` 的 `CutScene::StartLevelIntro()`：
## 过场一开始就 `DisplayAdvice(名字 + 房子/后院/屋顶, HOUSE_NAME)`，名字是当前用户（`{PLAYER}`）。
## 文案与场地后缀由宿主拼好传进来，本类只管「摆在哪、怎么淡出」。
##
## 落点照 `MessageWidget::Draw()` 的 HOUSE_NAME 分支（`GetFont()` / `Draw()`）：
##   · `aPosX = BOARD_WIDTH / 2`、`aPosY = 550`（`aPosY` 是**基线**：原版 `aRect.y = aPosY - aFont->mAscent`）；
##   · 绘制矩形 `aRect.x = aPosX - mBoard->mX - BOARD_WIDTH/2`，宽 `BOARD_WIDTH`；
##     原版 `Board` 这个控件是按 `mBoard->mX` 平移画的，这个 `-mBoard->mX` 正好把平移抵掉 →
##     文字钉在**屏幕**上（原版屏幕宽就是 800，等于整屏水平居中），镜头右移看僵尸时字不动。
##     所以本类挂在 `UILayer`（CanvasLayer 10，屏幕坐标），**不要**挂世界层。
##   · 字体 `FONT_HOUSEOFTERROR28`、白色、无描边（只有 CONTINUUMBOLD14 档才加描边字）。
##
## 时长：原版 `mDuration = 250` tick（100 tick = 1 秒 → 2.5 秒），
## 显示期 `aColor.mAlpha = ClampInt(mDuration * 15, 0, 255)` → 只剩最后 17 tick（0.17 秒）在淡出。

## 文字基线（原版 `MessageWidget::Draw()` 的 `aPosY = 550`）
const BASELINE_Y := 550.0
## 显示总时长（原版 `SetLabel()` 的 `mDuration = 250` tick）
const SHOW_SECONDS := 2.5
## 末尾淡出时长（原版 `mDuration * 15` 从 255 降到 0 的那 17 tick）
const FADE_SECONDS := 0.17
## 层级：在阳光（世界层 `Sun.Z_INDEX` = 4002）与卡槽栏（`HudLayer` -1）之上，
## 在跟手光标（`HandSystem` 4092）与全屏面板（`Overlay` 4096）之下
## （原版 `DrawUITop()` 里先 `mAdvice->Draw()`，再画 `mCursorObject`）
const Z_INDEX := 4091

var _tween: Tween = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	## 横向铺满视口（.tscn 里 anchor_left/right = 0/1）+ 居中对齐 = 原版以屏幕中线为轴
	z_index = Z_INDEX
	## 初始隐藏写在 `.tscn` 里，这里不要再 `hide()`：宿主可能在本节点 `_ready` 之前就调了
	## `show_house_name()`（`add_child()` 之后立刻调），那一下会被 `_ready` 里的 hide 抹掉
	_layout()


## 按字体度量把 Label 摆到原版基线上（Label 没有基线对齐，只能从框顶反推）。
##
## 原版 `TodDrawStringWrapped` 的基线 = 框顶 + `GetAscent() - GetAscentPadding()`
## （`TodDrawStringWrappedHelper` 的 `aYOffset`），位图字 `mAscentPadding` 只有 1~2 px，
## 这里直接按 550 当基线（换的字体本来就不同，那 1~2 px 不再复刻）。
func _layout() -> void:
	var font := get_theme_font("font")
	if font == null:
		return
	var font_size := get_theme_font_size("font_size")
	var ascent := font.get_ascent(font_size)
	offset_top = BASELINE_Y - ascent
	offset_bottom = offset_top + ascent + font.get_descent(font_size)


## 显示一句房屋名（空串 = 不显示）
func show_house_name(text: String) -> void:
	if text.is_empty():
		hide()
		return
	self.text = text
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
