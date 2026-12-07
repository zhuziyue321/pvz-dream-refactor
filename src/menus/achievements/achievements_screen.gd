extends Control
## 成就墙（原版 `AchievementsWidget`，实现见 `Lawn/Widget/AchievementsScreen.cpp`）
##
## 版面口径是 **1066x600 的扩图版**（`assets/image/ui/ui_achievements/`）：
##   · 顶部底图 1066x432（AI 扩图切出的墙头 + 第一段泥土，自带「返回」「成就」字样）；
##   · 往下 70 块 1066x225 的 `hole_tile`，从 y = 432 铺到 16182；
##   · 六张联动游戏画（800 宽）在 1066 画布里居中（x = 133）：
##     bookworm 1125 / bejeweled 2250 / chuzzle 4500 / peggle 6750 / pipe 9000 / zuma 11250；
##   · 收尾图 `acheesements_china` 同样 x = 133、y = 墙高 - 225 - 650；
##   · 21 条成就仍按原版 800 坐标（x = 120 / 410、y = 178 + 57 * (i / 2)）整体右移 133
##     → 253 / 543；图标取 pak 里未扩图的 512x256 图集（70x70 一格），缩到 56x56 画，
##     未达成 alpha = 32/255（原版 `SetColor(255,255,255,32)`）；
##   · 左上「返回」热区原版 (120,35,130,80)、高亮 (128,55)，同样 +133；
##     它属于墙头，跟着墙一起滚走 —— 滚下去之后回主菜单用 ESC 或右下角「顶部」按钮；
##   · 右下角石头 / 按钮贴**屏幕**右沿（8px 边距、y = 450）：1066 下在 966，800 下正好回到原版 700。
##
## 墙固定 1066 宽、按视口宽度水平居中：16:9（1066）正好铺满，4:3（800）左右各裁 133 ——
## 条目 / 联动画 / 返回都摆了 +133，裁完与 800 版原版画面逐项重合。
##
## 滚动是原版那套「每帧衰减的脉冲」：动一下给 30 的初速、每帧 -1，方向 ±1。
## 输入与原版一致：滚轮、键盘 ↑ / ↓、右下角按钮；ESC = 回主菜单。
## 墙位置钳在 `[2*600+50-16182, -1]`，重开场景自然从第一屏开始。
##
## **达成判定未移植**：一律按未达成画；`PlayerProfile.earned_achievements` 里有位的会亮。

const START_MENU_SCENE := "res://src/menus/start_menu/start_menu.tscn"

const FONT_PATH := "res://assets/fonts/方正少儿_GBK.ttf"

## 顶部底图 / 瓷砖用扩图版；图标 / 收尾图 / 按钮这一版没扩，仍取 pak 原图
const WALL_BG_PATH := "res://assets/image/ui/ui_achievements/selectorscreen_achievements_bg.png"
const WALL_TILE_PATH := "res://assets/image/ui/ui_achievements/acheesements_hole_tile.png"
const ICONS_PATH := "res://pak/images/acheesements_icons.png"
const WALL_CHINA_PATH := "res://pak/images/acheesements_china.png"
const MORE_BUTTON_PATH := "res://pak/images/acheesements_more_button.png"
const MORE_HIGHLIGHT_PATH := "res://pak/images/acheesements_more_button_highlight.png"
const TOP_BUTTON_PATH := "res://pak/images/acheesements_top_button.png"
const TOP_HIGHLIGHT_PATH := "res://pak/images/acheesements_top_button_highlight.png"

const SFX_GRAVEBUTTON := "res://pak/sounds/gravebutton.ogg"
const SFX_BLEEP := "res://pak/sounds/bleep.ogg"

## 扩图画布宽（视口 16:9 基准）；原版画面宽 800，扩图把左右各撑 133
const VIEW_WIDTH := 1066.0
const ORIGINAL_VIEW_WIDTH := 800.0
const CANVAS_OFFSET_X := (VIEW_WIDTH - ORIGINAL_VIEW_WIDTH) * 0.5
## 视口基准高（全项目口径 600）
const VIEW_HEIGHT := 600.0
## 墙头（扩图版）高 432：原版 225 的墙头 + 第一块瓷砖上半段泥土
const HEADER_HEIGHT := 432.0
## 单块瓷砖高（扩图版仍 225）
const TILE_HEIGHT := 225.0
## 原版 `for (int i = 1; i <= 70; i++)`
const TILE_COUNT := 70
## 墙高 = 432 + 225 * 70
const WALL_HEIGHT := HEADER_HEIGHT + TILE_HEIGHT * float(TILE_COUNT)
## 收尾图距墙底的距离（原版 `mHeight - 图高 - 650`）
const CHINA_BOTTOM_MARGIN := 650.0
## 联动画 / 收尾图是 800 宽原图，在 1066 画布里居中
const BANNER_WIDTH := 800.0
const BANNER_X := (VIEW_WIDTH - BANNER_WIDTH) * 0.5

