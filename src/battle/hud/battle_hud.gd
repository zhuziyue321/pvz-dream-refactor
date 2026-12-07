class_name BattleHud
extends Control
## 战斗 HUD（原版 `Board` 上那一圈常驻 UI）：卡槽 + 铲子 + 菜单 + 波次进度条 + 大字提示。
##
## **一个独立场景**（`src/battle/hud/battle_hud.tscn`），不再散在战斗场景里拼 Label。
## 内部所有坐标都是原版 800x600 棋盘坐标，`Board` 这个容器由宿主用
## `place_at(origin)` 摆到底图左上角（800x600 底图在 1066x600 视口里是 (133, 0)）。
##
## 逐元素照原版 `Board::Draw*` / `SeedPacket.cpp`：
##   · 卡槽 `SeedBank.png` 446x87 在 (0,0)；卡片 y=8；卡槽 > 6 时右端延长
##     （`Board::GetSeedBankExtraWidth()`，见 `SeedBankWidget`）；
##   · 铲子 `ShovelBank.png` 70x72 在 (456 + extra, 0)（`Board::GetShovelButtonRect()`），
##     底板上叠 `Shovel_hi_res.png` 0.5 倍画在 (+5, +5)（`Board::DrawShovel()`）；
##     拿起铲子时这块图标不画、改由光标带着走（`CursorObject` 落点 = 鼠标 - (25, 35)，
##     里面再 0.5 倍画在 (22, -22)，合起来铲子左上角 = 鼠标 + (-3, -57)）；
##   · 菜单按钮木牌三段 `button_left/middle/right` 总宽 117、高 46，在 (681, -10)
##     （`Board::Board()` 的 `mMenuButton->Resize(681, -10, 117, 46)`，`mDrawStoneButton`）；
##     按下时三段与文字整体 +1 像素、换 down 那一组图；
##   · 波次进度条 `FlagMeter.png` 在 (600, 575)：底帧 (0,0,158,27)，进度帧 (0,27,158,27)，
##     进度段右端固定、往左长 0~143；每 10 波画一面旗（`FlagMeterParts.png` 三帧：
##     僵尸头 / 杆 / 旗，画在进度段**之上**）；「关卡进度」小牌子 `FlagMeterLevelProgress.png`
##     在 (638, 589)；第一波发出来之前整条不画（`Board::DrawProgressMeter()` / `HasProgressMeter()`）；
##   · 「一大群僵尸即将来袭」用 `APPROACHING.png` 居中、顶边 y=302（原版 28 号字基线 330），
##     在旗帜波**之前** 7.5 秒就出现（`MESSAGE_STYLE_HUGE_WAVE`）；最后一波 `FinalWave.png`
##     在 (220, 290)（`REANIM_FINAL_WAVE` 的终帧位置）。两张图挂场景自己的 `TopHudLayer`
##     （CanvasLayer 9），见下。
##
## 层：本 HUD 挂在 `HudLayer`(-1)，与卡槽栏同层——原版卡槽 / 铲子 / 菜单木牌确实画在
## `RENDER_LAYER_UI_BOTTOM`(100000)，比草坪 / 植物 / 僵尸（200000~307000）**低**，所以那几件留在
## `Board` 下不动。进度条 / 钱库 / 大字不一样：原版分别在 `RENDER_LAYER_UI_TOP`(700000) /
## `RENDER_LAYER_COIN_BANK`(600000)，压在草坪之上、让给 `CursorObject`，所以它们挪进场景自己的
## `TopHudLayer`（CanvasLayer 9，见下）。`z_index` 只在同一 CanvasLayer 内比较，跨层只看 `layer`。
##
## 本类只做表现与点击：卡槽状态在 `SeedBank`（`src/core/card/seed_bank.gd`），
## 波次状态在 `BattleFlow`，宿主每帧/每波把值写进来。种植 / 出怪还没接，
## 所以铲子只切「拿在手上」的光标（见 `docs/模块/卡槽.md`）。
##
## 草坪上不画任何自造文字：原版战斗画面只有卡槽阳光 / 卡片价 / 菜单木牌字，
## 波次与「一大群僵尸即将来袭」走 `APPROACHING.png` / `FinalWave.png` 图片。

## 卡槽拿起一张卡（index, card）
signal packet_selected(index: int, card: CardDef)
## 放下手里的卡
signal packet_deselected
## 点了一张现在不能用的卡（原因已拼好）
signal packet_rejected(index: int, reason: String)
## 点了右上角的菜单按钮（暂停菜单由宿主弹）
signal menu_pressed
## 铲子状态变了（true = 拿在手上）
signal shovel_toggled(held: bool)

