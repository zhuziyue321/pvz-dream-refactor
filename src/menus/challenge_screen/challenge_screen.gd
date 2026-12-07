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
## 卡片三种状态（原版 `DrawButton` 的 `AccomplishmentsNeeded <= 1` 分支）：
##   · 还差 2 个以上奖杯 → 只画一张空卡（`Challenge_Blank`），没有窗框 / 缩略图 / 名字；
##   · 还差 1 个（下一关）→ 缩略图压成灰 92,92,92 + 窗框 + 名字「?」+ 锁头；
##   · 已解锁 → 缩略图 + 窗框 + 真名；已通关挂奖杯、无尽关挂最高记录。
##
## 裁剪（记在 `docs/备忘.md`）：
##   · 原版的 Limbo（极限）页与作弊键没搬，三页内容都放得下 `SetView(14,91,771,476)`，
##     所以连滚动条一起省了；
##   · 关卡本体没移植，点已解锁卡片只给一次提示，不进关。

## 进页前要写的静态页号（`GlobalUtils.change_scene()` 传不了参数）
static var requested_page := ChallengeDefs.PAGE_CHALLENGE

## 回主菜单的场景路径
const START_MENU_SCENE := "res://src/menus/start_menu/start_menu.tscn"

const CARD_BASE_PATH := "res://pak/images/Challenge_Blank.png"
const CARD_FRAME_PATH := "res://pak/images/Challenge_Window.png"
const CARD_FRAME_HOVER_PATH := "res://pak/images/Challenge_Window_Highlight.png"
const LOCK_PATH := "res://pak/images/lock.png"
const LOCK_OPEN_PATH := "res://pak/images/lock_open.png"
const TROPHY_PATH := "res://pak/images/MiniGame_trophy.png"
const THUMBNAIL_CHALLENGE_PATH := "res://pak/images/Challenge_Thumbnails.jpg"
const THUMBNAIL_SURVIVAL_PATH := "res://pak/images/Survival_Thumbnails.jpg"
const FONT_PATH := "res://assets/fonts/方正少儿_GBK.ttf"

const SFX_BUTTONCLICK := "res://pak/sounds/buttonclick.ogg"
## 原版开锁瞬间的 `FOLEY_PAPER`
const SFX_PAPER := "res://pak/sounds/paper.ogg"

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
const LOCK_SIZE := Vector2(80.0, 80.0)
const TROPHY_SIZE := Vector2(72.0, 71.0)
## 原版 `mLockShakeX/Y = RandRangeFloat(-2, 2)`
const LOCK_SHAKE_RANGE := 2.0

## 原版 `mColors[COLOR_LABEL]`：普通 42,42,90；高亮 250,40,40
const NAME_COLOR := Color8(42, 42, 90)
const NAME_HOVER_COLOR := Color8(250, 40, 40)
## 原版 `g->SetColor(Color(92, 92, 92))`：锁住 / 抖动时缩略图被压成这个灰
const LOCKED_TINT := Color8(92, 92, 92)
## 无尽关最高记录：原版先画白描边字体再画 `Color(255,0,0)`
const RECORD_COLOR := Color8(255, 0, 0)

const NAME_FONT_SIZE := 12
const RECORD_FONT_SIZE := 12
const TOOLTIP_FONT_SIZE := 12

## 解锁动画（原版 `Update()` 每 10ms 一 tick：100 tick 抖动 + 50 tick 开锁淡出）
const UNLOCK_SHAKE_TIME := 1.0
const UNLOCK_FADE_TIME := 0.5

const STAGE_SIZE := Vector2(800.0, 600.0)

## 悬停锁住的「下一关」时原版 ToolTipWidget 的文案（`LawnStrings.txt`）
const TOOLTIP_FINISH_ADVENTURE := "完成冒险模式后解锁"
const TOOLTIP_MORE_CHALLENGE := "再完成1个迷你游戏来解锁"
const TOOLTIP_MORE_SCARY_POTTER := "再获得一个花瓶终结者奖杯来解锁"
const TOOLTIP_MORE_IZOMBIE := "再获得一个僵尸公敌奖杯来解锁"
const TOOLTIP_MORE_SURVIVAL := "再获得一个生存模式奖杯来解锁"
const TOOLTIP_SURVIVAL_10 := "获得10个生存模式奖杯后解锁"

