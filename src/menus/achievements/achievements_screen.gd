extends Control
## 成就墙（原版 `AchievementsScreen`，实现见 `Lawn/Widget/AchievementsScreen.cpp`）
##
## 原版是 25600x225 的一条长墙，鼠标滚轮上下滚。这里按同一套排版把 20 个成就排出来：
## 每行两个、行距 57、起点 `(120,58)`（原版 `aPosX = 120 / 410`、`aPosY = 58 + 57*(i/2)`）。
##
## **框架版**：名字 / 说明 / 图标全在，但「是否已达成」依赖尚未移植的玩法统计，
## 所以一律按未达成画（压暗）。`PlayerProfile.earned_achievements` 里已经有位的成就
## 会自动亮起来 —— 接判定逻辑时只要往那个数组里写。

const START_MENU_SCENE := "res://src/menus/start_menu/start_menu.tscn"

## 墙背景是 800x225 的横条，按内容高度重复铺
const BG_PATH := "res://pak/images/selectorscreen_achievements_bg.png"
const ICONS_PATH := "res://pak/images/acheesements_icons.png"

const SFX_GRAVEBUTTON := "res://pak/sounds/gravebutton.ogg"
const SFX_BLEEP := "res://pak/sounds/bleep.ogg"

const FONT_PATH := "res://assets/fonts/方正少儿_GBK.ttf"
## 未达成的成就压暗系数（原版画 30% 透明图标 + 灰名字）
const LOCKED_MODULATE := Color(0.5, 0.5, 0.5)
const NAME_COLOR := Color8(185, 230, 120)
const NAME_LOCKED_COLOR := Color8(140, 140, 140)
const DESC_COLOR := Color8(230, 230, 210)

@onready var _view: Control = $Stage/View
@onready var _content: Control = $Stage/View/Content
@onready var _back_button: BaseButton = $Stage/BackButton

## 内容总高（滚动上限用）
var _content_height := 0.0


func _ready() -> void:
	_back_button.pressed.connect(_on_back_pressed)
	_back_button.mouse_entered.connect(_play_sfx.bind(SFX_BLEEP))
	_build_wall()
	Log.info("成就墙：框架界面（达成判定未移植，共 %d 条）" % AchievementsDefs.ENTRIES.size())


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventMouseButton and event.pressed:
		var button_event := event as InputEventMouseButton
		if button_event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_scroll_by(-AchievementsDefs.SLOT_ROW_STEP)
		elif button_event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_scroll_by(AchievementsDefs.SLOT_ROW_STEP)


#region 铺墙
func _build_wall() -> void:
	## 背景与洞砖都是 800x225 的横条，按墙高重复铺
	var count := AchievementsDefs.ENTRIES.size()
	var rows := int(ceil(float(count) / 2.0))
	_content_height = AchievementsDefs.SLOT_ORIGIN.y + float(rows) * AchievementsDefs.SLOT_ROW_STEP + 40.0
	_content.size = Vector2(_view.size.x, _content_height)

	var bg_texture := AssetRegistry.get_texture(BG_PATH)
	var y := 0.0
	while y < _content_height:
		_add_texture_rect(bg_texture, Vector2(0.0, y), Vector2(800.0, 225.0))
		y += 225.0

	var profile := UserManager.get_current_profile()
	var icons := AssetRegistry.get_texture(ICONS_PATH)
	for index in count:
		var entry: Dictionary = AchievementsDefs.ENTRIES[index]
		var earned := profile != null and profile.has_achievement(index)
		var position := AchievementsDefs.SLOT_ORIGIN + Vector2(
			(float(index % 2) * AchievementsDefs.SLOT_COLUMN_STEP),
			float(index / 2) * AchievementsDefs.SLOT_ROW_STEP)
		_add_slot(index, entry, position, earned, icons)


func _add_slot(index: int, entry: Dictionary, position: Vector2, earned: bool, icons: Texture2D) -> void:
	var icon := TextureRect.new()
	if icons != null:
		var atlas := AtlasTexture.new()
		atlas.atlas = icons
		atlas.region = AchievementsDefs.icon_region(index)
		icon.texture = atlas
	icon.position = position
	icon.size = AchievementsDefs.ICON_SIZE
	icon.modulate = Color.WHITE if earned else LOCKED_MODULATE
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.add_child(icon)

	var name_label := _make_label(String(entry["name"]), position + Vector2(72.0, 0.0),
		NAME_COLOR if earned else NAME_LOCKED_COLOR, 16)
	_content.add_child(name_label)

	var desc_label := _make_label(String(entry["desc"]), position + Vector2(72.0, 22.0),
		DESC_COLOR if earned else Color(0.55, 0.55, 0.55), 12)
	_content.add_child(desc_label)


func _add_texture_rect(texture: Texture2D, position: Vector2, size: Vector2) -> void:
	if texture == null:
		return
	var rect := TextureRect.new()
	rect.texture = texture
	rect.position = position
	rect.size = size
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.add_child(rect)


func _make_label(text: String, position: Vector2, color: Color, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.position = position
	label.size = Vector2(200.0, 22.0)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var font := AssetRegistry.get_font(FONT_PATH)
	if font != null:
		label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	label.add_theme_constant_override("outline_size", 3)
	return label
#endregion


func _scroll_by(amount: float) -> void:
	var max_scroll := maxf(0.0, _content_height - _view.size.y)
	_content.position.y = clampf(_content.position.y - amount, -max_scroll, 0.0)


func _on_back_pressed() -> void:
	_play_sfx(SFX_GRAVEBUTTON)
	GlobalUtils.change_scene(START_MENU_SCENE)


func _play_sfx(path: String) -> void:
	SoundManager.play_sfx_with_pool(AssetRegistry.get_audio(path))