## 原版棋盘尺寸（`BOARD_WIDTH` / `BOARD_HEIGHT`）
const BOARD_SIZE := Vector2(800.0, 600.0)
## 卡槽栏场景
const SEED_BANK_SCENE := "res://src/battle/card/seed_bank_ui.tscn"
## 铲子底板贴图；按钮上的图标与跟手光标用同一张 `Shovel_hi_res.png`（`IMAGE_SHOVEL_HI_RES`，
## 见 `Board::DrawShovel()` 与 `CursorObject::Draw()`），不是低清 `Shovel.png`。
const SHOVEL_BANK_TEXTURE := "res://pak/images/ShovelBank.png"
## 菜单木牌三段（按下态另有一组）
const MENU_NORMAL_TEXTURES: Array[String] = [
	"res://pak/images/button_left.png",
	"res://pak/images/button_middle.png",
	"res://pak/images/button_right.png",
]
const MENU_DOWN_TEXTURES: Array[String] = [
	"res://pak/images/button_down_left.png",
	"res://pak/images/button_down_middle.png",
	"res://pak/images/button_down_right.png",
]
## 木牌三段宽（36 + 46 + 35 = 117，正好原版菜单按钮宽）
const MENU_SEGMENT_WIDTHS: Array[float] = [36.0, 46.0, 35.0]
## 按下时图与字整体右移 / 下移 1 像素（原版 `DrawStoneButton()` 的 `aImageX++` / `aFontX++`）
const MENU_PRESS_OFFSET := Vector2(1.0, 1.0)
## 木牌文字色：原版 `FONT_DWARVENTODCRAFT18GREENINSET`（绿字 + 深绿内嵌边），
## 悬停换 `...18BRIGHTGREENINSET`；这里与 `PvzStoneButton` 的石按钮取同一组色
const MENU_TEXT_COLOR := Color(0.62, 1.0, 0.5, 1.0)
const MENU_TEXT_HOVER := Color(0.82, 1.0, 0.62, 1.0)

## 铲子底板位置（`GetShovelButtonRect()` 的 x；y 跟卡槽的 0）
const SHOVEL_BANK_X := 456.0
## 铲子图标在底板上的落点与缩放（原版 `DrawShovel()`：`TodDrawImageScaledF(IMAGE_SHOVEL_HI_RES, x + 5, y + 5, 0.5, 0.5)`）
const SHOVEL_ICON_OFFSET := Vector2(5.0, 5.0)
const SHOVEL_ICON_SCALE := 0.5
## 光标子件（原版 `CursorObject`）自身相对鼠标的落点：`CursorObject::Update()`
## 里 `mX = 鼠标X - 25`、`mY = 鼠标Y - 35`（贴图画在这个小控件里，不是直接贴鼠标）
const CURSOR_OBJECT_OFFSET := Vector2(-25.0, -35.0)
## 铲子在光标子件里的落点（`CursorObject::Draw()`：
## `TodDrawImageScaledF(IMAGE_SHOVEL_HI_RES, 22, -22, 0.5, 0.5)`，pos 是左上角）
const SHOVEL_CURSOR_LOCAL := Vector2(22.0, -22.0)
## 铲子光标（左上角）相对鼠标的偏移 = 光标子件偏移 + 子件内落点 = (-3, -57)
const SHOVEL_CURSOR_OFFSET := CURSOR_OBJECT_OFFSET + SHOVEL_CURSOR_LOCAL

## 进度条底板在图集里的帧高（原版上下两帧各 27 高）
const METER_FRAME_HEIGHT := 27.0
## 进度段最大长度（原版 `aClipWidth` 上限 143）
const METER_FILL_MAX := 143.0
## 进度段右端 x（原版 `aCelWidth - aClipWidth + 593` 的右端 = 600 内 151）
const METER_FILL_RIGHT := 151.0
## 僵尸头可走的最右 / 最左 x（原版 `158 - headProgress + 580`，相对底板 -22）
const METER_HEAD_RIGHT := 138.0
const METER_HEAD_LEFT := 3.0
## 旗帜可走的最右 / 最左 x（原版 `aFlagsPosEnd = 590 + 158` → 148、`606` → 6）
const METER_FLAG_RIGHT := 148.0
const METER_FLAG_LEFT := 6.0
## 旗帜升起的高度（原版 `aHeight = 14`）
const FLAG_RAISE := 14.0
## 每几波插一面旗（原版 `GetNumWavesPerFlag()`，冒险模式 10）
const WAVES_PER_FLAG := 10
## 「一大群僵尸即将来袭」的显示时长（原版 `MessageWidget` 的 750 tick = 7.5 秒）
const HUGE_WAVE_WARNING_TIME := 7.5
## 最后一波大字的显示时长（原版那个 reanim 播完就停在那儿，这里给 3 秒）
const FINAL_WAVE_TIME := 3.0
## 卡槽栏出现 / 收起的滑入时长（原版 `TimeSeedBankOnStart` → `TimeSeedBankOnEnd`
## 4000 → 4250 tick = 0.25 秒，`CalcPosition()` 走 `CURVE_EASE_IN_OUT`）
const SEED_BANK_SLIDE_TIME := 0.25
## 卡槽栏收起时的 y：整条底板正好藏到屏幕上沿外（原版 `CutScene::StartLevelIntro()`：
## `mSeedBank->Move(SEED_BANK_OFFSET_X, -IMAGE_SEEDBANK->GetHeight() + WIDESCREEN_OFFSETY)`）
const SEED_BANK_HIDDEN_Y := -87.0
## 钱库（左下角 `coinbank.png` 128x31 在 `(57, 599 - 31)`，原版 `Board::DrawUICoinBank()`）
const COIN_BANK_X := 57.0
## 原版 `DrawUICoinBank()` 画在 `(57, 599 - 31)`，底边贴 599
const COIN_BANK_BOTTOM := 599.0
## 原版 `ShowCoinBank()` 默认亮 1000 tick = 10 秒，最后 15 tick（0.15 秒）淡出
const COIN_BANK_SHOW_SECONDS := 10.0
const COIN_BANK_FADE_SECONDS := 0.15
## 钱数文字色：原版 `Color(180, 255, 90)`，右端对齐 `x + 116`、基线 `y + 24`
const COIN_BANK_TEXT_COLOR := Color(0.706, 1.0, 0.353, 1.0)