## 提示条停留时间（原版没有，见 `docs/备忘.md` 的裁剪）
const HINT_DURATION := 2.0

enum UnlockPhase {
	OFF,
	SHAKE,
	FADE,
}

@onready var _stage: Control = $Stage
@onready var _title: Label = $Stage/Title
@onready var _trophy_label: Label = $Stage/TrophyLabel
@onready var _cards: Control = $Stage/View/Cards
@onready var _hint: Label = $Stage/Hint
@onready var _back_button: TextureButton = $Stage/BackButton

## 当前页号
var _page: int = ChallengeDefs.PAGE_CHALLENGE
## 关卡下标 → 卡片节点集合（刷新锁定态时用）
var _cards_by_index: Dictionary = {}
## 提示的残留计时
var _hint_timer := 0.0
## 正在抖动 / 开锁的关卡下标（-1 = 没有）
var _unlock_index := -1
var _unlock_phase := UnlockPhase.OFF
## 从抖动开始算的累计时长（秒）
var _unlock_time := 0.0
## 鼠标当前悬停的关卡下标
var _hovered_index := -1
## 锁图标 / 开锁图标 / 窗框两张态（每帧取太啰嗦，进页时取一次）
var _lock_texture: Texture2D
var _lock_open_texture: Texture2D
var _frame_normal_texture: Texture2D
var _frame_hover_texture: Texture2D
## 返回键文字（原版 `mTextDownOffsetX/Y = 1`：按下时文字挪 1px）
var _back_label: Label
## 悬停提示框（原版 ToolTipWidget：米黄底 + 黑边 + 黑字）
var _tooltip: Panel
var _tooltip_label: Label


func _ready() -> void:
	_page = requested_page
	_title.text = String(ChallengeDefs.PAGE_TITLE.get(_page, ""))
	_lock_texture = AssetRegistry.get_texture(LOCK_PATH)
	_lock_open_texture = AssetRegistry.get_texture(LOCK_OPEN_PATH)
	_frame_normal_texture = AssetRegistry.get_texture(CARD_FRAME_PATH)
	_frame_hover_texture = AssetRegistry.get_texture(CARD_FRAME_HOVER_PATH)
	_back_label = $Stage/BackButton/Label
	_wire_back_button()
	_build_tooltip()
	_build_cards()
	_start_unlock_animation()
	_refresh_state()
	_hint.visible = false
	Log.info("选关界面：第 %d 页「%s」（共 %d 关）"
		% [_page, String(ChallengeDefs.PAGE_TITLE.get(_page, "")), ChallengeDefs.indices_of_page(_page).size()])


func _process(delta: float) -> void:
	if _hint_timer > 0.0:
		_hint_timer -= delta
		if _hint_timer <= 0.0:
			_hint.visible = false
	_update_unlock(delta)


#region 页面搭建
func _wire_back_button() -> void:
	_back_button.pressed.connect(_on_back_pressed)
	## 原版 `ChallengeScreen::ButtonPress` 对返回键与卡片都播 `SOUND_BUTTONCLICK`（按下时，不是松开）
	_back_button.button_down.connect(_play_sfx.bind(SFX_BUTTONCLICK))
	_back_button.button_down.connect(_set_back_label_offset.bind(Vector2(1.0, 1.0)))
	_back_button.button_up.connect(_set_back_label_offset.bind(Vector2.ZERO))
	_back_button.mouse_exited.connect(_set_back_label_offset.bind(Vector2.ZERO))


## 返回键文字的原版按下位移（`mTextDownOffsetX/Y = 1`）
func _set_back_label_offset(offset: Vector2) -> void:
	_back_label.position = offset


