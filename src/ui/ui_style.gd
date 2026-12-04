class_name UiStyle
extends RefCounted
## 自制 UI 的统一样式工厂（静态方法，跨界面复用）
##
## 项目里没有 Theme 资源（`docs/模块/主菜单.md` 记了「没搬 Dream 的 pvz_theme.tres」），
## 自制面板一律用 `StyleBoxFlat` + `theme_override_*` 现场拼。这里把「半透明黑底 /
## 白色边框 / 白字 / 圆角矩形」这一套集中成常量与工厂，改风格只改本文件。
##
## 用法：`UiStyle.make_button("确定")` / `UiStyle.panel_box()` / `UiStyle.label("标题", 26)`
## 字体取 `assets/fonts/方正少儿_GBK.ttf`，走 `AssetRegistry`（红线：不写裸 `load()`）。

#region 配色
## 正文白字
const TEXT := Color(1.0, 1.0, 1.0, 1.0)
## 次要说明文字（半透明白）
const TEXT_MUTED := Color(1.0, 1.0, 1.0, 0.62)
## 等待玩家按键时的提示色
const TEXT_CAPTURING := Color(1.0, 0.92, 0.45, 1.0)
## 面板底：半透明黑
const PANEL_BG := Color(0.0, 0.0, 0.0, 0.75)
## 面板边框：白
const PANEL_BORDER := Color(1.0, 1.0, 1.0, 0.9)
## 未选中页签的底色 / 边框
const TAB_BG := Color(0.0, 0.0, 0.0, 0.45)
const TAB_BORDER := Color(1.0, 1.0, 1.0, 0.45)
## 按钮三态
const BUTTON_BG := Color(0.0, 0.0, 0.0, 0.4)
const BUTTON_BG_HOVER := Color(1.0, 1.0, 1.0, 0.14)
const BUTTON_BG_PRESSED := Color(1.0, 1.0, 1.0, 0.26)
#endregion

#region 尺寸
const FONT_PATH := "res://assets/fonts/方正少儿_GBK.ttf"
const FONT_SIZE := 18
const FONT_SIZE_SMALL := 14
const FONT_SIZE_SECTION := 20
const FONT_SIZE_TITLE := 26
const RADIUS := 12
const BUTTON_RADIUS := 8
const BORDER_WIDTH := 2
#endregion


#region 字体与文字
## 自绘图标缓存：勾选框图标每帧重画没必要，按「勾选 / 未勾选」各存一份
static var _check_icons: Dictionary = {}


## 统一字体（AssetRegistry 里有缓存，重复取不会重复加载）
static func font() -> Font:
	return AssetRegistry.get_font(FONT_PATH)


## 一个套好字体 / 字号 / 颜色的 Label
static func label(text: String, font_size: int = FONT_SIZE, color: Color = TEXT) -> Label:
	var node := Label.new()
	node.text = text
	node.add_theme_color_override("font_color", color)
	node.add_theme_font_size_override("font_size", font_size)
	var face := font()
	if face != null:
		node.add_theme_font_override("font", face)
	return node


## 一条 1px 白色分隔线（颜色靠 alpha 调淡）
static func divider(alpha: float = 0.22) -> ColorRect:
	var line := ColorRect.new()
	line.color = Color(1.0, 1.0, 1.0, alpha)
	line.custom_minimum_size = Vector2(0.0, 1.0)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return line
#endregion


