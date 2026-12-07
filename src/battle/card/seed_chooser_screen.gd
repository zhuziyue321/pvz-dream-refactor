class_name SeedChooserScreen
extends Control
## 选卡界面（原版 `SeedChooserScreen`，实现见
## `../stabledecompile-master/Lawn/Widget/SeedChooserScreen.cpp`）。
##
## 战斗流程走到 `choose_card()` 时由 `battle_screen` 叠在 `Overlay` 上：
## 面板里的候选格（全部已解锁植物，按 `PlantData` 登记顺序）→ 点中的卡飞进顶部卡槽
## （原版 `SeedBank` 的位置）→ 卡槽填满后「一起摇滚！」亮起 → 确认后本界面滑出。
##
## 坐标口径：800x600 棋盘坐标（宿主把本控件摆到 `map.get_battle_origin()`），内部照原版常量：
##   · 面板底图 `SeedChooser_Background.png` 465x513 画在 (0,87)（上面 87 是卡槽栏）；
##   · 候选卡 8 列、`x = col * 53 + 22`；行距 70、首行 y = 123；
##   · 卡槽卡位 = `SeedBankWidget.get_packet_x()`、y = 8；
##   · 「一起摇滚！」(154,545) 156x42；菜单木牌 (681,-10) 117x46；图鉴 (560,572) 111x26。
##
## 与原版的差异见 `docs/模块/选卡界面.md`：没有滚动条（滚轮直接滚候选格）、
## 没有商店 / 看草坪 / 工具提示；模仿者用「点卡再点目标」代替原版的 `ImitaterDialog` 弹窗。
##
## **分页**（原版没有）：关卡把候选拆成多页时（`BattleLevel.get_chooser_pages()`），
## 面板左下角会多出页签，点页签换页；每页各自记滚动位置，已选进卡槽的卡跨页不丢。
## 调试模组的「测试沙盒」用它把第二页留给僵尸卡（见 `mods/debug_mode/test_sandbox.gd`）。
##
## 本类只管「从候选里挑出填满卡槽的那几张」，不碰阳光 / 冷却：确认后宿主把结果交给 `SeedBank`。

## 确认开打（参数 = 按卡槽顺序排好的 `CardDef`）
signal confirmed(cards: Array)
## 点右上角菜单木牌（暂停菜单由宿主弹）
signal menu_requested
## 点图鉴按钮（图鉴覆盖层由宿主开）
signal almanac_requested

## 单卡场景（`SeedPacketWidget`）
const CARD_SCENE := "res://src/battle/card/seed_packet_ui.tscn"
## 空卡位剪影（原版 `IMAGE_SEEDPACKETSILHOUETTE`）
const SILHOUETTE_TEXTURE := "res://pak/images/SeedPacketSilhouette.png"
const SFX_TAP := "res://pak/sounds/tap.ogg"
const SFX_BUTTONCLICK := "res://pak/sounds/buttonclick.ogg"
## 二周目戴夫锁住的卡被点：原版 `SOUND_BUZZER` + 工具提示闪一下
const SFX_BUZZER := "res://pak/sounds/buzzer.ogg"

## 原版候选格：8 列，`x = col * 53 + 22`；行距 70、首行 123
const GRID_COLUMNS := 8
const GRID_COLUMN_STEP := 53.0
const GRID_ROW_STEP := 70.0
const GRID_ORIGIN := Vector2(0.0, 0.0)
## 候选区（`CardView`）在根坐标里的位置与大小（原版裁剪区 443 宽、到 543 止）
const VIEW_POSITION := Vector2(22.0, 123.0)
const VIEW_SIZE := Vector2(443.0, 420.0)
## 卡片尺寸（`SEED_PACKET_WIDTH` / `SEED_PACKET_HEIGHT`）
const CARD_SIZE := Vector2(50.0, 70.0)
## 卡片飞行 / 卡槽内挪位时长（原版 25 tick / 15 tick）
const FLY_TIME := 0.25
const SHIFT_TIME := 0.15
## 面板滑动时长与屏幕外距离：入场从下方滑上来（原版 `TimeSeedChoserSlideOnStart/End`
## 4000 → 4250 tick，`SEED_CHOOSER_OFFSET_Y` = 516 → 0），关闭再滑回去
## （`TimeSeedChoserSlideOffStart/End` 4500 → 4750 tick，0 → 516）；
## 两条都走 `CURVE_EASE_IN_OUT`。620 比原版 576 多留一点，保证整块面板完全出屏。
const SLIDE_TIME := 0.25
const SLIDE_OFFSET := 620.0
## 入场时菜单木牌从屏幕上方落到原位（原版 `-50 + WIDESCREEN_OFFSETY` = -110 → -10）
const MENU_DROP := 100.0
## 滚轮一格滚多少像素
const SCROLL_STEP := 70.0
## 页签（多页时才建）：面板左下角 `(8, 550)` 起横排，每格 56x26 —— 正好塞在
## 「一起摇滚！」(x 154 起) 左边的空位里；最多放两页，再多会与开打按钮重叠（只告警）
const PAGE_BAR_POSITION := Vector2(8.0, 550.0)
const PAGE_TAB_SIZE := Vector2(56.0, 26.0)
## 「一起摇滚！」字色（可用 = 原版黄字；不可用 = 原版 64,64,64）
const READY_TEXT_COLOR := Color(1.0, 0.92, 0.35, 1.0)
const DISABLED_TEXT_COLOR := Color(0.25, 0.25, 0.25, 1.0)