## 六张联动游戏画在墙上的固定高度（原版 Draw 的 y）
const BANNERS: Array = [
	{"path": "res://pak/images/acheesements_bookworm.png", "y": 1125.0},
	{"path": "res://pak/images/acheesements_bejeweled.png", "y": 2250.0},
	{"path": "res://pak/images/acheesements_chuzzle.png", "y": 4500.0},
	{"path": "res://pak/images/acheesements_peggle.png", "y": 6750.0},
	{"path": "res://pak/images/acheesements_pipe.png", "y": 9000.0},
	{"path": "res://pak/images/acheesements_zuma.png", "y": 11250.0},
]

## 滚动脉冲（原版按帧：初值 30 px/帧、每帧 -1；原版按 60fps 设计，这里折成 px/秒）
const SCROLL_SPEED := 30.0 * 60.0
const SCROLL_DECAY_SPEED := 1.0 * 60.0
## 滚起来之后墙顶最多回到 -1（原版 `if (aNewY >= -1) aNewY = -1`）
const SCROLL_TOP_LIMIT := -1.0
## 墙底不能滚出屏幕上沿（原版 `2 * mApp->mHeight + 50 - mHeight`）
const SCROLL_MAX_Y := 2.0 * VIEW_HEIGHT + 50.0 - WALL_HEIGHT

@onready var _wall: Control = $View/Wall
@onready var _back_highlight: TextureRect = $View/Wall/BackHighlight
@onready var _back_button: BaseButton = $View/Wall/BackButton
@onready var _more_button: TextureButton = $MoreButton

var _font: Font = null
## Label 行距 = 字体行高 + line_spacing；补差值把行距拉回原版的 12
var _desc_line_spacing := 0
## 墙体的滚动脉冲（px/秒；原版 mScrollValue）
var _scroll_value := 0.0
## 1 = 往回看（墙体下移），-1 = 继续往下看（墙体上移）
var _scroll_direction := -1.0
## 右下角按钮当前是不是「顶部」形态
var _showing_top_button := false

var _tex_more_button: Texture2D = null
var _tex_more_highlight: Texture2D = null
var _tex_top_button: Texture2D = null
var _tex_top_highlight: Texture2D = null


func _ready() -> void:
	_font = AssetRegistry.get_font(FONT_PATH)
	if _font != null:
		_desc_line_spacing = AchievementsDefs.DESC_LINE_HEIGHT \
			- int(_font.get_height(AchievementsDefs.DESC_FONT_SIZE))
	_tex_more_button = AssetRegistry.get_texture(MORE_BUTTON_PATH)
	_tex_more_highlight = AssetRegistry.get_texture(MORE_HIGHLIGHT_PATH)
	_tex_top_button = AssetRegistry.get_texture(TOP_BUTTON_PATH)
	_tex_top_highlight = AssetRegistry.get_texture(TOP_HIGHLIGHT_PATH)
	_build_wall()
	_layout_wall()
	resized.connect(_layout_wall)
	_wire_controls()
	_refresh_more_button()
	Log.info("成就墙：%d 条成就（达成判定未移植）" % AchievementsDefs.ENTRIES.size())