#region StyleBox
## 圆角矩形：半透明底 + 可选边框
static func box(bg: Color, radius: int = RADIUS, border: Color = PANEL_BORDER,
		border_width: int = BORDER_WIDTH, padding: float = 0.0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.set_corner_radius_all(radius)
	style.set_border_width_all(border_width)
	style.border_color = border
	if padding > 0.0:
		style.set_content_margin_all(padding)
	style.anti_aliasing = true
	return style


## 面板主体：半透明黑 + 白边 + 圆角 + 内边距
static func panel_box(padding: float = 18.0) -> StyleBoxFlat:
	var style := box(PANEL_BG, RADIUS, PANEL_BORDER, BORDER_WIDTH, padding)
	style.shadow_color = Color(0.0, 0.0, 0.0, 0.35)
	style.shadow_size = 8
	style.shadow_offset = Vector2(0.0, 3.0)
	return style


## 页签：左侧贴住面板 → 左边两角不圆、左边框为 0，看起来和面板连成一体
static func tab_box(active: bool, hover: bool = false) -> StyleBoxFlat:
	var bg := PANEL_BG if active else TAB_BG
	var border := PANEL_BORDER if active else (Color(1.0, 1.0, 1.0, 0.75) if hover else TAB_BORDER)
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.corner_radius_top_left = 0
	style.corner_radius_bottom_left = 0
	style.corner_radius_top_right = RADIUS
	style.corner_radius_bottom_right = RADIUS
	style.border_width_left = 0
	style.border_width_top = BORDER_WIDTH
	style.border_width_right = BORDER_WIDTH
	style.border_width_bottom = BORDER_WIDTH
	style.border_color = border
	style.content_margin_left = 10.0
	style.content_margin_right = 12.0
	style.content_margin_top = 8.0
	style.content_margin_bottom = 8.0
	style.anti_aliasing = true
	return style


## 小圆角按钮底
static func button_box(bg: Color) -> StyleBoxFlat:
	var style := box(bg, BUTTON_RADIUS, Color(1.0, 1.0, 1.0, 0.7), 1, 0.0)
	style.content_margin_left = 14.0
	style.content_margin_right = 14.0
	style.content_margin_top = 6.0
	style.content_margin_bottom = 6.0
	return style
#endregion


#region 常用控件
## 白字按钮（三态都是白字，靠底色区分）
static func make_button(text: String, min_width: float = 0.0) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	if min_width > 0.0:
		button.custom_minimum_size = Vector2(min_width, 0.0)
	button.add_theme_font_size_override("font_size", FONT_SIZE)
	var face := font()
	if face != null:
		button.add_theme_font_override("font", face)
	for key: String in ["font_color", "font_hover_color", "font_pressed_color",
			"font_focus_color", "font_disabled_color"]:
		button.add_theme_color_override(key, TEXT)
	button.add_theme_stylebox_override("normal", button_box(BUTTON_BG))
	button.add_theme_stylebox_override("hover", button_box(BUTTON_BG_HOVER))
	button.add_theme_stylebox_override("pressed", button_box(BUTTON_BG_PRESSED))
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return button


## 白字勾选框（开关型设置项）
##
## 图标自绘：引擎默认主题的空方框在面板暗底上几乎看不见（等于没控件），
## 这里画一个 18px 的白边方框 —— **关闭状态也始终有边框**，勾选后再叠一个对勾。
static func make_check_box(text: String) -> CheckBox:
	var check := CheckBox.new()
	check.text = text
	check.focus_mode = Control.FOCUS_NONE
	check.add_theme_font_size_override("font_size", FONT_SIZE)
	var face := font()
	if face != null:
		check.add_theme_font_override("font", face)
	for key: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		check.add_theme_color_override(key, TEXT)
	check.add_theme_icon_override("unchecked", check_box_icon(false))
	check.add_theme_icon_override("checked", check_box_icon(true))
	return check


## 勾选框图标（18×18，带缓存）：白边方框 + 可选对勾
##
## 不用 `UiStyle.box()` 那种 StyleBox：`CheckBox` 的方框是 icon 画的，
## 主题里的 stylebox 只当背景，改边框改不到它。
static func check_box_icon(checked: bool) -> ImageTexture:
	var key := "checked" if checked else "unchecked"
	if _check_icons.has(key):
		return _check_icons[key]
	var side := 18
	var img := Image.create_empty(side, side, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	## 边框 2px：勾选时略亮，未勾选也留边（否则暗底上看不见控件）
	var border := Color(1.0, 1.0, 1.0, 0.95 if checked else 0.75)
	for i in side:
		for t in 2:
			img.set_pixel(i, t, border)
			img.set_pixel(i, side - 1 - t, border)
			img.set_pixel(t, i, border)
			img.set_pixel(side - 1 - t, i, border)
	if checked:
		_paint_line(img, Vector2i(4, 9), Vector2i(8, 12), TEXT)
		_paint_line(img, Vector2i(8, 12), Vector2i(13, 5), TEXT)
	var tex := ImageTexture.create_from_image(img)
	_check_icons[key] = tex
	return tex


## 在 Image 上画 2px 粗的线（Bresenham + 每点 2×2）
static func _paint_line(img: Image, from: Vector2i, to: Vector2i, color: Color) -> void:
	var dx := absi(to.x - from.x)
	var dy := -absi(to.y - from.y)
	var sx := 1 if from.x < to.x else -1
	var sy := 1 if from.y < to.y else -1
	var err := dx + dy
	var point := from
	while true:
		_paint_dot(img, point, color)
		if point == to:
			break
		var doubled := err * 2
		if doubled >= dy:
			err += dy
			point.x += sx
		if doubled <= dx:
			err += dx
			point.y += sy


static func _paint_dot(img: Image, point: Vector2i, color: Color) -> void:
	for ox in 2:
		for oy in 2:
			var x := point.x + ox
			var y := point.y + oy
			if x >= 0 and y >= 0 and x < img.get_width() and y < img.get_height():
				img.set_pixel(x, y, color)


## 白字滑条（数值型设置项）
static func make_slider(min_value: float, max_value: float, step: float) -> HSlider:
	var slider := HSlider.new()
	slider.min_value = min_value
	slider.max_value = max_value
	slider.step = step
	slider.focus_mode = Control.FOCUS_NONE
	slider.custom_minimum_size = Vector2(160.0, 0.0)
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return slider


## 白字下拉框（选项型设置项）；候选项在返回的按钮上用 `add_item()` 补也行
##
## 弹出列表走引擎默认主题（深色底 + 亮字），不单独覆盖：`PopupMenu` 的配色在
## `OptionButton` 上改不动，硬套本项目样式反而会出现「暗底暗字」。
static func make_option_button(items: PackedStringArray = PackedStringArray()) -> OptionButton:
	var option := OptionButton.new()
	option.focus_mode = Control.FOCUS_NONE
	option.custom_minimum_size = Vector2(160.0, 0.0)
	option.add_theme_font_size_override("font_size", FONT_SIZE)
	var face := font()
	if face != null:
		option.add_theme_font_override("font", face)
	for key: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		option.add_theme_color_override(key, TEXT)
	option.add_theme_stylebox_override("normal", button_box(BUTTON_BG))
	option.add_theme_stylebox_override("hover", button_box(BUTTON_BG_HOVER))
	option.add_theme_stylebox_override("pressed", button_box(BUTTON_BG_PRESSED))
	option.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	for item: String in items:
		option.add_item(item)
	return option


## 白字单行输入框（文本型设置项）；`placeholder` 为空就不显示占位文案
static func make_line_edit(text: String, placeholder: String = "") -> LineEdit:
	var edit := LineEdit.new()
	edit.text = text
	edit.placeholder_text = placeholder
	edit.custom_minimum_size = Vector2(200.0, 0.0)
	edit.add_theme_font_size_override("font_size", FONT_SIZE)
	var face := font()
	if face != null:
		edit.add_theme_font_override("font", face)
	edit.add_theme_color_override("font_color", TEXT)
	edit.add_theme_color_override("font_placeholder_color", TEXT_MUTED)
	edit.add_theme_color_override("font_selected_color", TEXT)
	edit.add_theme_color_override("caret_color", TEXT)
	edit.add_theme_color_override("selection_color", Color(1.0, 1.0, 1.0, 0.25))
	edit.add_theme_stylebox_override("normal", box(BUTTON_BG, BUTTON_RADIUS, TAB_BORDER, 1, 8.0))
	edit.add_theme_stylebox_override("focus", box(BUTTON_BG_HOVER, BUTTON_RADIUS, PANEL_BORDER, 1, 8.0))
	return edit
#endregion