enum State {
	IN_CHOOSER,
	IN_BANK,
}

@onready var _card_view: Control = $CardView
@onready var _shadow_layer: Control = $CardView/Shadows
@onready var _candidate_layer: Control = $CardView/Candidates
@onready var _bank_layer: Control = $BankLayer
@onready var _bank_slot_layer: Control = $BankLayer/Slots
@onready var _flying_layer: Control = $FlyingLayer
@onready var _start_button: TextureButton = $StartButton
@onready var _start_label: Label = $StartButton/Label
@onready var _start_glow: TextureRect = $StartButton/Glow
@onready var _menu_button: Control = $MenuButton
@onready var _menu_click: Button = $MenuButton/Click
@onready var _menu_label: Label = $MenuButton/Label
@onready var _almanac_button: TextureButton = $AlmanacButton

## 候选卡（顺序 = 卡片登记顺序，`_pages` 按页拼起来）
var _candidates: Array[CardDef] = []
## 本次打开的候选分页（每页 `{title: String, cards: Array[CardDef]}`）；只有一页时不建页签
var _pages: Array[Dictionary] = []
## 每页第一张卡在 `_candidates` 里的下标（与 `_pages` 对齐）
var _page_starts: Array[int] = []
## 当前页（0 起）
var _page := 0
## 每页自己的滚动偏移（翻页回来还停在原处）
var _page_scroll: Array[float] = []
## 页签条的父容器（只有多页时才建）
var _page_bar: HBoxContainer = null
## 每张候选的控件（下标与 `_candidates` 一致）
var _candidate_widgets: Array[SeedPacketWidget] = []
## 候选格上「已经被选走」留下的暗版卡（原版 `DrawSeedPacket(..., theGrayness = 55, ...)`）；
## 惰性创建：只给真正被选走的那几张建，下标与 `_candidates` 一致（没建 = null）
var _grid_ghosts: Array[SeedPacketWidget] = []
## 卡槽每格底下的剪影（槽空着时露出来）
var _bank_shadows: Array[TextureRect] = []
## 卡槽每格放着哪张候选（-1 = 空）
var _bank_indices: Array[int] = []
## 被锁住的卡槽格（二周目戴夫代挑的卡；原版 `ChosenSeed.mCrazyDavePicked`）
var _locked_slots: Array[int] = []
## 每张候选当前在哪（`State`）
var _states: Array[int] = []
## 正在飞的卡数量（>0 时「一起摇滚」保持禁用；单张卡飞行中不响应点击）
var _animating := 0
## 本次打开是否已经确认
var _confirmed := false
## 入场滑动中（原版滑入段 `mMouseVisible = false`，到位才 `StartSeedChooser()`）
var _opening := false
## 模仿者候选卡的下标（-1 = 本关候选里没有它）
var _imitater_index := -1
## 模仿者还没被选走时的原始卡（退回候选时要还原成这张）
var _imitater_original: CardDef = null
## 模仿者已经定下的模仿对象（候选下标；-1 = 还没定）
var _imitater_source := -1
## 正在等玩家点「要被模仿的那张卡」（原版 `ImitaterDialog` 的选种子态）
var _imitater_picking := false


