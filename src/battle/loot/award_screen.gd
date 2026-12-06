class_name AwardScreen
extends Control
## 关卡奖励颁奖屏（原版 `Lawn/Widget/AwardScreen.cpp`）。
##
## 点开战利品、棋盘淡出之后盖上来的一整屏：新植物卡 / 奖杯 / 铁铲 / 年鉴 / 车钥匙 /
## 玉米卷 / 洒水壶 / 僵尸纸条 / 银·金向日葵，各有各的版面（原版 `AwardScreen::Draw()` 的分支）。
##
## 版面按原版 800x600 板坐标摆，整块在窗口里居中（超宽屏两边留黑边）。
## 文案一律照原版中文 LawnStrings 的键（`[NEW_PLANT]` / `[GOT_TROPHY]` / `[FOUND_NOTE]` …；
## 字符串表在原版 `properties/LawnStrings.txt`），改字先查那张表，别自己写。
## 例外只有两处：`MONEY_BAG` 这一屏原版没有、奖杯第三行的模式判定没接，注释里都标了。
##
## 用法（`AwardLauncher.enter()` 切进来的整屏场景）：
##   AwardLauncher.enter({loot_id, level, adventure, award_override, next_level})
##   ## 本场景 _ready() 里 AwardLauncher.take()，填版面、接按钮
##   ## 「下一关 / 继续」→ 下一关战斗场景（`BattleLauncher`）/ 终关第二屏（制作名单纸条）
##   ## 右上角「主菜单」→ 主菜单
##
## 也可以直接 `AwardScreen.new()` 叠在某个宿主上（旧用法）：不取参数、只发两个信号，
## 由宿主自己 await `start_pressed` / `menu_pressed`。

## 主按钮（原版 `AwardScreen::StartButtonPressed()`：下一关 / 继续 / 主菜单）
signal start_pressed
## 右上角「主菜单」（原版 `mMenuButton`；首通前 3 关不画）
signal menu_pressed

#region 版面常量（原版 `AwardScreen` 的像素坐标）
const BOARD_SIZE := Vector2(800.0, 600.0)
const BACK_TEXTURE := "res://pak/images/AwardScreen_Back.jpg"
## 纸条底纸：`pak/images/ZombieNote.jpg`（颜色）+ `ZombieNote_.png`（alphagrid）烘成的 RGBA，
## 撕边全在 alpha 里；直接铺 jpg 会是一个矩形纸块（pak 里那张 `_` 结尾的只是蒙版，见 docs/备忘）
const NOTE_PAPER_TEXTURE := "res://assets/image/ui/ui_common/zombie_note.png"
const BUTTON_TEXTURE := "res://pak/images/SeedChooser_Button.png"
const BUTTON_GLOW_TEXTURE := "res://pak/images/SeedChooser_Button_Glow.png"
const BUTTON2_TEXTURE := "res://pak/images/SeedChooser_Button2.png"
const BUTTON2_GLOW_TEXTURE := "res://pak/images/SeedChooser_Button2_Glow.png"
const PACKET_SCENE := "res://src/battle/card/seed_packet_ui.tscn"

