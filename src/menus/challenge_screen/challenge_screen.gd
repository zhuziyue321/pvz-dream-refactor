extends Control
class_name ChallengeScreen
## 选关界面（原版 `ChallengeScreen`，实现见 `Lawn/Widget/ChallengeScreen.cpp`）
##
## 三页共用本场景，进页时写静态变量 `requested_page`：
##   · 迷你游戏 → `ChallengeDefs.PAGE_CHALLENGE`（原版 `CHALLENGE_PAGE_CHALLENGE`）
##   · 解谜     → `ChallengeDefs.PAGE_PUZZLE`
##   · 生存     → `ChallengeDefs.PAGE_SURVIVAL`
##
## 画面基准：800x600 的居中 `Stage`（原版 `BOARD_WIDTH/BOARD_HEIGHT`），窗口比 16:9 宽时
## 左右补黑边 —— 与 `GameSelector` 在宽屏下 `mWideScreenOffsetX` 的效果一致。
##
## 卡片的坐标 / 尺寸全部照 C++：`38 + col*155`，迷你游戏与解谜页 `93 + row*119`、
## 生存页 `125 + row*145`，卡 104x115、窗框 118x120 画在 -6,-2。
##
## 裁剪（记在 `docs/备忘.md`）：
##   · 原版的 Limbo（极限）页与作弊键没搬，三页内容都放得下 `SetView(14,91,771,476)`，
##     所以连滚动条一起省了；
##   · 关卡本体没移植，点卡片只给一次提示，不进关。

## 进页前要写的静态页号（`GlobalUtils.change_scene()` 传不了参数）
static var requested_page := ChallengeDefs.PAGE_CHALLENGE

## 回主菜单的场景路径
const START_MENU_SCENE := "res://src/menus/start_menu/start_menu.tscn"

const BG_PATH := "res://pak/images/Challenge_Background.jpg"
const CARD_BASE_PATH := "res://pak/images/Challenge_Blank.png"
const CARD_FRAME_PATH := "res://pak/images/Challenge_Window.png"
const CARD_FRAME_HOVER_PATH := "res://pak/images/Challenge_Window_Highlight.png"
const LOCK_PATH := "res://pak/images/lock.png"
const TROPHY_PATH := "res://pak/images/MiniGame_trophy.png"
const THUMBNAIL_CHALLENGE_PATH := "res://pak/images/Challenge_Thumbnails.jpg"
const THUMBNAIL_SURVIVAL_PATH := "res://pak/images/Survival_Thumbnails.jpg"

## 卡片排布（原版 `ChallengeScreen` 构造里的三组常量）
const CARD_SIZE := Vector2(104.0, 115.0)
const FRAME_OFFSET := Vector2(-6.0, -2.0)
const FRAME_SIZE := Vector2(118.0, 120.0)
const COLUMN_STEP := 155.0
const COLUMN_ORIGIN := 38.0
## 迷你游戏 / 解谜页行距 119、首行 93；生存页行距 145、首行 125
const ROW_STEP_COMPACT := 119.0
const ROW_ORIGIN_COMPACT := 93.0
const ROW_STEP_SURVIVAL := 145.0
const ROW_ORIGIN_SURVIVAL := 125.0
## 锁图标：原版 `TodDrawImageScaledF(IMAGE_LOCK, x+24, y+9, 0.7, 0.7)`
const LOCK_OFFSET := Vector2(24.0, 9.0)
const LOCK_SCALE := 0.7

## 原版 `mColors[COLOR_LABEL]`：普通 42,42,90；高亮 250,40,40
const NAME_COLOR := Color8(42, 42, 90)
const NAME_HOVER_COLOR := Color8(250, 40, 40)
const TITLE_COLOR := Color8(220, 220, 220)
const TROPHY_TEXT_COLOR := Color8(255, 240, 0)

const SFX_TAP := "res://pak/sounds/tap.ogg"
const SFX_BLEEP := "res://pak/sounds/bleep.ogg"
const SFX_BUTTONCLICK := "res://pak/sounds/buttonclick.ogg"

const FONT_PATH := "res://assets/fonts/方正少儿_GBK.ttf"

@onready var _stage: Control = $Stage
@onready var _title: Label = $Stage/Title
@onready var _trophy_label: Label = $Stage/TrophyLabel
@onready var _cards: Control = $Stage/View/Cards
@onready var _hint: Label = $Stage/Hint
@onready var _back_button: TextureButton = $Stage/BackButton

## 当前页号
var _page := ChallengeDefs.PAGE_CHALLENGE
## 关卡下标 → 卡片节点集合（刷新锁定态时用）
var _cards_by_index: Dictionary = {}
## 提示的残留计时
var _hint_timer := 0.0


