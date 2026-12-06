class_name HouseNameNotice
extends Label
## 进关的「{用户名}的房子」白字（原版 `MessageWidget` 的 `MESSAGE_STYLE_HOUSE_NAME` 档）。
##
## 出现时机与文案照 `../stabledecompile-master/Lawn/CutScene.cpp` 的 `CutScene::StartLevelIntro()`：
## 过场一开始就 `DisplayAdvice(名字 + 房子/后院/屋顶, HOUSE_NAME)`，名字是当前用户（`{PLAYER}`）。
## 文案与场地后缀由宿主拼好传进来，本类只管「摆在哪、怎么淡出」。
##
## 落点照 `MessageWidget::Draw()` 的 HOUSE_NAME 分支：
##   · `aPosX = BOARD_WIDTH / 2` → 棋盘水平居中；
##   · `aPosY = 550` 是**基线**（原版 `aRect.y = aPosY - aFont->mAscent` 反推框顶）；
##   · 字体 `FONT_HOUSEOFTERROR28`、白色、无描边（原版只在 CONTINUUMBOLD14 档加描边字）。
## 原版把它画在棋盘坐标系里（`aRect.x = -mBoard->mX`），所以镜头平移时字跟着草坪走 ——
## 本类因此挂在世界层（`SunLayer`）下，坐标 = 原版 800x600 棋盘坐标。
##
## 时长：原版 `mDuration = 250` tick（100 tick = 1 秒 → 2.5 秒），
## 显示期 `aColor.mAlpha = ClampInt(mDuration * 15, 0, 255)` → 只剩最后 17 tick（0.17 秒）在淡出。

## 原版 `BOARD_WIDTH`：Label 拉满这个宽度，靠自身居中对齐把字摆在棋盘中心
const BOARD_WIDTH := 800.0
## 文字基线（原版 `MessageWidget::Draw()` 的 `aPosY = 550`）
const BASELINE_Y := 550.0
## 显示总时长（原版 `SetLabel()` 的 `mDuration = 250` tick）
const SHOW_SECONDS := 2.5
## 末尾淡出时长（原版 `mDuration * 15` 从 255 降到 0 的那 17 tick）
const FADE_SECONDS := 0.17
## 画在阳光（`Sun.Z_INDEX` = 4002）之上：原版 `mAdvice->Draw()` 排在 `Coin` 之后
const Z_INDEX := 4090

var _tween: Tween = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = Z_INDEX
	hide()
	_layout()


## 按字体度量把 Label 摆到原版基线上（Label 没有基线对齐，只能从框顶反推）
func _layout() -> void:
	var font := get_theme_font("font")
	if font == null:
		return
	var font_size := get_theme_font_size("font_size")
	var ascent := font.get_ascent(font_size)
	position = Vector2(0.0, BASELINE_Y - ascent)
	size = Vector2(BOARD_WIDTH, ascent + font.get_descent(font_size))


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