func _ready() -> void:
	_start_button.pressed.connect(_on_start_pressed)
	_start_button.mouse_entered.connect(_on_start_hover.bind(true))
	_start_button.mouse_exited.connect(_on_start_hover.bind(false))
	_menu_click.pressed.connect(_on_menu_pressed)
	_menu_click.mouse_entered.connect(_on_menu_hover.bind(true))
	_menu_click.mouse_exited.connect(_on_menu_hover.bind(false))
	_almanac_button.pressed.connect(_on_almanac_pressed)
	_start_glow.hide()
	_refresh_start_button()


## 装配：候选卡 + 卡槽格数 + 预选卡（固定卡组关卡）+ 前几格锁住（二周目戴夫代挑）；
## 返回 false = 这张表没法选
##
## [param locked_count] 把 `preselected` 的前 N 张锁进卡槽 0..N-1：点不回去（原版
## `CrazyDavePicked`，点一下只播 `SOUND_BUZZER`）。固定卡组 / 生存旗间重选传 0。
func setup(candidates: Array[CardDef], slot_count: int, preselected: Array[CardDef],
		locked_count: int = 0) -> bool:
	return setup_pages([{"title": "", "cards": candidates}], slot_count, preselected, locked_count)


## 装配（分页版）：[param pages] 每页 `{title: String, cards: Array[CardDef]}`，空页会被跳过
##
## 单页的调用走 [method setup] 即可（不画页签）；多页时左下角出现页签，点一下就换页。
## 卡槽下标 / 已选状态都按**全局候选顺序**记，翻页不影响已选进卡槽的卡。
func setup_pages(pages: Array, slot_count: int, preselected: Array[CardDef],
		locked_count: int = 0) -> bool:
	_pages.clear()
	_page_starts.clear()
	_candidates.clear()
	_page = 0
	for page: Variant in pages:
		if page is not Dictionary:
			continue
		var entry: Dictionary = page
		var cards: Array[CardDef] = []
		for card: Variant in entry.get("cards", []):
			if card is CardDef:
				cards.append(card as CardDef)
		if cards.is_empty():
			continue
		_page_starts.append(_candidates.size())
		_pages.append({"title": String(entry.get("title", "")), "cards": cards})
		_candidates.append_array(cards)
	_page_scroll.clear()
	_page_scroll.resize(_pages.size())
	_page_scroll.fill(0.0)
	if _candidates.is_empty():
		Log.warn("选卡界面：候选卡为空，界面没有内容")
		return false
	_imitater_index = _find_candidate_index(&"pvz:imitater")
	_imitater_original = _candidates[_imitater_index] if _imitater_index >= 0 else null
	_imitater_source = -1
	_imitater_picking = false
	_locked_slots.clear()
	var slots := clampi(slot_count, 1, 10)
	_bank_indices.resize(slots)
	_bank_indices.fill(-1)
	_states.resize(_candidates.size())
	_states.fill(State.IN_CHOOSER)
	_build_grid()
	_build_bank_slots(slots)
	_build_page_bar()
	_apply_preselected(preselected, clampi(locked_count, 0, slots))
	_apply_grid_layout()
	_update_thumbnails()
	_refresh_start_button()
	Log.info("选卡界面：就绪（候选 %d 张 / %d 页 / 卡槽 %d 格 / 预选 %d 张 / 锁 %d 格）"
		% [_candidates.size(), _pages.size(), slots, _count_in_bank(), _locked_slots.size()])
	return true


## 打开时面板从屏幕下方滑上来（宿主 `setup()` 之后、等 `confirmed` 之前 await）
##
## 照原版 `CutScene::AnimateBoard()` 的滑入段（4000 → 4250 tick，`SEED_CHOOSER_OFFSET_Y` = 516 → 0）：
## 面板本体往上走，菜单木牌同时从屏幕上方（-110）落到 -10。卡槽里的种子包在原版按棋盘坐标画
## （`SeedChooserScreen::Draw()` 只把面板位移减掉），所以卡槽层也做反向补间钉在原位。
## 滑到位前不接点卡 / 确认（原版 `mMouseVisible = false`，到 `StartSeedChooser()` 才放开）。
func play_open() -> void:
	_opening = true
	var target_y := position.y
	position.y = target_y + SLIDE_OFFSET
	_menu_button.position.y -= SLIDE_OFFSET + MENU_DROP
	_bank_layer.position.y -= SLIDE_OFFSET
	var tween := create_tween().set_parallel(true)
	## 三条补间同一条曲线：面板 -620，木牌 +720（多 100 从上方落下），卡槽层 +620（钉住）
	tween.tween_property(self, "position:y", target_y, SLIDE_TIME)\
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(_menu_button, "position:y",
		_menu_button.position.y + SLIDE_OFFSET + MENU_DROP, SLIDE_TIME)\
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(_bank_layer, "position:y",
		_bank_layer.position.y + SLIDE_OFFSET, SLIDE_TIME)\
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await tween.finished
	_opening = false