func _build_tooltip() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(1.0, 1.0, 200.0 / 255.0, 1.0)
	style.border_color = Color.BLACK
	style.set_border_width_all(1)

	_tooltip = Panel.new()
	_tooltip.name = "ToolTip"
	_tooltip.add_theme_stylebox_override("panel", style)
	_tooltip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tooltip.visible = false
	_stage.add_child(_tooltip)

	_tooltip_label = Label.new()
	_tooltip_label.name = "Label"
	_tooltip_label.position = Vector2(5.0, 2.0)
	## 原版 `ToolTipWidget::GetLines` 只在空格处断行，中文提示串没有空格 → 单行不折
	_tooltip_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_tooltip_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tooltip_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_tooltip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_style_label(_tooltip_label, TOOLTIP_FONT_SIZE, Color.BLACK)
	_tooltip.add_child(_tooltip_label)


func _build_cards() -> void:
	for index: int in ChallengeDefs.indices_of_page(_page):
		var card := _make_card(index, ChallengeDefs.ENTRIES[index])
		_cards.add_child(card)
		_cards_by_index[index] = card


## 一张卡片：空卡底板 + 内容层（缩略图 + 窗框）+ 覆盖层（名字 / 锁 / 奖杯 / 记录）
##
## 分层照原版绘制顺序（缩略图 → 窗框 → 名字 → 锁 / 奖杯）；按下时内容层与覆盖层
## 一起往右下挪 1px（原版 `DrawButton` 的 `aPosX++; aPosY++`），窗框跟着一起挪。
func _make_card(index: int, entry: Dictionary) -> Control:
	var card := Control.new()
	card.name = "Card%d" % index
	card.size = CARD_SIZE
	card.position = Vector2(
		COLUMN_ORIGIN + float(entry["col"]) * COLUMN_STEP,
		_row_origin() + float(entry["row"]) * _row_step())

	var blank := TextureRect.new()
	blank.name = "Blank"
	blank.texture = AssetRegistry.get_texture(CARD_BASE_PATH)
	blank.size = CARD_SIZE
	blank.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(blank)

	var content := Control.new()
	content.name = "Content"
	content.size = CARD_SIZE
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(content)

	var thumb := TextureRect.new()
	thumb.name = "Thumb"
	thumb.texture = _thumbnail_for(index)
	thumb.position = Vector2(13.0, 4.0)
	thumb.size = ChallengeDefs.THUMBNAIL_SIZE
	thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(thumb)

	var frame := TextureButton.new()
	frame.name = "Frame"
	frame.texture_normal = _frame_normal_texture
	frame.texture_hover = _frame_hover_texture
	frame.texture_pressed = _frame_hover_texture
	frame.position = FRAME_OFFSET
	frame.size = FRAME_SIZE
	frame.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	frame.button_down.connect(_on_card_down.bind(index))
	frame.button_up.connect(_on_card_up.bind(index))
	frame.pressed.connect(_on_card_pressed.bind(index))
	frame.mouse_entered.connect(_on_card_hover.bind(index, true))
	frame.mouse_exited.connect(_on_card_hover.bind(index, false))
	content.add_child(frame)

	var overlay := Control.new()
	overlay.name = "Overlay"
	overlay.size = CARD_SIZE
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(overlay)

	## 名字：原版 `Rect(aPosX+6, aPosY+76, 94, 28)`，居中（有换行时纵向居中）
	var name_label := Label.new()
	name_label.name = "Name"
	name_label.position = Vector2(6.0, 76.0)
	name_label.size = Vector2(94.0, 30.0)
	name_label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_style_label(name_label, NAME_FONT_SIZE, NAME_COLOR)
	overlay.add_child(name_label)

	var lock := TextureRect.new()
	lock.name = "Lock"
	lock.texture = _lock_texture
	lock.position = LOCK_OFFSET
	lock.size = LOCK_SIZE
	lock.scale = Vector2(LOCK_SCALE, LOCK_SCALE)
	lock.visible = false
	lock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(lock)

	var trophy := TextureRect.new()
	trophy.name = "Trophy"
	trophy.texture = AssetRegistry.get_texture(TROPHY_PATH)
	trophy.position = FRAME_OFFSET
	trophy.size = TROPHY_SIZE
	trophy.visible = false
	trophy.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(trophy)

	## 无尽关的最高记录：生存记「最长波数」、解谜无尽记轮数（原版两套画法）
	var record_label := Label.new()
	record_label.name = "Record"
	record_label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	record_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	record_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	record_label.add_theme_color_override("font_outline_color", Color.WHITE)
	record_label.add_theme_constant_override("outline_size", 2)
	_style_label(record_label, RECORD_FONT_SIZE, RECORD_COLOR)
	if _page == ChallengeDefs.PAGE_SURVIVAL:
		record_label.position = Vector2(0.0, 15.0)
		record_label.size = Vector2(96.0, 86.0)
		record_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	else:
		record_label.position = Vector2(0.0, 34.0)
		record_label.size = Vector2(96.0, 28.0)
		record_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	record_label.visible = false
	overlay.add_child(record_label)

	card.set_meta("blank", blank)
	card.set_meta("content", content)
	card.set_meta("overlay", overlay)
	card.set_meta("frame", frame)
	card.set_meta("thumb", thumb)
	card.set_meta("name_label", name_label)
	card.set_meta("lock", lock)
	card.set_meta("trophy", trophy)
	card.set_meta("record", record_label)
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
## 原版 `ChallengeScreen::AccomplishmentsNeeded`：在 `MoreTrophiesNeeded` 之上给
## 「已通关冒险、生存奖杯 7~9 个」的无尽生存开一个「只差 1 个」的口子。
## 原版还连带判断 `GetNumTrophies(LAST_STAND) < 5` 与 `!IsTrialStageLocked()`：
## 本仓库没有 Last Stand 页（恒为 0）与试玩关（恒 false），这两项省掉。
func _trophies_needed(index: int) -> int:
	var needed := _more_trophies_needed(index)
	if _page == ChallengeDefs.PAGE_SURVIVAL and ChallengeDefs.is_endless(index) \
		and needed <= 3 and _trophy_count() < 10 and _has_finished_adventure():
		return 1
	return needed