## 逻辑卡槽（阳光 / 冷却 / 选中的卡）
var _bank: SeedBank = null
## 卡槽栏控件（运行时从 `seed_bank_ui.tscn` 实例化）
var _seed_bank_ui: SeedBankWidget = null
## 已建好的旗帜（{pole, flag, wave}）
var _flags: Array[Dictionary] = []

## 当前波次 / 总波数（进度条用）
var _wave := 0
var _wave_total := 0
## 波次标记变化时才重建旗帜（避免每帧 free / new）
var _flags_built_for := 0
## 进度条是否允许出现（宿主给；原版 `HasProgressMeter()`：第一波发出来之前不画）
var _progress_enabled := false
## 大字图片剩余时间
var _banner_left := 0.0
## 铲子是否拿在手上
var _shovel_held := false
## 铲子是否已解锁（通关 1-4 之前原版不画这块按钮；由宿主进关时给）
var _shovel_enabled := true
## 选卡界面是否占着卡槽位置（期间卡片与铲子都不画）
var _chooser_mode := false
## 失败过场是否在进行（原版 `CutScene::StartZombiesWon()`：只收菜单木牌与铲子，卡槽照画）
var _zombies_won_mode := false
## 卡槽栏是否已经落到屏幕上（原版过场里它一直在屏幕上方，见 `introduce_seed_bank()`）
var _seed_bank_revealed := false
## 卡槽栏没落下时也单独画铲子（1-5 首周目铲子教学：教完才把传送带放下来）
var _shovel_independent := false
## 卡槽栏落下的补间（重复调用时先掐掉旧的）
var _seed_bank_tween: Tween = null
## 木牌三段 / 文字的原始位置（按下态整体 +1 像素，抬起要还原）
var _menu_base_positions: Array[Vector2] = []
var _menu_label_base := Vector2.ZERO
## 钱库还剩多少 tick 要亮（原版 `mCoinBankFadeCount`；<= 0 不画）
var _coin_bank_left := 0.0

@onready var _board: Control = $Board
@onready var _seed_bank_slot: Control = $Board/SeedBankSlot
@onready var _shovel_button: Control = $Board/ShovelButton
@onready var _shovel_icon: TextureRect = $Board/ShovelButton/Icon
@onready var _shovel_click: Button = $Board/ShovelButton/Click
## 跟手铲子在场景自己的 `CursorLayer`（CanvasLayer 10）里：本 HUD 整体挂在 `HudLayer`(-1)，
## 铲子光标却要跟原版 `CursorObject::Draw()` 一样压在卡槽栏 / 阳光之上
@onready var _shovel_cursor: TextureRect = $CursorLayer/ShovelCursor
@onready var _menu_button: Control = $Board/MenuButton
@onready var _menu_click: Button = $Board/MenuButton/Click
@onready var _menu_segments: Array[TextureRect] = [
	$Board/MenuButton/Left, $Board/MenuButton/Middle, $Board/MenuButton/Right,
]
@onready var _menu_label: Label = $Board/MenuButton/Label
@onready var _progress: Control = $TopHudLayer/ProgressMeter
@onready var _progress_fill: TextureRect = $TopHudLayer/ProgressMeter/Fill
@onready var _progress_head: TextureRect = $TopHudLayer/ProgressMeter/ZombieHead
@onready var _flag_layer: Control = $TopHudLayer/ProgressMeter/Flags
## `TopHudLayer`（CanvasLayer 9）里放原版 UI_TOP / COIN_BANK 那三样：钱库、波次进度条、两张大字。
## 原版它们在 `RENDER_LAYER_COIN_BANK`(600000) / `RENDER_LAYER_UI_TOP`(700000)，都压在草坪实体
## （200000~307000）之上；本 HUD 整体在 `HudLayer`(-1)，留在 `Board` 下就会被植物 / 僵尸盖住
## （大字最先撞上，进度条 / 钱库落在草坪下沿同理）。9 号层仍让给 `UILayer`(10) 的手持物
## （原版 `mCursorObject` 在 9583，比这些都晚画）与暂停 / 结算面板。
## 层内顺序照原版：钱库 → 进度条 → 大字（`std::sort` 同键按插入序近似）。
@onready var _top_hud_layer: CanvasLayer = $TopHudLayer
@onready var _approach: TextureRect = $TopHudLayer/ApproachImage
@onready var _final_wave: TextureRect = $TopHudLayer/FinalWaveImage
@onready var _coin_bank: Control = $TopHudLayer/CoinBank
@onready var _coin_bank_amount: Label = $TopHudLayer/CoinBank/Amount