## 确认后滑出屏幕（宿主 await 完再销毁本节点）
##
## 照原版 `CutScene::AnimateBoard()` 的滑落段（4500 → 4750 tick）：**只有面板本体**往下走。
## 菜单木牌与卡槽里的种子包在原版是换算成棋盘坐标再画的（`SeedChooserScreen::Draw()`：
## `mMenuButton->Draw(&aBoardFrameG)`、`SEED_IN_BANK` 的卡 `aPosX -= mX - mWideScreenOffsetX`），
## 所以它们停在原位、不跟着面板下滑 —— 跟着滑会与 HUD 上同样的木牌 / 卡槽位重叠成两份。
## 这里用同一条曲线反向补间这两个子层，等于把它们钉在棋盘坐标上。
##
## 返回补间本体而不是它的 `finished` 信号：原版这一段与镜头左移同拍（4500 tick）起、并行播，
## 宿主需要「起滑出」但不必立刻等它。而 `Tween` 一跑完就被场景树回收，只存信号的话晚一步
## await 会报 `Parameter "obj" is null` —— 留着本体，调用点才能先 `is_valid() / is_running()`
## 判断再决定等不等（见 `battle_screen.gd` 的 `_await_tween()`）。
func play_close() -> Tween:
	_confirmed = true
	_start_button.disabled = true
	_start_glow.hide()
	_menu_click.disabled = true
	_almanac_button.disabled = true
	var tween := create_tween().set_parallel(true)
	## 三条补间同一条曲线：面板往下 +620，木牌与卡槽层各自 -620，抵消成「留在棋盘坐标上」
	tween.tween_property(self, "position:y", position.y + SLIDE_OFFSET, SLIDE_TIME)\
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(_menu_button, "position:y",
		_menu_button.position.y - SLIDE_OFFSET, SLIDE_TIME)\
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(_bank_layer, "position:y",
		_bank_layer.position.y - SLIDE_OFFSET, SLIDE_TIME)\
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	return tween


#region 建界面
## 候选格：每张卡一个控件；被选走后原位留一张暗版卡（见 `_show_grid_ghost()`）
func _build_grid() -> void:
	_grid_ghosts.resize(_candidates.size())
	for i in _candidates.size():
		var widget := AssetRegistry.instantiate(CARD_SCENE) as SeedPacketWidget
		if widget == null:
			Log.error("选卡界面：第 %d 张卡的卡面场景建不起来" % i)
			continue
		_candidate_layer.add_child(widget)
		## 卡面植物延迟到进可视区再建：一次开几十张卡，全建会卡一下
		widget.setup(i, _candidates[i], true)
		widget.set_chooser_mode()
		widget.clicked.connect(_on_card_clicked)
		_candidate_widgets.append(widget)


## 卡槽空位的剪影（原版 `DrawImage(IMAGE_SEEDPACKETSILHOUETTE, ...)`）
func _build_bank_slots(slots: int) -> void:
	for i in slots:
		var shadow := TextureRect.new()
		shadow.name = "Slot%d" % i
		shadow.texture = AssetRegistry.get_texture(SILHOUETTE_TEXTURE)
		shadow.size = CARD_SIZE
		shadow.position = _bank_position(i)
		shadow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_bank_slot_layer.add_child(shadow)
		_bank_shadows.append(shadow)


## 页签（只有多页时才建）：面板左下角横排一格一页，按下的那格就是当前页
##
## 位置固定 `(8, 550)`：左边空位在「一起摇滚！」(x = 154) 之前，两页正好放得下；
## 三页以上会压到开打按钮上（原始设计只考虑两页），这里只记一条 warn。
func _build_page_bar() -> void:
	if _pages.size() <= 1:
		return
	if _pages.size() > 2:
		Log.warn("选卡界面：候选有 %d 页，页签会与开打按钮重叠（面板左下角只留了两格）"
			% _pages.size())
	_page_bar = HBoxContainer.new()
	_page_bar.name = "PageTabs"
	_page_bar.position = PAGE_BAR_POSITION
	_page_bar.add_theme_constant_override("separation", 6)
	add_child(_page_bar)
	for i in _pages.size():
		var title := String(_pages[i].get("title", ""))
		if title.is_empty():
			title = "第 %d 页" % (i + 1)
		var button := UiStyle.make_button(title)
		button.toggle_mode = true
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = PAGE_TAB_SIZE
		button.size = PAGE_TAB_SIZE
		button.add_theme_font_size_override("font_size", 14)
		## 开关型按钮还吃 `hover_pressed`：不补的话鼠标停在当前页会掉回引擎默认灰底
		button.add_theme_stylebox_override("hover_pressed",
			UiStyle.button_box(UiStyle.BUTTON_BG_PRESSED))
		button.pressed.connect(_on_page_tab_pressed.bind(i))
		_page_bar.add_child(button)
	_refresh_page_bar()