## 原版 `ChallengeScreen::MoreTrophiesNeeded`：真正决定按钮 `mDisabled` 的门槛，
## 也是悬停提示的开关（`UpdateToolTip` 里同时要求它 > 0）。
## 唯一的「全开」分支是调试页的创造模式（只放行判断，不改记录）。
func _more_trophies_needed(index: int) -> int:
	var profile := UserManager.get_current_profile()
	if profile == null:
		return 1
	if profile.creator_mode:
		return 0
	var entry: Dictionary = ChallengeDefs.ENTRIES[index]

	if _page == ChallengeDefs.PAGE_PUZZLE:
		## 解谜两页各 10 关：前两行花瓶破坏者、后两行我是僵尸，各自按组内进度解锁
		var local := ChallengeDefs.puzzle_local_index(index)
		var first_row := int(entry["row"]) - int(entry["row"]) % 2
		var completed := _count_beaten_in_rows(first_row, 2)
		if local < 3 or _has_finished_adventure() or completed < 3:
			return clampi(local - completed, 0, 9)
		return 1 if local == 3 else 2

	var in_page := ChallengeDefs.index_in_page(index)
	if not _has_finished_adventure():
		## 没通关冒险模式时只开前三关，第四关差 1 个、其余差 2 个
		if in_page < 3:
			return 0
		return 1 if in_page == 3 else 2

	var trophies := _trophy_count()
	if _page == ChallengeDefs.PAGE_SURVIVAL and ChallengeDefs.is_endless(index):
		return maxi(10 - trophies, 0)
	## 原版对挑战 / 生存页把已得奖杯数 +3（前三关本来不要奖杯）
	var available := trophies + 3
	return in_page - available + 1 if in_page >= available else 0


## 这一关是否算「已通关」（原版 `LawnApp::HasBeatenChallenge`）
##
## 生存普通 / 困难要打满 5 / 10 面旗；三页的无尽关永远不算通关（只记最高波数 / 轮数）。
func _is_beaten(index: int) -> bool:
	var profile := UserManager.get_current_profile()
	if profile == null:
		return false
	if ChallengeDefs.is_endless(index):
		return false
	var record := profile.get_challenge_record(index)
	var entry: Dictionary = ChallengeDefs.ENTRIES[index]
	if int(entry["page"]) == ChallengeDefs.PAGE_SURVIVAL:
		var flags := ChallengeDefs.SURVIVAL_NORMAL_FLAGS if int(entry["row"]) == 0 \
			else ChallengeDefs.SURVIVAL_HARD_FLAGS
		return record >= flags
	return record > 0


