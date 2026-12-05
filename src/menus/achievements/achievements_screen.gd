extends Control
## 成就墙（原版 `AchievementsWidget`，实现见 `Lawn/Widget/AchievementsScreen.cpp`）
##
## 整面墙按原版尺寸铺：高 = 225（收尾图）+ 225（顶部底图）+ 15700 = 16150，宽 800。
##   · 顶部一张 `selectorscreen_achievements_bg`（自带「返回」和「成就」字样）；
##   · 往下 70 块 `acheesements_hole_tile` 铺满；
##   · 六张联动游戏画压在固定高度（bookworm 1125 / bejeweled 2250 / chuzzle 4500 /
##     peggle 6750 / pipe 9000 / zuma 11250），最底下是 `acheesements_china`；
##   · 21 条成就两列排：第 i 条在 x = 120 / 410、y = 178 + 57 * (i / 2)，
##     图标从 `acheesements_icons.png` 的 70x70 网格里取、缩到 56x56 画，
##     未达成的 alpha = 32/255（原版 `SetColor(255,255,255,32)`）；
##   · 左上「返回」热区 (120,35,130,80)，悬停盖 `acheesements_back_highlight`（128,55）；
##     它属于墙头，跟着墙一起滚走 —— 滚下去之后回主菜单用 ESC 或右下角「顶部」按钮。
##   · 右下角 (700,450) 一块石头，按钮在「更多」/「顶部」两套贴图间切换；
##     石头固定贴在屏幕上（墙从它后面滚过），否则翻下去就再也点不到。
##
## 滚动是原版那套「每帧衰减的脉冲」：动一下给 30 的初速、每帧 -1，方向 ±1。
## 输入与原版一致：滚轮、键盘 ↑ / ↓、右下角按钮；ESC = 回主菜单。
## 墙位置钳在 [-14900, -1]（原版 `2 * 600 + 50 - mHeight`），重开场景自然从第一屏开始。
##
## **达成判定未移植**：一律按未达成画；`PlayerProfile.earned_achievements` 里有位的会亮。
##
## **临时审计开关**：`AUDIT_ONLY_BASIC_ART = true` 时整页只留「顶部底图 + `AUDIT_TILE_COUNT`(=2) 块
## `hole_tile`」，联动画 / 收尾图 / 成就条目 / 右下角石头与按钮全部不画（墙高缩到 675），
## 用来单独核对扩图。恢复整面墙把开关改 `false` 即可，别的常量不用动。

const START_MENU_SCENE := "res://src/menus/start_menu/start_menu.tscn"

const FONT_PATH := "res://assets/fonts/方正少儿_GBK.ttf"

const WALL_BG_PATH := "res://pak/images/selectorscreen_achievements_bg.png"
const WALL_TILE_PATH := "res://pak/images/acheesements_hole_tile.png"
const ICONS_PATH := "res://pak/images/acheesements_icons.png"
const WALL_CHINA_PATH := "res://pak/images/acheesements_china.png"
const MORE_BUTTON_PATH := "res://pak/images/acheesements_more_button.png"
const MORE_HIGHLIGHT_PATH := "res://pak/images/acheesements_more_button_highlight.png"
const TOP_BUTTON_PATH := "res://pak/images/acheesements_top_button.png"
const TOP_HIGHLIGHT_PATH := "res://pak/images/acheesements_top_button_highlight.png"

const SFX_GRAVEBUTTON := "res://pak/sounds/gravebutton.ogg"
const SFX_BLEEP := "res://pak/sounds/bleep.ogg"

## 一屏尺寸（原版 800x600）
const VIEW_WIDTH := 800.0
const VIEW_HEIGHT := 600.0
## 墙砖 / 顶部底图的高度
const TILE_HEIGHT := 225.0
## 原版 `for (int i = 1; i <= 70; i++)`
const TILE_COUNT := 70
## 原版 `mHeight = china->mHeight + bg->mHeight + 15700`
const WALL_HEIGHT := TILE_HEIGHT + TILE_HEIGHT + 15700.0
## 收尾图距墙底的距离（原版 `mHeight - 图高 - 650`）
const CHINA_BOTTOM_MARGIN := 650.0

## 临时：只铺顶部底图 + 若干块瓷砖，核对扩图用；正式版改回 false
const AUDIT_ONLY_BASIC_ART := true
## 审计模式下铺几块 `hole_tile`（用户要两块，方便看竖排接缝）
const AUDIT_TILE_COUNT := 2

## 六张联动游戏画在墙上的固定高度
const BANNERS: Array = [
	{"path": "res://pak/images/acheesements_bookworm.png", "y": 1125.0},
	{"path": "res://pak/images/acheesements_bejeweled.png", "y": 2250.0},
	{"path": "res://pak/images/acheesements_chuzzle.png", "y": 4500.0},
	{"path": "res://pak/images/acheesements_peggle.png", "y": 6750.0},
	{"path": "res://pak/images/acheesements_pipe.png", "y": 9000.0},
	{"path": "res://pak/images/acheesements_zuma.png", "y": 11250.0},
]