func _ready() -> void:
	_menu_click.pressed.connect(_on_menu_pressed)
	_menu_click.button_down.connect(_set_menu_down.bind(true))
	_menu_click.button_up.connect(_set_menu_down.bind(false))
	_menu_click.mouse_entered.connect(_set_menu_hover.bind(true))
	_menu_click.mouse_exited.connect(_on_menu_mouse_exited)
	_shovel_click.pressed.connect(_on_shovel_clicked)
	## 木牌按下态要整体挪 1 像素，先记下原位
	_menu_base_positions.clear()
	for segment: TextureRect in _menu_segments:
		_menu_base_positions.append(segment.position)
	_menu_label_base = _menu_label.position
	## 按钮上的铲子图标：原版 0.5 倍画在底板 (5,5)（116x125 → 58x62.5）
	if _shovel_icon.texture != null:
		_shovel_icon.position = SHOVEL_ICON_OFFSET
		_shovel_icon.size = _shovel_icon.texture.get_size() * SHOVEL_ICON_SCALE
	_shovel_cursor.hide()
	_approach.hide()
	_final_wave.hide()
	_progress.hide()
	_coin_bank.position = Vector2(COIN_BANK_X, COIN_BANK_BOTTOM - _coin_bank.size.y)
	_coin_bank_amount.add_theme_color_override("font_color", COIN_BANK_TEXT_COLOR)
	hide_coin_bank()
	## 过场里卡槽整条在屏幕上方，由宿主在对应时机 `introduce_seed_bank()` 放下来
	hide_seed_bank()
	set_process(true)


#region 装配
## 建卡槽栏并把卡槽宽度告诉铲子（铲子位置 = 456 + 卡槽延长宽）
##
## 选卡完成后会用玩家选出的卡组重调一次（`SeedBank` 换内容），所以旧的卡槽栏要先摘掉，
## 不能叠加两份。
func setup(bank: SeedBank) -> bool:
	if _seed_bank_ui != null:
		if is_instance_valid(_seed_bank_ui):
			_seed_bank_slot.remove_child(_seed_bank_ui)
			_seed_bank_ui.queue_free()
		_seed_bank_ui = null
	_bank = bank
	var count := bank.get_count() if bank != null else 0
	if bank != null and count > 0:
		var instance := AssetRegistry.instantiate(SEED_BANK_SCENE)
		_seed_bank_ui = instance as SeedBankWidget
		if _seed_bank_ui == null:
			Log.error("战斗 HUD：卡槽栏场景实例化失败（%s）" % SEED_BANK_SCENE)
			if instance != null:
				instance.free()
			return false
		_seed_bank_slot.add_child(_seed_bank_ui)
		_seed_bank_ui.setup(bank)
		_seed_bank_ui.packet_selected.connect(_on_packet_selected)
		_seed_bank_ui.packet_deselected.connect(func() -> void: packet_deselected.emit())
		_seed_bank_ui.packet_rejected.connect(
			func(index: int, reason: String) -> void: packet_rejected.emit(index, reason))
	else:
		Log.warn("战斗 HUD：本关没有可用卡片，卡槽栏只占位")
	_shovel_button.position.x = SHOVEL_BANK_X + SeedBankWidget.get_extra_width(
		bank.get_slot_count() if bank != null else 0)
	## 卡槽栏重建后是新节点，选卡界面还占着屏时要按当前状态重贴一次
	_apply_chooser_state()
	return true


## 选卡界面打开 / 关闭：卡片 / 铲子 / 菜单木牌都由选卡界面自己画在同一批位置上，
## HUD 这边先藏起来（原版过场 `CutScene::StartLevelIntro()`：`mShowShovel = false`、
## Board 的 `mMenuButton->mBtnNoDraw = true`；底板与阳光数仍留在屏幕上）
func set_chooser_mode(active: bool) -> void:
	_chooser_mode = active
	_apply_chooser_state()