## 标题 / 奖励名的**基线**（原版 `DrawBottom()` 的 `TodDrawString(..., 400, 58)` / `(..., 400, 326)`；
## `ImageFont::DrawStringEx` 的 y 是基线 —— 文字从 `基线 - ascent` 起画，不是顶着 y 画）
const TITLE_BASELINE := 58.0
const AWARD_BASELINE := 326.0
## 纸条版标题基线（原版 `TodDrawString(..., 70, FONT_DWARVENTODCRAFT24, ...)`）
const NOTE_TITLE_BASELINE := 70.0
## 说明文字框（原版 `TodDrawStringWrapped` 的 `Rect(285, 360, 230, 90)`，框内水平 + 垂直居中）
const MESSAGE_RECT := Rect2(285.0, 360.0, 230.0, 90.0)
## 字号照原版字体点号（`FONT_DWARVENTODCRAFT24` / `FONT_DWARVENTODCRAFT18YELLOW` / `FONT_BRIANNETOD16`）
const TITLE_FONT_SIZE := 24
const AWARD_FONT_SIZE := 18
const MESSAGE_FONT_SIZE := 16
## 道具类贴图画在棋盘中间的上方（原版 y=137 / 160）
const ITEM_TOP := 137.0
const SMALL_ITEM_TOP := 160.0
## 颁奖屏上向日葵奖杯按 0.5 画（原版 0.7 会顶到标题、压住奖励名，这里按版面收进画框里）
const AWARD_SUNFLOWER_SCALE := 0.5
## 主按钮 / 右上角按钮（原版 324,500,156,42 / 677,16,111,26）
const START_RECT := Rect2(324.0, 500.0, 156.0, 42.0)
const MENU_RECT := Rect2(677.0, 16.0, 111.0, 26.0)
## 白场淡入时长（原版 `mFadeInCounter = 180`，60fps ≈ 3 秒）
const FADE_SECONDS := 3.0
## 金色（原版 `Color(213,159,43)`）：标题与奖励名**同一个色** —— 奖励名用的
## `FONT_DWARVENTODCRAFT18YELLOW` 贴图本身就是这个金色，`DrawString` 传的 `Color::White` 只是「不染色」
const GOLD_COLOR := Color(0.835, 0.624, 0.169)
## 纸条标题色（原版 `Color(255,200,0)`）
const NOTE_TITLE_COLOR := Color(1.0, 0.784, 0.0)
## 说明文字色（原版 `Color(40, 50, 90)`）
const MESSAGE_COLOR := Color(0.157, 0.196, 0.353)
## 两行金字外面的那圈黑边：原版位图字自带半透明黑边，不是实心黑 ——
## `pak/data/DwarvenTodcraft24.png` 黑 alpha 107（≈42%）、`DwarvenTodcraft18Yellow.png` 黑 alpha 64（≈25%）
const TITLE_OUTLINE := Color(0.0, 0.0, 0.0, 0.42)
const TITLE_OUTLINE_SIZE := 2
const AWARD_OUTLINE := Color(0.0, 0.0, 0.0, 0.25)
const AWARD_OUTLINE_SIZE := 2
#endregion

## 战利品定义（`present()` 给）
var _loot: LootDef = null
## 这一屏画哪一版（原版 `AwardScreen::Draw()` 的 `mAwardType` + `aLevel` 分支合起来）
##
## 平时 = 战利品的 [member LootDef.award]；主线最后一关例外：掉的是银向日葵，
## 颁奖屏放的却是 `AWARD_CREDITS_ZOMBIENOTE`（终点那张制作名单纸条）。
var _kind: int = LootDef.Award.TROPHY
## 纸条编号（1..5；`CREDITS_NOTE` 固定 5）
var _note_index := 0
## 通关的是第几关（纸条 / 里程碑用；迷你游戏为 0）
var _level := 0
## 是不是冒险模式（决定按钮文案）
var _adventure := true
## 按下主按钮后要去哪一关（`AwardLauncher` 参数给；0 = 回主菜单）
var _next_level := 0
## 是否已经发起离屏（防连点重复切场景）
var _closing := false
## 淡入用的 Tween（终关第二屏同屏重画时要先停掉上一段，免得两条 tween 抢 alpha）
var _fade_tween: Tween = null

## 800x600 版面
var _panel: Control = null
var _back: TextureRect = null
var _note_back: TextureRect = null
var _note_paper: TextureRect = null
var _note_art: TextureRect = null
var _title: Label = null
var _award: Label = null
var _message: Label = null
var _art: TextureRect = null
var _packet: Control = null
var _start: TextureButton = null
var _start_label: Label = null
var _menu: TextureButton = null
var _fade: ColorRect = null


func _ready() -> void:
	_build()
	visible = false
	## 按钮在这里自己接（独立场景时由本屏收尾；宿主叠层用法仍只发信号）
	start_pressed.connect(_on_start_pressed)
	menu_pressed.connect(_on_menu_pressed)
	if AwardLauncher.has_pending():
		_apply_launch_payload(AwardLauncher.take())