#region 铺墙
## 底图 + 70 块瓷砖 + 六张联动画 + 收尾图 + 全部成就条目
func _build_wall() -> void:
	_wall.size = Vector2(VIEW_WIDTH, WALL_HEIGHT)
	_add_wall_texture(WALL_BG_PATH, Vector2.ZERO)
	for i in TILE_COUNT:
		_add_wall_texture(WALL_TILE_PATH, Vector2(0.0, HEADER_HEIGHT + TILE_HEIGHT * float(i)))
	for banner: Dictionary in BANNERS:
		_add_wall_texture(String(banner["path"]), Vector2(BANNER_X, float(banner["y"])))
	## 收尾图是 800 宽满幅场景（不是透明装饰），居中会露出两条泥土肩，横向拉满 1066
	## （高度仍 225，只拉宽；这批扩图还没做 china，等有 1066 版再换回 1:1）
	var china := _add_wall_texture(WALL_CHINA_PATH,
		Vector2(0.0, WALL_HEIGHT - TILE_HEIGHT - CHINA_BOTTOM_MARGIN))
	if china != null:
		china.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		china.stretch_mode = TextureRect.STRETCH_SCALE
		china.size = Vector2(VIEW_WIDTH, TILE_HEIGHT)

	var icons := AssetRegistry.get_texture(ICONS_PATH)
	for index in AchievementsDefs.ENTRIES.size():
		_add_entry(index, icons)

	## 返回按钮 / 高亮在 .tscn 里先建好，补完内容后再送回最上层，别被底图盖住
	_wall.move_child(_back_highlight, -1)
	_wall.move_child(_back_button, -1)


## 墙固定 1066 宽、按视口宽度水平居中：1066 下 x = 0，800 下 x = -133（左右各裁 133）
##
## 拿不到自身宽度时按扩图基准 [constant VIEW_WIDTH] 算 —— 不反向读设置系统（`DisplaySettings`）。
func _layout_wall() -> void:
	var view_width := size.x
	if view_width <= 0.0:
		view_width = VIEW_WIDTH
	_wall.position.x = floorf((view_width - VIEW_WIDTH) * 0.5)


func _add_wall_texture(path: String, position: Vector2) -> TextureRect:
	var texture := AssetRegistry.get_texture(path)
	if texture == null:
		return null
	var rect := TextureRect.new()
	rect.texture = texture
	rect.position = position
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wall.add_child(rect)
	return rect


## 一条成就：图标（70 取图缩到 56）+ 名字（绿，基线 y+16）+ 描述（白，212 宽自动换行）
func _add_entry(index: int, icons: Texture2D) -> void:
	var entry: Dictionary = AchievementsDefs.ENTRIES[index]
	var origin := AchievementsDefs.entry_position(index) + Vector2(CANVAS_OFFSET_X, 0.0)

	var icon := TextureRect.new()
	icon.name = "Icon%d" % index
	if icons != null:
		var atlas := AtlasTexture.new()
		atlas.atlas = icons
		atlas.region = AchievementsDefs.icon_region(index)
		icon.texture = atlas
	## 顺序不能换：TextureRect 会把贴图尺寸当最小尺寸，先写 size 会被 70 顶回去
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_SCALE
	icon.size = AchievementsDefs.ICON_DRAW_SIZE
	icon.position = origin
	icon.modulate = Color.WHITE if _is_earned(index) \
		else Color(1.0, 1.0, 1.0, AchievementsDefs.ICON_LOCKED_ALPHA)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wall.add_child(icon)

	var name_label := _make_label(String(entry["name"]), AchievementsDefs.NAME_COLOR,
		AchievementsDefs.NAME_FONT_SIZE)
	name_label.name = "Name%d" % index
	name_label.position = origin + Vector2(
		AchievementsDefs.TEXT_OFFSET_X,
		AchievementsDefs.NAME_BASELINE_OFFSET - _font_ascent(AchievementsDefs.NAME_FONT_SIZE))
	_wall.add_child(name_label)

	var desc_label := _make_label(String(entry["desc"]), AchievementsDefs.DESC_COLOR,
		AchievementsDefs.DESC_FONT_SIZE, true)
	desc_label.name = "Desc%d" % index
	desc_label.position = origin + Vector2(AchievementsDefs.TEXT_OFFSET_X, AchievementsDefs.DESC_OFFSET_Y)
	desc_label.size = Vector2(AchievementsDefs.DESC_WIDTH, AchievementsDefs.DESC_HEIGHT)
	desc_label.add_theme_constant_override("line_spacing", _desc_line_spacing)
	_wall.add_child(desc_label)