## 失败过场（原版 `CutScene::StartZombiesWon()`）：`mMenuButton->mBtnNoDraw = true`、
## `mShowShovel = false`，卡槽与阳光数照画 —— 与选卡那种「卡片一起收」不同
func set_zombies_won_mode(active: bool) -> void:
	if _zombies_won_mode == active:
		return
	_zombies_won_mode = active
	_apply_chooser_state()


## 把「选卡界面占屏」这一状态贴到卡槽卡片 / 铲子 / 菜单木牌上
func _apply_chooser_state() -> void:
	if _seed_bank_ui != null and is_instance_valid(_seed_bank_ui):
		_seed_bank_ui.set_packets_visible(not _chooser_mode)
	if _menu_button != null:
		_menu_button.visible = not _chooser_mode and not _zombies_won_mode
	_sync_shovel_visible()


## 摆到棋盘位置：HUD 内部一律用原版 800x600 坐标，这里只给底图左上角
##
## `TopHudLayer` 是 CanvasLayer，不受 `Board` 那个 Control 的平移影响，得单独挪同样的距离
## （层内坐标仍是原版 800x600，与 `Board` 下的兄弟节点是同一套值）。
func place_at(origin: Vector2) -> void:
	_board.position = origin
	_top_hud_layer.offset = origin
#endregion


#region 卡槽转发
func get_seed_bank_widget() -> SeedBankWidget:
	return _seed_bank_ui


## 教程指着某张卡：那张卡按原版 `GetFlashingColor()` 刷灰度；传空 = 全部不闪
func set_tutorial_flash(plant_id: StringName) -> void:
	if _seed_bank_ui != null and is_instance_valid(_seed_bank_ui):
		_seed_bank_ui.set_tutorial_flash(plant_id)


## 某张植物卡在屏幕上的矩形（教程箭头摆位用）；没有这张卡返回空矩形
func get_card_rect(plant_id: StringName) -> Rect2:
	if _seed_bank_ui == null or not is_instance_valid(_seed_bank_ui):
		return Rect2()
	return _seed_bank_ui.get_card_rect(plant_id)


## 键盘选第 [param index] 槽（0 起，默认键 1~0）：与点卡同一条路。
##
## 选卡界面占着卡槽、或卡槽还藏在屏幕上方时不响应（那两段时间卡片本来就不在画面上）。
func activate_packet(index: int) -> void:
	if _chooser_mode or not _seed_bank_revealed:
		return
	if _seed_bank_ui != null and is_instance_valid(_seed_bank_ui):
		_seed_bank_ui.activate_packet(index)


## 卡槽条整块在**视口坐标**里的矩形；还没建返回空矩形
## 阳光判定「这一下点击算卡槽的」（原版 `Board::MouseHitTest()` 里 `mSeedBank->MouseHitTest()`
## 排在 Coin 之前，整条木条都算卡槽区，不只是卡片本身）。
##
## 必须用 `get_global_transform_with_canvas()` 而不是 `get_global_rect()`：本栏在 `HudLayer`，
## 阳光在 `SunLayer`，各自画布层在拉伸（800x600 → 1066 视口）后不是同一套坐标；
## 两边都换算到视口坐标才能直接比较。
func get_seed_bank_rect() -> Rect2:
	if _seed_bank_ui == null or not is_instance_valid(_seed_bank_ui):
		return Rect2()
	var xform := _seed_bank_ui.get_global_transform_with_canvas()
	return Rect2(xform * Vector2.ZERO, Vector2.ZERO).expand(xform * _seed_bank_ui.size)


## 铲子按钮在**视口坐标**里的矩形（1-5 铲子教学箭头摆位用）；没解锁 / 没建返回空矩形
##
## 与 `get_seed_bank_rect()` 同一套换算：箭头在 `UILayer`，铲子在 `HudLayer`，
## 两边都先换成视口坐标再比较。
func get_shovel_rect() -> Rect2:
	if _shovel_button == null or not is_instance_valid(_shovel_button):
		return Rect2()
	if not _shovel_button.visible:
		return Rect2()
	var xform := _shovel_button.get_global_transform_with_canvas()
	return Rect2(xform * Vector2.ZERO, Vector2.ZERO).expand(xform * _shovel_button.size)