## 页签的按下态 = 当前页（`set_pressed_no_signal` 不触发 `pressed`）
func _refresh_page_bar() -> void:
	if _page_bar == null:
		return
	for i in _page_bar.get_child_count():
		var button := _page_bar.get_child(i) as Button
		if button != null:
			button.set_pressed_no_signal(i == _page)


## 换页：重新摆候选（别的页的卡藏起来）、补卡面、刷页签
func _set_page(page: int) -> void:
	if page < 0 or page >= _pages.size() or page == _page:
		return
	_page = page
	_apply_grid_layout()
	_update_thumbnails()
	_refresh_page_bar()


func _on_page_tab_pressed(page: int) -> void:
	if _confirmed or _opening:
		return
	if page == _page:
		## 点了当前页：开关态被按下动作切掉了，摆回来
		_refresh_page_bar()
		return
	_play_sfx(SFX_TAP)
	_set_page(page)


## 固定卡组 / 二周目戴夫代挑：把预设卡直接摆进卡槽（不播飞入动画）
##
## 前 `locked_count` 张落进的槽记成锁定槽：点不回去（原版 `CrazyDavePicked`）。
func _apply_preselected(preselected: Array[CardDef], locked_count: int = 0) -> void:
	var placed := 0
	for card: CardDef in preselected:
		if card == null:
			continue
		var index := _find_candidate_index(card.id)
		if index < 0 or _states[index] == State.IN_BANK:
			continue
		var slot := _bank_indices.find(-1)
		if slot < 0:
			break
		_bank_indices[slot] = index
		_states[index] = State.IN_BANK
		if placed < locked_count:
			_locked_slots.append(slot)
		placed += 1
		var widget := _candidate_widgets[index] if index < _candidate_widgets.size() else null
		if widget != null:
			widget.reparent(_bank_layer, false)
			widget.position = _bank_position(slot)
			widget.ensure_thumbnail()
	_update_bank_shadows()
	for i in _states.size():
		if _states[i] == State.IN_BANK:
			_show_grid_ghost(i)


func _find_candidate_index(card_id: StringName) -> int:
	for i in _candidates.size():
		if _candidates[i].id == card_id:
			return i
	return -1


## 候选格原位留一张暗版卡（原版 `DrawSeedPacket(grayness = 55)`）：
## 整卡压暗、不挡点击；同一张卡反复选中 / 退回只建一次
func _show_grid_ghost(index: int) -> void:
	var ghost := _get_grid_ghost(index)
	if ghost == null:
		return
	## 模仿者换过模仿对象后，原地那张暗版卡也要跟着换（卡面 + 价格）
	if ghost.card != _candidates[index]:
		ghost.apply_card(_candidates[index])
	ghost.position = _grid_position(index)
	ghost.ensure_thumbnail()
	## 这张卡在别的页上：暗版卡先藏着，翻过去由 `_apply_grid_layout()` 放出来
	ghost.visible = _page_of(index) == _page


func _hide_grid_ghost(index: int) -> void:
	if index < 0 or index >= _grid_ghosts.size():
		return
	var ghost := _grid_ghosts[index]
	if ghost != null:
		ghost.visible = false


## 暗版卡惰性创建（一屏几十张候选卡，只有被选走的才建）
func _get_grid_ghost(index: int) -> SeedPacketWidget:
	if index < 0 or index >= _candidates.size():
		return null
	if _grid_ghosts.size() < _candidates.size():
		_grid_ghosts.resize(_candidates.size())
	if _grid_ghosts[index] != null:
		return _grid_ghosts[index]
	var ghost := AssetRegistry.instantiate(CARD_SCENE) as SeedPacketWidget
	if ghost == null:
		Log.error("选卡界面：第 %d 张卡的暗版卡建不起来" % index)
		return null
	_shadow_layer.add_child(ghost)
	ghost.name = "Ghost%d" % index
	ghost.setup(index, _candidates[index], true)
	ghost.set_ghost_mode()
	ghost.position = _grid_position(index)
	_grid_ghosts[index] = ghost
	return ghost