## 某页已拿奖杯数（= 该页 `HasBeatenChallenge` 为真的关卡数）
func _trophy_count() -> int:
	var count := 0
	for index: int in ChallengeDefs.indices_of_page(_page):
		if _is_beaten(index):
			count += 1
	return count


## 指定行区间里已通关的关数（解谜页分组用）
func _count_beaten_in_rows(first_row: int, row_count: int) -> int:
	var count := 0
	for index: int in ChallengeDefs.indices_of_page(_page):
		var row := int((ChallengeDefs.ENTRIES[index] as Dictionary)["row"])
		if row < first_row or row >= first_row + row_count:
			continue
		if _is_beaten(index):
			count += 1
	return count


func _record_of(index: int) -> int:
	var profile := UserManager.get_current_profile()
	return profile.get_challenge_record(index) if profile != null else 0


func _has_finished_adventure() -> bool:
	var profile := UserManager.get_current_profile()
	return profile != null and profile.finished_adventure > 0


## 按当前用户档刷新每张卡（原版 `DrawButton` 的分支）
func _refresh_state() -> void:
	for index: int in _cards_by_index.keys():
		_render_card(int(index))
	_trophy_label.text = "%d/%d" % [_trophy_count(),
		int(ChallengeDefs.PAGE_TROPHY_TOTAL.get(_page, 0))]


func _render_card(index: int) -> void:
	var card: Control = _cards_by_index[index]
	var blank: TextureRect = card.get_meta("blank")
	var frame: TextureButton = card.get_meta("frame")
	var thumb: TextureRect = card.get_meta("thumb")
	var name_label: Label = card.get_meta("name_label")
	var lock: TextureRect = card.get_meta("lock")
	var trophy: TextureRect = card.get_meta("trophy")
	var record_label: Label = card.get_meta("record")
	var entry: Dictionary = ChallengeDefs.ENTRIES[index]

	var needed := _trophies_needed(index)
	var record := _record_of(index)
	## 还差 2 个以上奖杯：原版只画空卡，窗框 / 缩略图 / 名字都不画
	var shown := needed <= 1
	blank.visible = not shown
	frame.visible = shown
	thumb.visible = shown
	name_label.visible = shown
	if not shown:
		lock.visible = false
		trophy.visible = false
		record_label.visible = false
		frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if index == _hovered_index:
			_hide_tooltip()
		return

	frame.mouse_filter = Control.MOUSE_FILTER_STOP
	frame.mouse_default_cursor_shape = Control.CURSOR_ARROW if needed > 0 \
		else Control.CURSOR_POINTING_HAND

	var unlocking := index == _unlock_index and _unlock_phase != UnlockPhase.OFF
	var shaking := unlocking and _unlock_phase == UnlockPhase.SHAKE

	## 原版高亮条件是 `mIsOver && 下标 != mUnlockChallengeIndex`：正在解锁的卡不亮窗框
	frame.texture_hover = _frame_normal_texture if unlocking else _frame_hover_texture

	## 缩略图：锁住 / 抖动时压成原版 Color(92,92,92)，开锁动画开头的 0.25 s 里亮回原色
	thumb.modulate = Color.WHITE
	if needed > 0 or shaking:
		thumb.modulate = LOCKED_TINT
	elif unlocking:
		var brighten := clampf((_unlock_time - UNLOCK_SHAKE_TIME) / (UNLOCK_FADE_TIME * 0.5),
			0.0, 1.0)
		thumb.modulate = LOCKED_TINT.lerp(Color.WHITE, brighten)

	name_label.text = "?" if (needed > 0 or shaking) else String(entry["name"])

	lock.visible = false
	trophy.visible = false
	record_label.visible = false
	lock.texture = _lock_texture
	lock.self_modulate = Color.WHITE
	lock.position = LOCK_OFFSET

	if unlocking:
		lock.visible = true
		if shaking:
			lock.position = LOCK_OFFSET + Vector2(
				randf_range(-LOCK_SHAKE_RANGE, LOCK_SHAKE_RANGE),
				randf_range(-LOCK_SHAKE_RANGE, LOCK_SHAKE_RANGE))
		else:
			## 原版 `TodAnimateCurve(25, 0, counter, 255, 0)`：后 0.25 s 把开锁图淡出
			var fade := clampf(
				(_unlock_time - UNLOCK_SHAKE_TIME - UNLOCK_FADE_TIME * 0.5) / (UNLOCK_FADE_TIME * 0.5),
				0.0, 1.0)
			lock.texture = _lock_open_texture
			lock.self_modulate = Color(1.0, 1.0, 1.0, 1.0 - fade)
	elif record > 0:
		## 原版顺序：有记录先判奖杯 / 无尽记录；有记录但没通关又不是无尽关时什么都不画
		if _is_beaten(index):
			trophy.visible = true
		elif ChallengeDefs.is_endless(index):
			record_label.visible = true
			if _page == ChallengeDefs.PAGE_SURVIVAL:
				## 生存记录的单位是「守住的旗数」（原版 `Longest Streak` 也是旗），不是波
				record_label.text = "最长记录\n%d 面旗" % record
			else:
				record_label.text = "1轮" if record == 1 else "%d轮" % record
	elif needed > 0:
		lock.visible = true

	if index == _hovered_index and needed != 1:
		_hide_tooltip()