## 暴雨夜黑幕要**留洞**的 UI 矩形（视口坐标）：卡槽条 / 铲子按钮 / 菜单木牌
##
## 原版是黑幕铺满整屏后由 `DrawUIBottom()` / `DrawTopRightUI()` 把 UI 补画一遍；
## 本作这三件在 `HudLayer`(-1)（黑幕下面），所以由黑幕反过来在它们身上不画。
## 每帧现取（`StormWeather` 每帧调），窗口缩放后跟着 `place_at()` 的位置走。
func get_storm_blackout_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	var bank := get_seed_bank_rect()
	if bank.size.x > 0.0:
		rects.append(bank)
	var shovel := get_shovel_rect()
	if shovel.size.x > 0.0:
		rects.append(shovel)
	if _menu_button != null and is_instance_valid(_menu_button) and _menu_button.visible:
		var xform := _menu_button.get_global_transform_with_canvas()
		rects.append(Rect2(xform * Vector2.ZERO, Vector2.ZERO).expand(xform * _menu_button.size))
	return rects


## 卡槽栏整条藏到屏幕上沿外（原版 `CutScene::StartLevelIntro()`：底板 / 阳光数 / 卡片一起藏）
func hide_seed_bank() -> void:
	_kill_seed_bank_tween()
	_seed_bank_revealed = false
	_seed_bank_slot.position.y = SEED_BANK_HIDDEN_Y
	_sync_shovel_visible()


## 卡槽栏从屏幕上方落到 (0,0)（原版 `CutScene::AnimateBoard()` 的 `TimeSeedBankOnStart ~ End`：
## 250 tick、`CURVE_EASE_IN_OUT`；固定卡组关卡这一拍整体后移到草皮铺完、开打之前）
func introduce_seed_bank() -> void:
	if _seed_bank_revealed:
		return
	_kill_seed_bank_tween()
	_seed_bank_revealed = true
	## 卡槽一露面就回到常规显隐：教学期那面「单独画的铲子」不再抢戏
	_shovel_independent = false
	if SEED_BANK_SLIDE_TIME <= 0.0:
		_seed_bank_slot.position.y = 0.0
	else:
		_seed_bank_tween = create_tween()
		_seed_bank_tween.tween_property(_seed_bank_slot, "position:y", 0.0, SEED_BANK_SLIDE_TIME)\
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_sync_shovel_visible()


## 卡槽栏是否已经落到位（宿主据此决定要不要再放一次）
func is_seed_bank_revealed() -> bool:
	return _seed_bank_revealed


func _kill_seed_bank_tween() -> void:
	if _seed_bank_tween != null and _seed_bank_tween.is_valid():
		_seed_bank_tween.kill()
	_seed_bank_tween = null


func _on_packet_selected(index: int, card: CardDef) -> void:
	packet_selected.emit(index, card)
#endregion


#region 进度条（原版 `Board::DrawProgressMeter`）
## 僵王模式（5-10）：进度条变血条，常显、不画僵尸头与旗帜
var _boss_mode := false
## 僵王血量比（1 = 满血）
var _boss_ratio := 1.0


## 切成僵王血条（进关时由宿主按 `is_final_boss` 给）
func set_boss_mode(active: bool) -> void:
	_boss_mode = active
	if active:
		_progress_enabled = true
		_progress_head.hide()
		_flag_layer.hide()
		## 原版僵王血条偏红（`PROGRESS_METER` 的红色分段）：整体压一点绿蓝
		_progress.modulate = Color(1.0, 0.72, 0.72)
		## 等 `set_boss_health()` 拿到真实血量再画，避免开战前闪一条空槽
		_progress.hide()
		return
	_sync_progress_visible()
	if _progress.visible:
		_refresh_progress()


## 刷僵王血条（宿主每 `HUD_REFRESH_INTERVAL` 调一次）
func set_boss_health(current: int, maximum: int) -> void:
	if maximum <= 0:
		## 还没登场 / 已经退场：整条不画（原版 `mProgressMeterWidth` 为 0）
		_progress.hide()
		return
	_boss_ratio = clampf(float(current) / float(maximum), 0.0, 1.0)
	if not _boss_mode:
		return
	_progress_enabled = true
	_sync_progress_visible()
	_refresh_progress()


## 每波写一次：进度段长度 + 僵尸头位置 + 旗帜升降
func set_wave(wave: int, total: int) -> void:
	_wave = maxi(wave, 0)
	_wave_total = maxi(total, 0)
	if _flags_built_for != _wave_total:
		_rebuild_flags()
	_sync_progress_visible()
	_refresh_progress()


## 进度条整体显隐（原版 `HasProgressMeter()`：没有波次的模式不画）
func set_progress_visible(value: bool) -> void:
	_progress_enabled = value
	_sync_progress_visible()
	if _progress.visible:
		_refresh_progress()


## 原版 `HasProgressMeter()` 还要求 `mProgressMeterWidth != 0`：第一波出来之前整条不画
func _sync_progress_visible() -> void:
	_progress.visible = _progress_enabled and (_wave > 0 or _boss_mode)