#region 装配
## 静态骨架：黑边 / 底板 / 三行文字 / 放画的槽 / 两个按钮 / 白场
func _build() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var letterbox := ColorRect.new()
	letterbox.name = "Letterbox"
	letterbox.color = Color.BLACK
	letterbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	letterbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(letterbox)

	_panel = Control.new()
	_panel.name = "Board"
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_panel)
	_panel.size = BOARD_SIZE
	_center_panel()
	resized.connect(_center_panel)

	_back = _texture_rect(BACK_TEXTURE)
	_back.name = "Back"
	_back.size = BOARD_SIZE
	_panel.add_child(_back)

	_note_back = _texture_rect("")
	_note_back.name = "NoteBack"
	_note_back.size = BOARD_SIZE
	_note_back.visible = false
	_panel.add_child(_note_back)

	_note_paper = _texture_rect(NOTE_PAPER_TEXTURE)
	_note_paper.name = "NotePaper"
	_note_paper.position = Vector2(75.0, 60.0)
	_note_paper.visible = false
	_panel.add_child(_note_paper)

	_note_art = _texture_rect("")
	_note_art.name = "NoteArt"
	_note_art.visible = false
	_panel.add_child(_note_art)

	_title = UiStyle.label("", TITLE_FONT_SIZE, GOLD_COLOR)
	_title.name = "Title"
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_place_on_baseline(_title, TITLE_FONT_SIZE, TITLE_BASELINE)
	_add_outline(_title, TITLE_OUTLINE, TITLE_OUTLINE_SIZE)
	_panel.add_child(_title)

	_award = UiStyle.label("", AWARD_FONT_SIZE, GOLD_COLOR)
	_award.name = "Award"
	_award.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_place_on_baseline(_award, AWARD_FONT_SIZE, AWARD_BASELINE)
	_add_outline(_award, AWARD_OUTLINE, AWARD_OUTLINE_SIZE)
	_panel.add_child(_award)

	_message = UiStyle.label("", MESSAGE_FONT_SIZE, MESSAGE_COLOR)
	_message.name = "Message"
	_message.position = MESSAGE_RECT.position
	_message.size = MESSAGE_RECT.size
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_panel.add_child(_message)

	_art = _texture_rect("")
	_art.name = "Art"
	_art.visible = false
	_panel.add_child(_art)

	_start = _make_button(START_RECT, BUTTON_TEXTURE, BUTTON_GLOW_TEXTURE)
	_start.name = "StartButton"
	_start.pressed.connect(func() -> void: start_pressed.emit())
	_start_label = _start.get_node(^"Label") as Label
	_panel.add_child(_start)

	_menu = _make_button(MENU_RECT, BUTTON2_TEXTURE, BUTTON2_GLOW_TEXTURE)
	_menu.name = "MenuButton"
	_menu.pressed.connect(func() -> void: menu_pressed.emit())
	var menu_label := _menu.get_node(^"Label") as Label
	menu_label.text = "主菜单"
	menu_label.add_theme_font_size_override("font_size", 14)
	menu_label.add_theme_color_override("font_color", Color(0.165, 0.165, 0.353))
	_menu.visible = false
	_panel.add_child(_menu)

	_fade = ColorRect.new()
	_fade.name = "Fade"
	_fade.color = Color.WHITE
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_fade)


## 填入这一件战利品，然后开始淡入
##
## [param loot] 战利品定义；[param level] 通关的关卡号（冒险；迷你游戏传 0）；
## [param adventure] 是否冒险模式（决定按钮文案与版面分支）；
## [param award_override] 指定画哪一版（-1 = 跟战利品走；主线终关用 `CREDITS_NOTE`）。
func present(loot: LootDef, level: int, adventure: bool = true,
		award_override: int = -1) -> void:
	_loot = loot
	_level = level
	_adventure = adventure
	_kind = award_override if award_override >= 0 else (loot.award if loot != null
		else LootDef.Award.TROPHY)
	_note_index = loot.note_index if loot != null else 0
	if _kind == LootDef.Award.CREDITS_NOTE:
		_note_index = 5
	_fill()
	visible = true
	_fade_in()