## `autowrap` 必须在写 text / size **之前**开：Label 的 size 会被当时的最小尺寸
## （不换行时的整行宽度）顶住，之后再开自动换行不会把 size 缩回来（2026-12-05 实测）。
func _make_label(text: String, color: Color, font_size: int, autowrap := false) -> Label:
	var label := Label.new()
	if autowrap:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_color_override("font_color", color)
	label.add_theme_font_size_override("font_size", font_size)
	## 原版是 DrawString 纯色字：不要主题带的描边 / 阴影
	label.add_theme_constant_override("outline_size", 0)
	label.add_theme_constant_override("shadow_outline_size", 0)
	label.add_theme_constant_override("shadow_offset_x", 0)
	label.add_theme_constant_override("shadow_offset_y", 0)
	if _font != null:
		label.add_theme_font_override("font", _font)
		label.size = Vector2(AchievementsDefs.DESC_WIDTH, _font.get_height(font_size))
	else:
		label.size = Vector2(AchievementsDefs.DESC_WIDTH, float(font_size))
	return label


func _font_ascent(font_size: int) -> float:
	return _font.get_ascent(font_size) if _font != null else float(font_size)


## 达成位：`PlayerProfile.earned_achievements` 里对应下标为 true
func _is_earned(index: int) -> bool:
	var profile := UserManager.get_current_profile()
	return profile != null and profile.has_achievement(index)
#endregion


#region 交互
func _wire_controls() -> void:
	_back_button.pressed.connect(_on_back_pressed)
	_back_button.mouse_entered.connect(_on_back_hover)
	_back_button.mouse_exited.connect(_on_back_unhover)
	_more_button.pressed.connect(_on_more_pressed)
	_more_button.mouse_entered.connect(_play_sfx.bind(SFX_BLEEP))


func _on_back_hover() -> void:
	_back_highlight.visible = true
	_play_sfx(SFX_BLEEP)


func _on_back_unhover() -> void:
	_back_highlight.visible = false


func _on_back_pressed() -> void:
	_play_sfx(SFX_GRAVEBUTTON)
	GlobalUtils.change_scene(START_MENU_SCENE)


## 右下角石头：顶部时往下翻；翻下去了就回顶部（原版 mDidPressMoreButton 的方向切换）
func _on_more_pressed() -> void:
	_play_sfx(SFX_GRAVEBUTTON)
	_scroll_direction = -1.0 if _wall.position.y >= SCROLL_TOP_LIMIT else 1.0
	_scroll_value = SCROLL_SPEED


func _refresh_more_button() -> void:
	var show_top := _wall.position.y < SCROLL_TOP_LIMIT
	if show_top == _showing_top_button and _more_button.texture_normal != null:
		return
	_showing_top_button = show_top
	_more_button.texture_normal = _tex_top_button if show_top else _tex_more_button
	_more_button.texture_hover = _tex_top_highlight if show_top else _tex_more_highlight
	_more_button.texture_pressed = _more_button.texture_hover
#endregion


#region 滚动
## 原版按帧推进（初速 30 px/帧、每帧 -1）；这里统一成 px/秒 × delta，任何帧率下手感一致
func _process(delta: float) -> void:
	if _scroll_value <= 0.0:
		return
	_scroll_value = minf(_scroll_value, SCROLL_SPEED)
	var new_y := _wall.position.y + _scroll_value * _scroll_direction * delta
	_scroll_value = maxf(_scroll_value - SCROLL_DECAY_SPEED * delta, 0.0)
	_apply_scroll(new_y)


func _apply_scroll(new_y: float) -> void:
	_wall.position.y = clampf(new_y, SCROLL_MAX_Y, SCROLL_TOP_LIMIT)
	_refresh_more_button()


func _start_scroll(direction: float) -> void:
	_scroll_direction = direction
	_scroll_value = SCROLL_SPEED


## 滚轮（原版 MouseWheel）
func _gui_input(event: InputEvent) -> void:
	var wheel := event as InputEventMouseButton
	if wheel == null or not wheel.pressed:
		return
	if wheel.button_index == MOUSE_BUTTON_WHEEL_UP:
		_start_scroll(1.0)
	elif wheel.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		_start_scroll(-1.0)


## 键盘 ↑ / ↓ 滚动、ESC 回主菜单（原版 `AchievementsWidget::KeyDown`）
func _unhandled_key_input(event: InputEvent) -> void:
	if not visible:
		return
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	match key.keycode:
		KEY_UP:
			_start_scroll(1.0)
		KEY_DOWN:
			_start_scroll(-1.0)
		KEY_ESCAPE:
			_on_back_pressed()
#endregion


func _play_sfx(path: String) -> void:
	SoundManager.play_sfx_with_pool(AssetRegistry.get_audio(path))