func _refresh_progress() -> void:
	var total := maxi(_wave_total, 1)
	var ratio := _boss_ratio if _boss_mode else clampf(float(_wave) / float(total), 0.0, 1.0)
	var clip := METER_FILL_MAX * ratio
	_progress_fill.visible = clip >= 0.5
	_progress_fill.position.x = METER_FILL_RIGHT - clip
	_progress_fill.size.x = clip
	var atlas := _progress_fill.texture as AtlasTexture
	if atlas != null:
		atlas.region = Rect2(METER_FILL_RIGHT - clip, METER_FRAME_HEIGHT, clip, METER_FRAME_HEIGHT)
	if _boss_mode:
		return
	_progress_head.position.x = lerpf(METER_HEAD_RIGHT, METER_HEAD_LEFT, ratio)
	for entry: Dictionary in _flags:
		var pole := entry["pole"] as TextureRect
		var flag := entry["flag"] as TextureRect
		if pole == null or flag == null:
			continue
		var raised := int(entry["wave"]) <= _wave
		flag.position.y = -3.0 - (FLAG_RAISE if raised else 0.0)


## 按总波数重建旗帜：第 10/20/30… 波各一面，位置照原版线性插值
func _rebuild_flags() -> void:
	for entry: Dictionary in _flags:
		var pole := entry["pole"] as Node
		if is_instance_valid(pole):
			pole.queue_free()
	_flags.clear()
	_flags_built_for = _wave_total
	if _wave_total < WAVES_PER_FLAG:
		return
	var texture := AssetRegistry.get_texture("res://pak/images/FlagMeterParts.png")
	if texture == null:
		return
	for mark: int in range(WAVES_PER_FLAG, _wave_total + 1, WAVES_PER_FLAG):
		var x := lerpf(METER_FLAG_RIGHT, METER_FLAG_LEFT,
			clampf(float(mark) / float(_wave_total), 0.0, 1.0))
		var pole := _make_flag_part(texture, 1, Vector2(x, -4.0))
		var flag := _make_flag_part(texture, 2, Vector2(x, -3.0))
		_flags.append({"pole": pole, "flag": flag, "wave": mark})


func _make_flag_part(texture: Texture2D, cel: int, pos: Vector2) -> TextureRect:
	var atlas := AtlasTexture.new()
	atlas.atlas = texture
	atlas.region = Rect2(float(cel) * 25.0, 0.0, 25.0, 25.0)
	var rect := TextureRect.new()
	rect.texture = atlas
	rect.position = pos
	rect.size = Vector2(25.0, 25.0)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flag_layer.add_child(rect)
	return rect
#endregion


#region 钱库（原版 `Board::DrawUICoinBank()`）
## 写钱数：顺便让左下角那块亮起来（原版 `ScoreCoin()` → `ShowCoinBank()`）
func set_coins(amount: int, show: bool = true) -> void:
	_coin_bank_amount.text = format_money(amount)
	if show:
		show_coin_bank()


## 亮 10 秒，最后 0.15 秒淡掉
func show_coin_bank(seconds: float = COIN_BANK_SHOW_SECONDS) -> void:
	_coin_bank_left = maxf(seconds, COIN_BANK_FADE_SECONDS)
	_coin_bank.visible = true
	_apply_coin_bank_alpha(255)


func hide_coin_bank() -> void:
	_coin_bank_left = 0.0
	_coin_bank.visible = false


func is_coin_bank_visible() -> bool:
	return _coin_bank.visible


func get_coin_bank_amount_text() -> String:
	return _coin_bank_amount.text


## 原版 `anAlpha = ClampInt(255 * mCoinBankFadeCount / 15, 0, 255)`
func _apply_coin_bank_alpha(alpha: int) -> void:
	_coin_bank.modulate.a = clampf(float(alpha) / 255.0, 0.0, 1.0)


## 原版 `LawnApp::GetMoneyString()`：显示值 = 金币数 × 10，`$` + 千分位
static func format_money(coins: int) -> String:
	var digits := str(maxi(coins, 0) * 10)
	var out := ""
	for i in range(digits.length() - 1, -1, -1):
		out = digits[i] + out
		var placed := digits.length() - i
		if placed % 3 == 0 and i > 0:
			out = "," + out
	return "$" + out
#endregion


#region 大字提示
## 两张图都在 `TopHudLayer`（CanvasLayer 9），比世界层的草坪高一层，不会被植物 / 僵尸挡住。
##
## 原版「一大群僵尸即将来袭」：`MESSAGE_STYLE_HUGE_WAVE` 持续 750 tick = 7.5 秒，
## 而且是在旗帜波**之前**就出现（`Board::UpdateZombieSpawning()` 里 `mHugeWaveCountDown = 750`）。
func show_huge_wave_warning(seconds: float = HUGE_WAVE_WARNING_TIME) -> void:
	_final_wave.hide()
	_approach.show()
	_banner_left = seconds