## 按奖励类型填版面（原版 `AwardScreen::Draw()` 的分支）
func _fill() -> void:
	if _loot == null:
		return
	_back.visible = _kind != LootDef.Award.NOTE and _kind != LootDef.Award.CREDITS_NOTE
	_note_back.visible = false
	_note_paper.visible = false
	_note_art.visible = false
	_art.visible = false
	_fade.color = Color.WHITE
	## 换版面时把纸条那套改过的文字位置 / 颜色复位
	_place_on_baseline(_title, TITLE_FONT_SIZE, TITLE_BASELINE)
	_title.add_theme_color_override("font_color", GOLD_COLOR)
	_clear_packet()
	match _kind:
		LootDef.Award.SEED_PACKET:
			_fill_seed()
		LootDef.Award.TROPHY:
			## [GOT_TROPHY] / [TROPHY]；原版第三行按模式与奖杯数在 [CHALLENGE_UNLOCKED] /
			## [GET_MORE_TROPHIES] 之间选，本项目只有一条挑战关、通关后没有新迷你游戏解锁，固定用后者
			_fill_item("你得到了一座奖杯！", "奖杯", "继续收集奖杯吧！",
				LootRegistry.TROPHY_TEXTURE, 1.0, ITEM_TOP)
		LootDef.Award.SHOVEL:
			_fill_item("你得到一把铁铲！", "铁铲", "让你挖出一株植物",
				LootRegistry.SHOVEL_TEXTURE, 1.0, ITEM_TOP)
		LootDef.Award.ALMANAC:
			_fill_item("你发现了大图鉴！", "大图鉴", "记载所有你遇到的植物和僵尸",
				LootRegistry.ALMANAC_TEXTURE, 1.0, SMALL_ITEM_TOP)
		LootDef.Award.CAR_KEYS:
			_fill_item("你发现了疯子戴夫的车钥匙！", "疯子戴夫的车钥匙",
				"你现在可以访问\n疯子戴夫的商店了！",
				LootRegistry.CAR_KEYS_TEXTURE, 1.0, SMALL_ITEM_TOP)
		LootDef.Award.TACO:
			_fill_item("你发现了一个玉米卷！", "玉米卷", "这个玉米卷到底能做什么呢？",
				LootRegistry.TACO_TEXTURE, 1.0, SMALL_ITEM_TOP)
		LootDef.Award.WATERING_CAN:
			_fill_item("你发现了个洒水壶！", "洒水壶", "现在你可以玩\n花园模式了！",
				LootRegistry.WATERING_CAN_TEXTURE, 1.0, SMALL_ITEM_TOP)
		LootDef.Award.NOTE:
			_fill_note()
		LootDef.Award.CREDITS_NOTE:
			_fill_credits_note()
		LootDef.Award.SILVER_SUNFLOWER:
			_fill_item("你击败了僵尸之王！", "白银向日葵奖杯",
				"祝贺！你成功地挡住了僵尸的进攻！现在，你的草坪安全了……不过这只是暂时的！",
				LootRegistry.SUNFLOWER_TROPHY_TEXTURE, AWARD_SUNFLOWER_SCALE,
				130.0, Rect2(0.0, 0.0, LootRegistry.SUNFLOWER_TROPHY_CEL.size.x,
					LootRegistry.SUNFLOWER_TROPHY_CEL.size.y))
		LootDef.Award.GOLD_SUNFLOWER:
			_fill_item("你得到了黄金向日葵奖杯", "黄金向日葵奖杯",
				"哇！你赢得了全部的奖杯！现在是时候挑战更多的无限模式了！还有，别忘了照顾你的花园！",
				LootRegistry.SUNFLOWER_TROPHY_TEXTURE, AWARD_SUNFLOWER_SCALE,
				130.0, Rect2(LootRegistry.SUNFLOWER_TROPHY_CEL.size.x, 0.0,
					LootRegistry.SUNFLOWER_TROPHY_CEL.size.x,
					LootRegistry.SUNFLOWER_TROPHY_CEL.size.y))
		LootDef.Award.MONEY_BAG:
			## 原版没有这一屏（重复通关只掉金币），文案是本项目自己补的
			_fill_item("获得钱袋", "钱袋", "重打过的关卡只给一袋金币。",
				LootRegistry.MONEY_BAG_TEXTURE, 1.0, ITEM_TOP)
	_style_buttons()