func _ready() -> void:
	_page = requested_page
	_title.text = String(ChallengeDefs.PAGE_TITLE.get(_page, ""))
	_wire_back_button()
	_build_cards()
	_refresh_state()
	_hint.visible = false
	Log.info("选关界面：第 %d 页（共 %d 关）" % [_page, ChallengeDefs.indices_of_page(_page).size()])


func _process(delta: float) -> void:
	if _hint_timer > 0.0:
		_hint_timer -= delta
		if _hint_timer <= 0.0:
			_hint.visible = false


#region 页面搭建
func _wire_back_button() -> void:
	_back_button.pressed.connect(_on_back_pressed)
	_back_button.mouse_entered.connect(_play_sfx.bind(SFX_BLEEP))


func _build_cards() -> void:
	for index: int in ChallengeDefs.indices_of_page(_page):
		var entry: Dictionary = ChallengeDefs.ENTRIES[index]
		var card := _make_card(index, entry)
		_cards.add_child(card)
		_cards_by_index[index] = card


## 一张卡片：底板 + 缩略图 + 窗框（按钮）+ 名字 + 锁 / 奖杯
func _make_card(index: int, entry: Dictionary) -> Control:
	var card := Control.new()
	card.name = "Card%d" % index
	card.size = CARD_SIZE
	card.position = Vector2(
		COLUMN_ORIGIN + int(entry["col"]) * COLUMN_STEP,
		_row_origin() + int(entry["row"]) * _row_step())

	var base := TextureRect.new()
	base.texture = AssetRegistry.get_texture(CARD_BASE_PATH)
	base.size = CARD_SIZE
	base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(base)

	var thumb := TextureRect.new()
	thumb.name = "Thumb"
	thumb.texture = _thumbnail_for(index)
	thumb.position = Vector2(13.0, 4.0)
	thumb.size = ChallengeDefs.THUMBNAIL_SIZE
	thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(thumb)

	var frame := TextureButton.new()
	frame.name = "Frame"
	frame.texture_normal = AssetRegistry.get_texture(CARD_FRAME_PATH)
	frame.texture_hover = AssetRegistry.get_texture(CARD_FRAME_HOVER_PATH)
	frame.texture_pressed = AssetRegistry.get_texture(CARD_FRAME_HOVER_PATH)
	frame.position = FRAME_OFFSET
	frame.size = FRAME_SIZE
	frame.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	frame.pressed.connect(_on_card_pressed.bind(index))
	frame.mouse_entered.connect(_on_card_hover.bind(index, true))
	frame.mouse_exited.connect(_on_card_hover.bind(index, false))
	card.add_child(frame)

	var name_label := Label.new()
	name_label.name = "Name"
	name_label.text = String(entry["name"])
	name_label.position = Vector2(6.0, 76.0)
	name_label.size = Vector2(94.0, 30.0)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_style_label(name_label, 12, NAME_COLOR)
	card.add_child(name_label)

	var lock := TextureRect.new()
	lock.name = "Lock"
	lock.texture = AssetRegistry.get_texture(LOCK_PATH)
	lock.position = LOCK_OFFSET
	lock.size = Vector2(80.0, 80.0)
	lock.scale = Vector2(LOCK_SCALE, LOCK_SCALE)
	lock.visible = false
	lock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(lock)

	var trophy := TextureRect.new()
	trophy.name = "Trophy"
	trophy.texture = AssetRegistry.get_texture(TROPHY_PATH)
	trophy.position = FRAME_OFFSET
	trophy.visible = false
	trophy.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(trophy)

	card.set_meta("frame", frame)
	card.set_meta("name_label", name_label)
	card.set_meta("lock", lock)
	card.set_meta("trophy", trophy)
	return card


## 缩略图：图集按 80x65 切一格（生存页用另一张图集）
func _thumbnail_for(index: int) -> Texture2D:
	var path := THUMBNAIL_SURVIVAL_PATH if _page == ChallengeDefs.PAGE_SURVIVAL \
		else THUMBNAIL_CHALLENGE_PATH
	var atlas := AssetRegistry.get_texture(path)
	if atlas == null:
		return null
	var region := Rect2(
		Vector2(float(ChallengeDefs.icon_of(index)) * ChallengeDefs.THUMBNAIL_SIZE.x, 0.0),
		ChallengeDefs.THUMBNAIL_SIZE)
	var texture := AtlasTexture.new()
	texture.atlas = atlas
	texture.region = region
	return texture


func _row_origin() -> float:
	return ROW_ORIGIN_SURVIVAL if _page == ChallengeDefs.PAGE_SURVIVAL else ROW_ORIGIN_COMPACT


func _row_step() -> float:
	return ROW_STEP_SURVIVAL if _page == ChallengeDefs.PAGE_SURVIVAL else ROW_STEP_COMPACT


func _style_label(label: Label, font_size: int, color: Color) -> void:
	var font := AssetRegistry.get_font(FONT_PATH)
	if font != null:
		label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
#endregion