## 原版最后一波：`REANIM_FINAL_WAVE` 在 UI 之上播（`Board::NextWaveComing()`），
## 这里用 pak 里同源的 `FinalWave.png` 静态显示。
func show_final_wave(seconds: float = FINAL_WAVE_TIME) -> void:
	_approach.hide()
	_final_wave.show()
	_banner_left = seconds
#endregion


#region 铲子 / 菜单
## 铲子解锁开关（通关 1-4 之前原版不画这块按钮；解锁 = 按钮出现且能点）
func set_shovel_enabled(enabled: bool) -> void:
	if _shovel_enabled == enabled:
		return
	_shovel_enabled = enabled
	if not _shovel_enabled and _shovel_held:
		## 锁上时手上还拿着铲子：一并放下，别留一个看不见的按钮在手里
		_shovel_held = false
		_sync_shovel_visual()
		shovel_toggled.emit(false)
	_sync_shovel_visible()


func is_shovel_held() -> bool:
	return _shovel_held


func clear_shovel() -> void:
	if not _shovel_held:
		return
	_shovel_held = false
	_sync_shovel_visual()
	shovel_toggled.emit(false)


## 卡槽栏还藏着时是否单独画铲子（1-5 首周目铲子教学用；教完开战时宿主会关掉）
func set_shovel_independent(independent: bool) -> void:
	if _shovel_independent == independent:
		return
	_shovel_independent = independent
	_sync_shovel_visible()


func _on_shovel_clicked() -> void:
	if not _shovel_enabled:
		return
	_shovel_held = not _shovel_held
	_sync_shovel_visual()
	shovel_toggled.emit(_shovel_held)


## 键盘铲子（默认 Q）：与点铲子按钮同一条路（拿起 / 放下）。
##
## 按钮此刻不可见就不响应：没解锁、选卡界面占着卡槽、卡槽还没落下来
## 这三种情况下原版也没有这块按钮可点。
func toggle_shovel() -> void:
	if not _shovel_button.visible:
		return
	_on_shovel_clicked()


## 铲子按钮显隐：没解锁不画；选卡界面占着卡槽时不画；卡槽栏还没落下来时也不画
## （原版过场里 `mShowShovel = false`，与卡槽被藏到屏幕外是同一段时间）。
## 例外：1-5 首周目铲子教学期间 `_shovel_independent = true`，卡槽藏着也先画铲子。
func _sync_shovel_visible() -> void:
	_shovel_button.visible = _shovel_enabled and not _chooser_mode \
		and not _zombies_won_mode and (_seed_bank_revealed or _shovel_independent)


## 原版 `Board::DrawShovel()`：铲子拿在手上时底板上那块图标不画（光标已经带着铲子了）
func _sync_shovel_visual() -> void:
	_shovel_cursor.visible = _shovel_held
	_shovel_icon.visible = not _shovel_held
	if _shovel_held:
		_shovel_cursor.global_position = get_global_mouse_position() + SHOVEL_CURSOR_OFFSET


func _on_menu_pressed() -> void:
	menu_pressed.emit()


## 悬停换亮绿字；拖出按钮时同时复位按下态
## （原版 `GameButton::IsButtonDown()` 要求 `mIsDown && mIsOver`，移出就回到抬起外观）
func _on_menu_mouse_exited() -> void:
	_set_menu_hover(false)
	_set_menu_down(false)


func _set_menu_hover(hover: bool) -> void:
	_menu_label.add_theme_color_override("font_color",
		MENU_TEXT_HOVER if hover else MENU_TEXT_COLOR)


## 木牌按下 / 抬起换图，并把图与字整体挪 1 像素（原版 `DrawStoneButton()`）
func _set_menu_down(down: bool) -> void:
	var paths := MENU_DOWN_TEXTURES if down else MENU_NORMAL_TEXTURES
	var offset := MENU_PRESS_OFFSET if down else Vector2.ZERO
	for i in _menu_segments.size():
		if i < paths.size():
			_menu_segments[i].texture = AssetRegistry.get_texture(paths[i])
		if i < _menu_base_positions.size():
			_menu_segments[i].position = _menu_base_positions[i] + offset
	_menu_label.position = _menu_label_base + offset
#endregion


func _process(delta: float) -> void:
	if _shovel_held:
		_shovel_cursor.global_position = get_global_mouse_position() + SHOVEL_CURSOR_OFFSET
	if _banner_left > 0.0:
		_banner_left -= delta
		if _banner_left <= 0.0:
			_approach.hide()
			_final_wave.hide()
	if _coin_bank_left > 0.0:
		_coin_bank_left = maxf(_coin_bank_left - delta, 0.0)
		if _coin_bank_left <= 0.0:
			hide_coin_bank()
		else:
			_apply_coin_bank_alpha(int(clampf(
				255.0 * _coin_bank_left / COIN_BANK_FADE_SECONDS, 0.0, 255.0)))