## 新植物：整张种子包按 2 倍画在 (350,129)（原版 `DrawAwardSeed()` 的 `SetScale(2,2,350,129)`）
##
## 第三行是植物的一句话说明（原版 `Plant::GetToolTip()` → `[<植物名>_TOOLTIP]`）；
## 模组植物没写 `desc` 时退回「阳光 / 冷却」这行统计，别留个空框。
func _fill_seed() -> void:
	_title.text = "你得到一株新植物！"
	var plant := PlantRegistry.find(ModLoader.registries, _loot.plant_id)
	_award.text = _loot.display_name
	if plant == null:
		_message.text = ""
	elif not plant.desc.is_empty():
		_message.text = plant.desc
	else:
		_message.text = "阳光 %d　冷却 %s 秒" % [plant.sun_cost,
			_format_seconds(plant.refresh_seconds)]
	_packet = AssetRegistry.instantiate(PACKET_SCENE)
	if _packet == null:
		Log.error("颁奖屏：种子包卡面场景实例化失败（%s）" % PACKET_SCENE)
		return
	_packet.name = "Packet"
	_packet.position = Vector2(350.0, 129.0)
	_packet.scale = Vector2(2.0, 2.0)
	_panel.add_child(_packet)
	var widget := _packet as SeedPacketWidget
	if widget != null and plant != null:
		widget.setup(0, CardDef.from_plant_def(plant))
		widget.set_chooser_mode()
	## 卡面在颁奖屏上只当画看，别抢按钮的点击
	var button := _packet.get_node_or_null(^"Button") as Button
	if button != null:
		button.mouse_filter = Control.MOUSE_FILTER_IGNORE


## 纸条：背景 + 信纸 + 这一张的正文图（原版 `aLevel == 10/20/30/40/50` 那几支）
func _fill_note() -> void:
	_note_back.visible = true
	_note_paper.visible = true
	_note_art.visible = true
	_note_index = clampi(_note_index, 1, 5)
	_note_back.texture = AssetRegistry.get_texture(
		"res://pak/images/background2.jpg" if _note_index % 2 == 0 else "res://pak/images/background1.jpg")
	_note_back.size = BOARD_SIZE
	_note_paper.position = Vector2(80.0, 80.0)
	## 正文图同样是烘过的 RGBA（颜色 = `ZombieNote*Black`，alpha = 同名的白字幕版）；
	## pak 里 `ZombieNoteN.png` 只是**蒙版**（白字黑底），直接当贴图会铺一块黑底
	var art_path := "res://assets/image/ui/ui_common/zombie_note_final.png" if _note_index == 5 \
		else "res://assets/image/ui/ui_common/zombie_note_%d.png" % _note_index
	_note_art.texture = AssetRegistry.get_texture(art_path)
	_note_art.position = _note_art_position(_note_index)
	_note_art.size = _note_art.texture.get_size() if _note_art.texture != null else Vector2.ZERO
	_show_note_title()
	_fade.color = Color.BLACK


## 主线终点那张「制作名单」纸条（原版 `AWARD_CREDITS_ZOMBIENOTE`：BOSS 背景 + 大写纸条）
func _fill_credits_note() -> void:
	_note_back.visible = true
	_note_paper.visible = true
	_note_art.visible = true
	_note_back.texture = AssetRegistry.get_texture("res://pak/images/background6boss.jpg")
	_note_back.size = BOARD_SIZE
	_note_paper.position = Vector2(75.0, 60.0)
	## 制作名单也是颜色 + alphagrid 两张（`Credits_ZombieNoteBlack` / `Credits_ZombieNote`），已烘成 RGBA
	_note_art.texture = AssetRegistry.get_texture(
		"res://assets/image/ui/ui_common/credits_zombie_note.png")
	_note_art.position = Vector2(149.0, 103.0)
	_note_art.size = Vector2(475.0, 325.0)
	_show_note_title()
	_fade.color = Color.WHITE


## 纸条版面的标题（原版 `FONT_DWARVENTODCRAFT24` / `Color(255,200,0)` / 基线 y=70）
func _show_note_title() -> void:
	_title.text = "你发现了张纸条"
	_title.add_theme_color_override("font_color", NOTE_TITLE_COLOR)
	_place_on_baseline(_title, TITLE_FONT_SIZE, NOTE_TITLE_BASELINE)
	_award.text = ""
	_message.text = ""


## 每张纸条的正文图落点（原版 `AwardScreen::Draw()` 里的坐标）
func _note_art_position(index: int) -> Vector2:
	match index:
		1:
			return Vector2(131.0, 132.0)
		2:
			return Vector2(133.0, 127.0)
		3:
			return Vector2(120.0, 117.0)
		4:
			return Vector2(102.0, 117.0)
		_:
			return Vector2(114.0, 138.0)