#endregion


#region 解锁动画
## 进页时读一次「新解锁」标记，选抖动目标并清标记（原版构造函数里的 `SetUnlockChallengeIndex`）
func _start_unlock_animation() -> void:
	var profile := UserManager.get_current_profile()
	if profile == null:
		return
	var izombie := false
	var pending := false
	if _page == ChallengeDefs.PAGE_SURVIVAL:
		pending = profile.has_new_survival
		profile.has_new_survival = false
	elif _page == ChallengeDefs.PAGE_CHALLENGE:
		pending = profile.has_new_minigame
		profile.has_new_minigame = false
	elif _page == ChallengeDefs.PAGE_PUZZLE:
		if profile.has_new_scary_potter:
			pending = true
			profile.has_new_scary_potter = false
		elif profile.has_new_izombie:
			pending = true
			izombie = true
			profile.has_new_izombie = false
	if not pending:
		return
	UserManager.save_users()
	## 原版取该页最后一个已解锁的关卡（解谜页只看同一组）
	var index := -1
	for candidate: int in ChallengeDefs.indices_of_page(_page):
		if _page == ChallengeDefs.PAGE_PUZZLE and ChallengeDefs.is_izombie_group(candidate) != izombie:
			continue
		if _trophies_needed(candidate) <= 0:
			index = candidate
	if index < 0:
		return
	## 创造模式相当于原版的作弊键：解锁判断全放行，但不播抖动 / 开锁
	if profile.creator_mode:
		return
	_unlock_index = index
	_unlock_phase = UnlockPhase.SHAKE
	_unlock_time = 0.0
	Log.info("选关界面：第 %d 关演出解锁动画" % index)


func _update_unlock(delta: float) -> void:
	if _unlock_phase == UnlockPhase.OFF or _unlock_index < 0:
		return
	_unlock_time += delta
	if _unlock_phase == UnlockPhase.SHAKE and _unlock_time >= UNLOCK_SHAKE_TIME:
		_play_sfx(SFX_PAPER)
		_unlock_phase = UnlockPhase.FADE
	if _unlock_phase == UnlockPhase.FADE and _unlock_time >= UNLOCK_SHAKE_TIME + UNLOCK_FADE_TIME:
		_unlock_phase = UnlockPhase.OFF
	_render_card(_unlock_index)
#endregion


#region 交互
func _on_card_down(index: int) -> void:
	## 原版锁住的卡片是 `mDisabled`，收不到 ButtonPress（不发声、也不位移）
	if _trophies_needed(index) > 0:
		return
	_play_sfx(SFX_BUTTONCLICK)
	_set_card_offset(index, Vector2(1.0, 1.0))


func _on_card_up(index: int) -> void:
	_set_card_offset(index, Vector2.ZERO)


func _set_card_offset(index: int, offset: Vector2) -> void:
	var card: Control = _cards_by_index.get(index)
	if card == null:
		return
	(card.get_meta("content") as Control).position = offset
	(card.get_meta("overlay") as Control).position = offset