#endregion


#region 布局
## 某一页第一张卡在 `_candidates` 里的下标
func _page_start(page: int) -> int:
	if page < 0 or page >= _page_starts.size():
		return 0
	return _page_starts[page]


## 某一页有多少张卡
func _page_size(page: int) -> int:
	if page < 0 or page >= _pages.size():
		return 0
	var next := _page_start(page + 1) if page + 1 < _pages.size() else _candidates.size()
	return maxi(next - _page_start(page), 0)


## 某个候选下标落在哪一页（`_page_starts` 是递增的）
func _page_of(index: int) -> int:
	for page in range(_page_starts.size() - 1, -1, -1):
		if index >= _page_starts[page]:
			return page
	return 0


## 某一页的滚动偏移（没建过 / 越界 = 0）
func _page_scroll_value(page: int) -> float:
	if page < 0 or page >= _page_scroll.size():
		return 0.0
	return _page_scroll[page]


## 候选卡在 `CardView` 里的位置：`x = col * 53`、`y = row * 70 - 本页滚动偏移`
##
## 列 / 行按**本页第一张卡**算（`local`），否则第二页会接着第一页的行继续往下排。
func _grid_position(index: int) -> Vector2:
	var page := _page_of(index)
	var local := index - _page_start(page)
	var col := local % GRID_COLUMNS
	var row := floori(float(local) / float(GRID_COLUMNS))
	return GRID_ORIGIN + Vector2(col * GRID_COLUMN_STEP,
		row * GRID_ROW_STEP - _page_scroll_value(page))


## 卡槽卡位（根坐标）：与 HUD 的 `SeedBankWidget` 同一套 x，y 固定 8
func _bank_position(slot: int) -> Vector2:
	return Vector2(SeedBankWidget.get_packet_x(_bank_indices.size(), slot), 8.0)


## 把候选卡 / 暗版卡摆回当前位置：**只摆当前页**，别的页整张藏起来
##
## 已进卡槽的卡在 `_bank_layer` 上，任何页都看得见（不归这里管）。
func _apply_grid_layout() -> void:
	for i in _candidate_widgets.size():
		if _states[i] != State.IN_CHOOSER:
			continue
		var widget := _candidate_widgets[i]
		## 正在飞（`_flying_layer`）/ 刚退回还没落地（还在 `_bank_layer`）的不动，交给补间收尾
		if widget.get_parent() != _candidate_layer:
			continue
		var on_page := _page_of(i) == _page
		widget.visible = on_page
		if on_page:
			widget.position = _grid_position(i)
	for i in _grid_ghosts.size():
		var ghost := _grid_ghosts[i]
		if ghost == null:
			continue
		var ghost_on_page := _states[i] == State.IN_BANK and _page_of(i) == _page
		ghost.visible = ghost_on_page
		if ghost_on_page:
			ghost.position = _grid_position(i)


## 滚动上限：本页内容高度 - 可视高度（本页候选不足一屏就是 0）
func _max_scroll() -> float:
	var rows := ceili(float(_page_size(_page)) / float(GRID_COLUMNS))
	return maxf(rows * GRID_ROW_STEP - VIEW_SIZE.y, 0.0)


func _scroll_by(amount: float) -> void:
	if _page < 0 or _page >= _page_scroll.size():
		return
	var current := _page_scroll[_page]
	var next := clampf(current + amount, 0.0, _max_scroll())
	if is_equal_approx(next, current):
		return
	_page_scroll[_page] = next
	_apply_grid_layout()
	_update_thumbnails()


## 只给落在可视区里的候选建卡面植物（延迟装配，见 `SeedPacketWidget.setup()`）
func _update_thumbnails() -> void:
	var view := Rect2(Vector2.ZERO, VIEW_SIZE)
	for i in _candidate_widgets.size():
		if _states[i] != State.IN_CHOOSER or _page_of(i) != _page:
			continue
		var rect := Rect2(_grid_position(i), CARD_SIZE)
		if view.intersects(rect):
			_candidate_widgets[i].ensure_thumbnail()


## 两个父层相对本控件的位移（候选区在 `CardView` 里，卡槽层就贴在根上）
func _layer_origin(layer: Node) -> Vector2:
	if layer == _candidate_layer:
		return _card_view.position + _candidate_layer.position
	var control := layer as Control
	return control.position if control != null else Vector2.ZERO