## 一件道具类的版面：标题 / 名字 / 说明 / 居中的贴图
##
## [param top] >= 0 时按原版「贴图顶边落在 top」摆；传 -1 表示按棋盘居中摆（向日葵奖杯）。
func _fill_item(title: String, award: String, message: String, texture_path: String,
		scale_value: float, top: float, region: Rect2 = Rect2()) -> void:
	_title.text = title
	_award.text = award
	_message.text = message
	_art.visible = true
	var texture := AssetRegistry.get_texture(texture_path)
	if texture == null:
		Log.error("颁奖屏：贴图取不到（%s）" % texture_path)
		_art.visible = false
		return
	if region.size.x > 0.0:
		var atlas := AtlasTexture.new()
		atlas.atlas = texture
		atlas.region = region
		_art.texture = atlas
	else:
		_art.texture = texture
	## `TextureRect` 只看 size，`scale` 不再叠乘
	_art.size = _art.texture.get_size() * scale_value
	var y := top if top >= 0.0 else (BOARD_SIZE.y - _art.size.y) * 0.5
	_art.position = Vector2((BOARD_SIZE.x - _art.size.x) * 0.5, y)
#endregion


#region 按钮 / 淡入
## 按钮文案与右上角按钮的显隐（原版 `AwardScreen::AwardScreen()` 的分支）
##
## 原版按 `GetLevel()`（= 通关关号 + 1）判：15 / 25 / 35 / 45 是「继续」（15 原本是「查看图鉴」），
## 其余「下一关」；已经通关过一轮（`HasFinishedAdventure()`）或非冒险模式一律「继续」且不给右上角。
func _style_buttons() -> void:
	if not _adventure:
		_start_label.text = "主菜单"
		_menu.visible = false
		return
	var profile := UserManager.get_current_profile()
	var finished := profile != null and profile.finished_adventure > 0
	var next_level := _level + 1
	if _kind == LootDef.Award.CREDITS_NOTE or finished:
		_start_label.text = "继续"
		_menu.visible = false
		return
	## 本项目没有图鉴屏：第 15 关那张（原版「查看图鉴」）也走「继续」
	if next_level in [15, 25, 35, 45]:
		_start_label.text = "继续"
	else:
		_start_label.text = "下一关！"
	## 原版：`!HasFinishedAdventure() && aLevel <= 3` 时不给「主菜单」（前两关一路打下去）
	_menu.visible = next_level > 3


## 淡入：整屏白（纸条是黑）从 1 淡到 0（原版 `mFadeInCounter` 180 帧）
func _fade_in() -> void:
	_fade.visible = true
	_fade.modulate = Color(1, 1, 1, 1)
	if _fade_tween != null and _fade_tween.is_valid():
		_fade_tween.kill()
	_fade_tween = create_tween()
	_fade_tween.tween_property(_fade, "modulate:a", 0.0, FADE_SECONDS)
	_fade_tween.finished.connect(func() -> void: _fade.visible = false)
#endregion


#region 场景入口（独立场景）
## 取 `AwardLauncher` 的参数填版面；战利品没登记就回主菜单，不留在空屏
func _apply_launch_payload(payload: Dictionary) -> void:
	_next_level = int(payload.get("next_level", 0))
	var loot_id := StringName(payload.get("loot_id", ""))
	var loot := LootRegistry.find(ModLoader.registries, loot_id)
	if loot == null:
		Log.error("颁奖屏：战利品「%s」取不到，回主菜单" % String(loot_id))
		BattleLauncher.leave_to_start_menu()
		return
	present(loot, int(payload.get("level", 0)), bool(payload.get("adventure", true)),
		int(payload.get("award_override", -1)))
	Log.info("颁奖屏：展示 %s（第 %d 关 / 下一关 %d）"
		% [loot.display_name, _level, _next_level])