#region 解锁 / 奖杯
## 这一关还差几个奖杯才开（原版 `ChallengeScreen::AccomplishmentsNeeded` / `MoreTrophiesNeeded`）
##
## 记录表里 >= 1 就算通关；唯一的「全开」分支是调试页的创造模式（放行判断，不改记录）。
func _trophies_needed(index: int) -> int:
	var profile := UserManager.get_current_profile()
	if profile == null:
		return 1
	if profile.creator_mode:
		return 0
	var entry: Dictionary = ChallengeDefs.ENTRIES[index]
	var row := int(entry["row"])
	var col := int(entry["col"])
	var finished := profile.finished_adventure > 0

	if _page == ChallengeDefs.PAGE_PUZZLE:
		## 解谜两页各 10 关：前两行花瓶破坏者、后两行我是僵尸，各自按组内进度解锁
		var group_row := row % 2
		var local := group_row * 5 + col
		var completed := _count_beaten_in_rows(row - group_row, 2)
		if local < 3 or finished or completed < 3:
			return clampi(local - completed, 0, 9)
		return 1 if local == 3 else 2

	var in_page := row * 5 + col
	if not finished:
		## 没通关冒险模式时只开前三关，第四关差 1 个、其余差 2 个
		if in_page < 3:
			return 0
		return 1 if in_page == 3 else 2

	var trophies := _trophy_count()
	if _page == ChallengeDefs.PAGE_SURVIVAL and row == 2:
		return maxi(10 - trophies, 0)
	## 原版对挑战 / 生存页把已得奖杯数 +3（前三关本来不要奖杯）
	var available := trophies + 3
	return in_page - available + 1 if in_page >= available else 0


## 某页已拿奖杯数（= 该页通关过的关卡数）
func _trophy_count() -> int:
	var profile := UserManager.get_current_profile()
	if profile == null:
		return 0
	var count := 0
	for index: int in ChallengeDefs.indices_of_page(_page):
		if profile.get_challenge_record(index) > 0:
			count += 1
	return count


## 指定行区间里已通关的关数（解谜页分组用）
func _count_beaten_in_rows(first_row: int, row_count: int) -> int:
	var profile := UserManager.get_current_profile()
	if profile == null:
		return 0
	var count := 0
	for index: int in ChallengeDefs.indices_of_page(_page):
		var entry: Dictionary = ChallengeDefs.ENTRIES[index]
		var row := int(entry["row"])
		if row < first_row or row >= first_row + row_count:
			continue
		if profile.get_challenge_record(index) > 0:
			count += 1
	return count


## 按当前用户档刷新每张卡：锁定置灰 + 问号 + 锁图标；通关的挂奖杯
func _refresh_state() -> void:
	var profile := UserManager.get_current_profile()
	for index: int in _cards_by_index.keys():
		var card: Control = _cards_by_index[index]
		var locked := _trophies_needed(int(index)) > 0
		var frame: TextureButton = card.get_meta("frame")
		var name_label: Label = card.get_meta("name_label")
		var lock: TextureRect = card.get_meta("lock")
		var trophy: TextureRect = card.get_meta("trophy")

		frame.modulate = Color(0.62, 0.62, 0.62) if locked else Color.WHITE
		name_label.text = "?" if locked else String((ChallengeDefs.ENTRIES[index] as Dictionary)["name"])
		lock.visible = locked
		trophy.visible = not locked and profile != null and profile.get_challenge_record(int(index)) > 0

	var total := int(ChallengeDefs.PAGE_TROPHY_TOTAL.get(_page, 0))
	_trophy_label.text = "%d/%d" % [_trophy_count(), total]
#endregion


#region 交互
func _on_card_hover(index: int, entered: bool) -> void:
	var card: Control = _cards_by_index.get(index)
	if card == null:
		return
	var name_label: Label = card.get_meta("name_label")
	name_label.add_theme_color_override("font_color", NAME_HOVER_COLOR if entered else NAME_COLOR)
	## 未解锁的卡片悬停不响（原版 `ButtonMouseEnter` 对 locked 直接 return）
	if entered and _trophies_needed(index) <= 0:
		_play_sfx(SFX_BLEEP)


func _on_card_pressed(index: int) -> void:
	_play_sfx(SFX_TAP)
	var needed := _trophies_needed(index)
	if needed > 0:
		_show_hint("还需要 %d 个奖杯才能解锁" % needed)
		return
	_show_hint("关卡玩法尚未移植")


func _on_back_pressed() -> void:
	_play_sfx(SFX_BUTTONCLICK)
	ChallengeScreen.requested_page = _page
	GlobalUtils.change_scene(START_MENU_SCENE)


## 底部提示：停留 2 秒（没有弹窗，避免再引一套模态）
func _show_hint(text: String) -> void:
	_hint.text = text
	_hint.visible = true
	_hint_timer = 2.0


func _play_sfx(path: String) -> void:
	SoundManager.play_sfx_with_pool(AssetRegistry.get_audio(path))
#endregion