#endregion


#region 选卡交互
func _on_card_clicked(index: int) -> void:
	if _confirmed or _opening:
		return
	if index < 0 or index >= _states.size():
		return
	## 正在飞的卡不响应（原版 `SeedHitTest` 只看 `SEED_IN_CHOOSER` / `SEED_IN_BANK`），
	## 其余卡可以继续点：飞行不阻塞下一次选择。
	if index < _candidate_widgets.size() \
			and _candidate_widgets[index].get_parent() == _flying_layer:
		return
	if _imitater_picking:
		_on_imitater_target_clicked(index)
		return
	## 模仿者：第一次点只是「去挑要模仿谁」，挑完才真正落进卡槽
	if index == _imitater_index and _states[index] == State.IN_CHOOSER \
			and _imitater_source < 0:
		_imitater_picking = true
		_play_sfx(SFX_TAP)
		return
	if _states[index] == State.IN_BANK:
		## 二周目戴夫锁住的卡：原版 `ClickedSeedInBank()` 直接弹回（`SOUND_BUZZER`）
		if _locked_slots.has(_bank_indices.find(index)):
			_play_sfx(SFX_BUZZER)
			return
		_return_to_chooser(index)
	else:
		_place_in_bank(index)


## 模仿者挑模仿对象：点谁就复制谁（原版 `ImitaterDialog` 里点种子）
##
## 规则照原版：不能模仿模仿者自己；被模仿的那张**已经进卡槽也照样能选**
## （模仿者的意义就是带两张同样的卡）；原版 `ImitaterDialog` 的循环只到
## `SEED_GATLINGPEA`（**紫卡不能模仿**），这里按 `CardDef.is_upgrade()` 拦；
## 卡槽满了点谁都不动（原版 `ClickedSeedInChooser()` 的 `mSeedsInBank` 检查）。
func _on_imitater_target_clicked(index: int) -> void:
	if index == _imitater_index:
		_imitater_picking = false
		_play_sfx(SFX_TAP)
		return
	if index < 0 or index >= _candidates.size():
		return
	if _bank_indices.find(-1) < 0:
		return
	var target := _candidates[index]
	if target.is_upgrade():
		_play_sfx(SFX_TAP)
		return
	_imitater_source = index
	_imitater_picking = false
	var copy := CardDef.make_imitater_copy(target)
	if copy == null:
		return
	_candidates[_imitater_index] = copy
	var widget := _candidate_widgets[_imitater_index] \
			if _imitater_index < _candidate_widgets.size() else null
	if widget != null:
		widget.apply_card(copy)
	_place_in_bank(_imitater_index)


## 候选 → 卡槽：补到第一个空位（原版 `mSeedsInBank` 顺序）
func _place_in_bank(index: int) -> void:
	var slot := _bank_indices.find(-1)
	if slot < 0:
		return
	_bank_indices[slot] = index
	_states[index] = State.IN_BANK
	_play_sfx(SFX_TAP)
	_update_bank_shadows()
	_show_grid_ghost(index)
	var widget := _candidate_widgets[index] if index < _candidate_widgets.size() else null
	if widget != null:
		widget.ensure_thumbnail()
		_fly(widget, _bank_layer, _bank_position(slot), FLY_TIME)
	_refresh_start_button()


## 卡槽 → 候选：抽走这一格，后面的卡往前补（原版 `ClickedSeedInBank`）
func _return_to_chooser(index: int) -> void:
	var slot := _bank_indices.find(index)
	if slot < 0:
		return
	## 后面的卡整体前移一格（原版 `ClickedSeedInBank`：`mSeedIndexInBank = anIndex - 1`）
	for i in range(slot + 1, _bank_indices.size()):
		_bank_indices[i - 1] = _bank_indices[i]
	_bank_indices[_bank_indices.size() - 1] = -1
	_states[index] = State.IN_CHOOSER
	_play_sfx(SFX_TAP)
	## 这张卡在别的页上：先翻到那一页，否则它会飞回一个藏起来的格子
	var card_page := _page_of(index)
	if card_page != _page:
		_set_page(card_page)
	_update_bank_shadows()
	_hide_grid_ghost(index)
	var widget := _candidate_widgets[index] if index < _candidate_widgets.size() else null
	## 模仿者退回候选：清掉模仿对象，卡面换回自己那张（下次要重新挑）
	if index == _imitater_index and _imitater_original != null:
		_candidates[index] = _imitater_original
		_imitater_source = -1
		_imitater_picking = false
		if widget != null:
			widget.apply_card(_imitater_original)
	if widget != null:
		_fly(widget, _candidate_layer, _grid_position(index), FLY_TIME)
	_shift_bank_cards()
	_refresh_start_button()