## 主按钮（原版 `AwardScreen::StartButtonPressed()`）：下一关 / 继续 / 主菜单
##
## 首通第 50 关要**连看两张**：先银向日葵，按「继续」再盖制作名单纸条（原版那一支），
## 看完纸条回主菜单（原版进滚名单屏，本项目没做）。
func _on_start_pressed() -> void:
	if _closing:
		return
	if _kind == LootDef.Award.CREDITS_NOTE:
		_leave_to_menu()
		return
	if _adventure and _level == 50:
		present(_loot, _level, _adventure, LootDef.Award.CREDITS_NOTE)
		return
	if _adventure and _next_level > 0:
		_closing = true
		var entry := AdventureProgress.build_entry(_next_level)
		if entry.is_empty() or not BattleLauncher.enter(entry):
			Log.error("颁奖屏：下一关（第 %d 关）进不去，回主菜单" % _next_level)
			BattleLauncher.leave_to_start_menu()
		return
	_leave_to_menu()


## 右上角「主菜单」
func _on_menu_pressed() -> void:
	if _closing:
		return
	_leave_to_menu()


func _leave_to_menu() -> void:
	if _closing:
		return
	_closing = true
	BattleLauncher.leave_to_start_menu()
#endregion


#region 内部
## 800x600 版面在窗口里居中（超宽屏两边留黑边；窗口尺寸变了跟着挪）
func _center_panel() -> void:
	if _panel == null:
		return
	_panel.position = ((size - BOARD_SIZE) * 0.5).round()


## 一个 `TextureRect`（默认按贴图原尺寸；路径为空时建个空壳等后面填）
##
## `STRETCH_SCALE`：尺寸只认 `size`（原版 `DrawImage` 的口径，贴图 2 倍图要我们自己去缩）。
func _texture_rect(path: String) -> TextureRect:
	var rect := TextureRect.new()
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	if not path.is_empty():
		rect.texture = AssetRegistry.get_texture(path)
		if rect.texture != null:
			rect.size = rect.texture.get_size()
	return rect


## 一块贴图按钮（原版 `IMAGE_SEEDCHOOSER_BUTTON` 那套：底图 + 悬停高光 + 文字）
func _make_button(rect: Rect2, texture_path: String, glow_path: String) -> TextureButton:
	var button := TextureButton.new()
	button.position = rect.position
	button.size = rect.size
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var texture := AssetRegistry.get_texture(texture_path)
	button.texture_normal = texture
	button.texture_hover = texture
	button.texture_pressed = texture
	var glow := _texture_rect(glow_path)
	glow.name = "Glow"
	glow.visible = false
	glow.size = rect.size
	button.add_child(glow)
	var label := UiStyle.label("", 20, Color(0.835, 0.624, 0.169))
	label.name = "Label"
	label.size = rect.size
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(label)
	button.mouse_entered.connect(func() -> void: glow.visible = true)
	button.mouse_exited.connect(func() -> void: glow.visible = false)
	return button


## 文字描边（原版两行金字各带一圈半透明黑边，见 `*_OUTLINE` 常量）
func _add_outline(label: Label, color: Color, size: int) -> void:
	label.add_theme_color_override("font_outline_color", color)
	label.add_theme_constant_override("outline_size", size)


## 把一行字摆到原版基线上
##
## 原版 `TodDrawString` / `ImageFont::DrawStringEx` 的 y 是**基线**（字从 `y - ascent` 起画），
## Godot `Label` 没有基线对齐，只能反推绘制矩形：框顶 = 基线 - ascent、框高 = ascent + descent，
## 竖直 TOP 对齐后基线正好落在 `baseline`。别改成「居中 + 拍一个框高」去凑，字号一变就又偏。
func _place_on_baseline(label: Label, font_size: int, baseline: float) -> void:
	var face := UiStyle.font()
	var ascent := float(font_size)
	var descent := 0.0
	if face != null:
		ascent = face.get_ascent(font_size)
		descent = face.get_descent(font_size)
	label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	label.position = Vector2(0.0, baseline - ascent)
	label.size = Vector2(BOARD_SIZE.x, ascent + descent)


## 冷却秒数：整数就不带小数点（60 秒 → "60"，7.5 秒 → "7.5"）
func _format_seconds(seconds: float) -> String:
	if is_equal_approx(seconds, roundf(seconds)):
		return "%d" % int(roundf(seconds))
	return "%.1f" % seconds


## 换一件战利品前把上一张卡面拆掉
func _clear_packet() -> void:
	if _packet != null and is_instance_valid(_packet):
		_packet.queue_free()
	_packet = null
#endregion