func _on_card_hover(index: int, entered: bool) -> void:
	if _trophies_needed(index) > 1:
		return
	var card: Control = _cards_by_index.get(index)
	if card == null:
		return
	var name_label: Label = card.get_meta("name_label")
	## 原版高亮 / 变红的条件都带「不是正在解锁的那张」
	var unlocking := index == _unlock_index and _unlock_phase != UnlockPhase.OFF
	name_label.add_theme_color_override("font_color",
		NAME_HOVER_COLOR if entered and not unlocking else NAME_COLOR)
	if entered:
		_hovered_index = index
		## 原版 `UpdateToolTip`：按钮 disabled（MoreTrophiesNeeded > 0）且 AccomplishmentsNeeded <= 1
		_show_tooltip(index)
	else:
		if _hovered_index == index:
			_hovered_index = -1
		_hide_tooltip()
		_set_card_offset(index, Vector2.ZERO)


func _on_card_pressed(index: int) -> void:
	if _trophies_needed(index) > 0:
		return
	var level_id := ChallengeProgress.get_level_id(index)
	if level_id == &"":
		_show_hint("关卡玩法尚未移植")
		return
	var entry := ChallengeProgress.build_entry(index, level_id)
	if entry.is_empty():
		_show_hint("关卡暂时进不去，详见日志")
		return
	if not BattleLauncher.enter(entry):
		_show_hint("进关失败，详见日志")


func _on_back_pressed() -> void:
	GlobalUtils.change_scene(START_MENU_SCENE)


## 层底提示：停留 2 秒（原版没有这段，见 `docs/备忘.md` 的裁剪）
func _show_hint(text: String) -> void:
	_hint.text = text
	_hint.visible = true
	_hint_timer = HINT_DURATION


func _show_tooltip(index: int) -> void:
	var text := _tooltip_text(index)
	if text.is_empty():
		_hide_tooltip()
		return
	var font := _tooltip_label.get_theme_font("font")
	var font_size := _tooltip_label.get_theme_font_size("font_size")
	var text_width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var text_height := font.get_height(font_size)
	_tooltip_label.text = text
	_tooltip_label.size = Vector2(text_width, text_height)
	_tooltip.size = Vector2(text_width + 10.0, text_height + 4.0)
	## 原版 `mX = 按钮宽度/2 + 按钮 X`、`mY = 按钮 Y`，`mCenter` 让框以这个 X 居中
	var card: Control = _cards_by_index[index]
	var pos := Vector2(card.position.x + CARD_SIZE.x * 0.5 - _tooltip.size.x * 0.5,
		card.position.y)
	pos.x = clampf(pos.x, 0.0, STAGE_SIZE.x - _tooltip.size.x)
	pos.y = clampf(pos.y, 0.0, STAGE_SIZE.y - _tooltip.size.y)
	_tooltip.position = pos
	_tooltip_label.position = Vector2(5.0, 2.0)
	_tooltip.visible = true


func _hide_tooltip() -> void:
	_tooltip.visible = false


## 锁住的「下一关」上原版会显示的提示文案（`ChallengeScreen::UpdateToolTip`）
func _tooltip_text(index: int) -> String:
	if _more_trophies_needed(index) <= 0 or _trophies_needed(index) > 1:
		return ""
	var finished := _has_finished_adventure()
	if _page == ChallengeDefs.PAGE_PUZZLE:
		if not finished and ChallengeDefs.puzzle_local_index(index) == 3:
			return TOOLTIP_FINISH_ADVENTURE
		return TOOLTIP_MORE_IZOMBIE if ChallengeDefs.is_izombie_group(index) \
			else TOOLTIP_MORE_SCARY_POTTER
	if not finished:
		return TOOLTIP_FINISH_ADVENTURE
	if _page == ChallengeDefs.PAGE_SURVIVAL:
		return TOOLTIP_SURVIVAL_10 if ChallengeDefs.is_endless(index) else TOOLTIP_MORE_SURVIVAL
	return TOOLTIP_MORE_CHALLENGE


func _play_sfx(path: String) -> void:
	SoundManager.play_sfx_with_pool(AssetRegistry.get_audio(path))
#endregion