## 抽走一张后，后面的卡往前挪一格
func _shift_bank_cards() -> void:
	for slot in _bank_indices.size():
		var index := _bank_indices[slot]
		if index < 0 or index >= _candidate_widgets.size():
			continue
		var widget := _candidate_widgets[index]
		if widget.get_parent() != _bank_layer:
			continue
		var target := _bank_position(slot)
		if widget.position.distance_to(target) < 0.5:
			continue
		_fly(widget, _bank_layer, target, SHIFT_TIME)


## 空卡槽上的剪影：槽空着才显示
func _update_bank_shadows() -> void:
	for i in _bank_shadows.size():
		_bank_shadows[i].visible = _bank_indices[i] < 0


## 卡从当前父层飞到目标父层（先换成根坐标，再补间到目标根坐标）
func _fly(widget: Control, target_layer: Control, target_local: Vector2, duration: float) -> void:
	_animating += 1
	var start_root := widget.position + _layer_origin(widget.get_parent())
	var target_root := target_local + _layer_origin(target_layer)
	widget.reparent(_flying_layer, false)
	widget.position = start_root
	var tween := create_tween()
	tween.tween_property(widget, "position", target_root, duration)\
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.finished.connect(func() -> void:
		if is_instance_valid(widget):
			widget.reparent(target_layer, false)
			widget.position = target_local
			## 飞回候选区的那张：落地的页不是当前页就藏起来（飞行途中可能被翻了页）
			if target_layer == _candidate_layer:
				widget.visible = _page_of(widget.index) == _page
		_animating = maxi(_animating - 1, 0)
		_refresh_start_button()
	)


func _count_in_bank() -> int:
	var count := 0
	for slot in _bank_indices.size():
		if _bank_indices[slot] >= 0:
			count += 1
	return count


## 卡槽填满（没有空格）才让开打；原版还要等所有飞行动画落地
##
## 按钮字色照原版 `EnableStartButton()`：可用 = 黄字亮色；不可用 = `Color(64, 64, 64)`。
func _refresh_start_button() -> void:
	var ready := not _confirmed and _animating == 0 \
		and not _bank_indices.is_empty() and not _bank_indices.has(-1)
	_start_button.disabled = not ready
	_start_label.add_theme_color_override("font_color",
		READY_TEXT_COLOR if ready else DISABLED_TEXT_COLOR)
	if not ready:
		_start_glow.hide()


func _on_start_pressed() -> void:
	if _confirmed or _opening or _animating > 0 or _bank_indices.has(-1):
		return
	_play_sfx(SFX_BUTTONCLICK)
	var cards: Array = []
	for slot in _bank_indices.size():
		cards.append(_candidates[_bank_indices[slot]])
	confirmed.emit(cards)


func _on_menu_pressed() -> void:
	_play_sfx(SFX_BUTTONCLICK)
	menu_requested.emit()


func _on_almanac_pressed() -> void:
	_play_sfx(SFX_BUTTONCLICK)
	almanac_requested.emit()


func _on_start_hover(hover: bool) -> void:
	_start_glow.visible = hover and not _start_button.disabled


func _on_menu_hover(hover: bool) -> void:
	_menu_label.add_theme_color_override("font_color",
		BattleHud.MENU_TEXT_HOVER if hover else BattleHud.MENU_TEXT_COLOR)


## 滚轮在候选区里滚动（`_input` 里判位置：按钮不吃滚轮，`_gui_input` 会被子控件截住）
func _input(event: InputEvent) -> void:
	if _confirmed or _opening:
		return
	if event is InputEventMouseButton and event.pressed:
		var button := (event as InputEventMouseButton).button_index
		if button != MOUSE_BUTTON_WHEEL_UP and button != MOUSE_BUTTON_WHEEL_DOWN:
			return
		if not Rect2(VIEW_POSITION, VIEW_SIZE).has_point(get_local_mouse_position()):
			return
		_scroll_by(-SCROLL_STEP if button == MOUSE_BUTTON_WHEEL_UP else SCROLL_STEP)
		get_viewport().set_input_as_handled()


func _play_sfx(path: String) -> void:
	SoundManager.play_sfx_with_pool(AssetRegistry.get_audio(path))
#endregion