## 滚动脉冲（原版 mDefaultScrollValue / mScrollDecay）
const SCROLL_DEFAULT := 30.0
const SCROLL_DECAY := 1.0
## 滚起来之后墙顶最多回到 -1（原版 `if (aNewY >= -1) aNewY = -1`）
const SCROLL_TOP_LIMIT := -1.0
## 墙底不能滚出屏幕上沿（原版 `2 * mApp->mHeight + 50 - mHeight`）
const SCROLL_MAX_Y := 2.0 * VIEW_HEIGHT + 50.0 - WALL_HEIGHT

@onready var _wall: Control = $Stage/Wall
@onready var _back_highlight: TextureRect = $Stage/Wall/BackHighlight
@onready var _back_button: BaseButton = $Stage/Wall/BackButton
@onready var _more_rock: TextureRect = $Stage/MoreRock
@onready var _more_button: TextureButton = $Stage/MoreButton

var _font: Font = null
## 实际墙高：整面墙 = 16150，审计模式下只有底图 + 瓷砖 = 675
var _wall_height := WALL_HEIGHT
## Label 行距 = 字体行高 + line_spacing；补差值把行距拉回原版的 12
var _desc_line_spacing := 0
## 墙体的滚动脉冲（原版 mScrollValue）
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
	_wire_controls()
	_refresh_more_button()
	if AUDIT_ONLY_BASIC_ART:
		## 审计模式：右下角石头 / 按钮本身也是图，一并藏掉
		_more_rock.visible = false
		_more_button.visible = false
	Log.info("成就墙：%d 条成就（达成判定未移植）" % AchievementsDefs.ENTRIES.size())


#region 铺墙
## 底图 + 70 块瓷砖 + 六张联动画 + 收尾图 + 全部成就条目
##
## `AUDIT_ONLY_BASIC_ART` 打开时只铺底图 + `AUDIT_TILE_COUNT` 块瓷砖，别的都不建。
func _build_wall() -> void:
	if AUDIT_ONLY_BASIC_ART:
		_wall_height = TILE_HEIGHT * (1.0 + float(AUDIT_TILE_COUNT))
		_wall.size = Vector2(VIEW_WIDTH, _wall_height)
		_add_wall_texture(WALL_BG_PATH, Vector2.ZERO)
		for i in AUDIT_TILE_COUNT:
			_add_wall_texture(WALL_TILE_PATH, Vector2(0.0, TILE_HEIGHT * float(i + 1)))
	else:
		_wall_height = WALL_HEIGHT
		_wall.size = Vector2(VIEW_WIDTH, WALL_HEIGHT)
		_add_wall_texture(WALL_BG_PATH, Vector2.ZERO)
		for i in TILE_COUNT:
			_add_wall_texture(WALL_TILE_PATH, Vector2(0.0, TILE_HEIGHT * float(i + 1)))
		for banner: Dictionary in BANNERS:
			_add_wall_texture(String(banner["path"]), Vector2(0.0, float(banner["y"])))
		_add_wall_texture(WALL_CHINA_PATH,
			Vector2(0.0, WALL_HEIGHT - TILE_HEIGHT - CHINA_BOTTOM_MARGIN))

		var icons := AssetRegistry.get_texture(ICONS_PATH)
		for index in AchievementsDefs.ENTRIES.size():
			_add_entry(index, icons)

	## 返回按钮 / 高亮在 .tscn 里先建好，补完内容后再送回最上层，别被底图盖住
	_wall.move_child(_back_highlight, -1)
	_wall.move_child(_back_button, -1)


func _add_wall_texture(path: String, position: Vector2) -> void:
	var texture := AssetRegistry.get_texture(path)
	if texture == null:
		return
	var rect := TextureRect.new()
	rect.texture = texture
	rect.position = position
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wall.add_child(rect)


## 一条成就：图标（70 取图缩到 56）+ 名字（绿，基线 y+16）+ 描述（白，212 宽自动换行）
func _add_entry(index: int, icons: Texture2D) -> void:
	var entry: Dictionary = AchievementsDefs.ENTRIES[index]
	var origin := AchievementsDefs.entry_position(index)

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
	_scroll_value = SCROLL_DEFAULT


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
## 原版按帧推进：每帧 -1 的衰减，这里按 60fps 折算成时间步长
func _process(delta: float) -> void:
	if _scroll_value <= 0.0:
		return
	_scroll_value = minf(_scroll_value, SCROLL_DEFAULT)
	var step := maxf(delta, 0.0) * 60.0
	var new_y := _wall.position.y + _scroll_value * _scroll_direction * step
	_scroll_value = maxf(_scroll_value - SCROLL_DECAY * step, 0.0)
	_apply_scroll(new_y)


func _apply_scroll(new_y: float) -> void:
	var limits := _scroll_limits()
	_wall.position.y = clampf(new_y, limits.x, limits.y)
	_refresh_more_button()


## 滚动范围（x = 下限、y = 上限）：墙比屏幕矮（审计模式 675）时只允许露全，别翻出黑底
func _scroll_limits() -> Vector2:
	var lowest := maxf(SCROLL_MAX_Y, minf(VIEW_HEIGHT - _wall_height, 0.0))
	return Vector2(lowest, minf(SCROLL_TOP_LIMIT, 0.0))


func _start_scroll(direction: float) -> void:
	_scroll_direction = direction
	_scroll_value = SCROLL_DEFAULT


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
