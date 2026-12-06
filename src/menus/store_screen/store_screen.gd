extends Control
## 商店（原版 `StoreScreen`，实现见 `Lawn/Widget/StoreScreen.cpp`）
##
## **只上架已经能用的商品**：`STORE_CATALOG` 里没有的货，货架上就没有格子。
## 现在上架「卡片槽扩充」（4 档，写 `PlayerProfile.card_slot_upgrades`）、
## 「泳池清洁车」（写 `PlayerProfile.pool_cleaner`，泳池行的推车换成会吸僵尸的清洁车）、
## 「钉耙」（写 `PlayerProfile.rake_stock`，买一次 3 把，每关开始摆一把）和
## 「机枪射手」（写 `PlayerProfile.upgrade_plants`，买过才能在选卡里选紫卡）；
## 其余植物升级 / 屋顶清洁车 / 花园两页都因为玩法未移植而下架，原因见 `docs/模块/商店.md`。
##
## 坐标照 C++：
##   · 背景 `Store_Background.jpg`（800x600）、车 `Store_Car.jpg` `(196,138)` 604x462、
##     后备箱盖 `Store_HatchbackOpen.png` `(299,0)` 406x173、招牌 `Store_Sign.png` `(285,0)` 440x108
##   · 「主菜单」按钮 `(366,512)`（`Store_MainMenuButton.png` 138x80）
##   · 上一页 `(252,402)`（96x75）、下一页 `(596,402)`（136x83）
##   · 商品 8 格：第 0~3 格 `(422 + 74*i, 206)`；第 4~7 格 `(372 + 74*(i-4), 310)`
##     （`STORESCREEN_ITEMSIZE = 74`，不是 66；点击框 `Rect(x, y, 50, 87)`）
##   · 金币库 `(650,559)` 128x31，页码 `(470,500)`
##
## 购买流程照原版 `PurchaseItem()`：先判「买不起」弹提示，再弹「是 / 否」确认；
## 确认后扣钱、记档、落盘、刷新货架，并弹「更多卡片槽」的结果框。

const START_MENU_SCENE := "res://src/menus/start_menu/start_menu.tscn"

const SFX_TAP := "res://pak/sounds/tap.ogg"
const SFX_GRAVEBUTTON := "res://pak/sounds/gravebutton.ogg"
const SFX_BLEEP := "res://pak/sounds/bleep.ogg"

## 原版 `NUM_STORE_PAGES`（升级 / 植物 / 花园 1 / 花园 2）；本作只保留有商品的页，
## 页数按实际上架表算，没有商品的页不参与翻页。
const PAGE_COUNT := 4

## 商品格：前 4 格一排在上，后 4 格一排在下（`STORESCREEN_ITEMOFFSET_*` / `STORESCREEN_ITEMSIZE`）
const SLOT_SIZE := Vector2(67.0, 89.0)
const SLOT_ROW1_ORIGIN := Vector2(422.0, 206.0)
const SLOT_ROW2_ORIGIN := Vector2(372.0, 310.0)
const SLOT_STEP := 74.0
## 点击框（原版 `Rect(aItemX, aItemY, 50, 87)`）
const CLICK_SIZE := Vector2(50.0, 87.0)

## 商品 id（购买记录：卡片槽 = `PlayerProfile.card_slot_upgrades`，
## 泳池清洁车 = `PlayerProfile.pool_cleaner`，钉耙 = `PlayerProfile.rake_stock`，
## 紫卡 = `PlayerProfile.upgrade_plants`）
const ITEM_PACKET_UPGRADE := &"packet_upgrade"
const ITEM_POOL_CLEANER := &"pool_cleaner"
const ITEM_RAKE := &"rake"
const ITEM_PLANT_GATLING := &"plant_gatling_pea"

## 上架表：**只有已经做完的商品才写在这里**。page / slot 是货架上的位置（8 格一页）。
##
## 没进来的（原因详见 `docs/模块/商店.md`）：
##   · 9 张植物升级卡：只有机枪射手做完（四连发），其余 8 张行为没移植；
##   · 屋顶清洁车：屋顶关没做，`RoofCleaner` 的场景也没烘焙；
##   · 花园两页（盆栽 / 肥料 / 水壶 / 蘑菇园 / 水族馆 / 蜗牛 / 智慧树）：花园棋盘未移植；
##   · 坚果包扎术：坚果没有原版三段裂纹，包扎没有作用对象。
const STORE_CATALOG: Array[Dictionary] = [
	{"id": ITEM_PACKET_UPGRADE, "page": 0, "slot": 0},
	{"id": ITEM_POOL_CLEANER, "page": 0, "slot": 1},
	{"id": ITEM_RAKE, "page": 0, "slot": 2},
	{"id": ITEM_PLANT_GATLING, "page": 1, "slot": 0},
]

## 商品图标底图的透明度：原版 `SetColor(255,255,255,32)`（32/255）
const ICON_ALPHA := 32.0 / 255.0
## 悬停高亮：原版再加一层 additive 96；这里用提高 alpha 近似
const ICON_ALPHA_HOVER := 0.55

## 货架可以点之前的等待（原版 `mStoreTime >= 120` tick = 1.2 秒）
const INTERACT_UNLOCK_SECONDS := 1.2
## 招牌滑入时长（原版 `TodAnimateCurve(50, 110, ..., -150, 0)` ≈ 0.6 秒）
const SIGN_SLIDE_SECONDS := 0.6

const DIALOG_BG := "res://assets/image/ui/ui_common/dialog_BG.png"
const BUTTON_BG := "res://assets/image/ui/ui_common/button_BG.png"
const UI_FONT := "res://assets/fonts/方正少儿_GBK.ttf"

@onready var _page_label: Label = $Stage/PageLabel
@onready var _slots: Control = $Stage/Slots
@onready var _prev_button: TextureButton = $Stage/PrevButton
@onready var _next_button: TextureButton = $Stage/NextButton
@onready var _back_button: TextureButton = $Stage/BackButton
@onready var _coin_label: Label = $Stage/CoinLabel
@onready var _sign: TextureRect = $Stage/Sign

## 当前页在本作「有商品的页」列表里的下标
var _page := 0
## 每页的商品：`Array[Array]`（内层是商品字典），只收有商品的页
var _pages: Array[Array] = []
## 招牌滑入结束前 / 进店 1.2 秒内不吃点击（原版 `CanInteractWithButtons()`）
var _interact_locked := true

#region 弹窗
var _dialog: Control
var _dialog_dim: ColorRect
var _dialog_frame: TextureRect
var _dialog_title: Label
var _dialog_body: Label
var _dialog_ok: TextureButton
var _dialog_yes: TextureButton
var _dialog_no: TextureButton
## 「是」按钮的动作（只在确认框里用）
var _dialog_yes_action := Callable()
#endregion


func _ready() -> void:
	_pages = _build_pages()
	_prev_button.pressed.connect(_on_prev_pressed)
	_next_button.pressed.connect(_on_next_pressed)
	_back_button.pressed.connect(_on_back_pressed)
	for button: TextureButton in [_prev_button, _next_button, _back_button]:
		button.mouse_entered.connect(_play_sfx.bind(SFX_BLEEP))
	_build_dialog()
	_play_sign_intro()
	_refresh_page()
	_unlock_after_intro()
	var profile := UserManager.get_current_profile()
	Log.info("商店：进店（%d 件商品 / %d 页，金币 %s）" % [
		STORE_CATALOG.size(), _pages.size(),
		BattleHud.format_money(profile.coins) if profile != null else "$0",
	])


## 按上架表分页：没有商品的页直接不收（原版也是「这一页不显示就不参与翻页」）
func _build_pages() -> Array[Array]:
	var pages: Array[Array] = []
	for page_index in PAGE_COUNT:
		var items: Array = []
		for item: Dictionary in STORE_CATALOG:
			if int(item.get("page", -1)) == page_index:
				items.append(item)
		if not items.is_empty():
			pages.append(items)
	return pages


## 招牌从屏幕上方滑到原位（原版 `Draw()` 的 `aStoreSignPosY`）
func _play_sign_intro() -> void:
	var home := _sign.position
	_sign.position = home + Vector2(0.0, -150.0)
	var tween := create_tween()
	tween.tween_property(_sign, "position", home, SIGN_SLIDE_SECONDS)\
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


## 进店 1.2 秒后货架才可点（原版 `CanInteractWithButtons()`）；用 Timer 而不是 await，
## 这样中途返回主菜单时不会被已释放节点的协程反咬。
func _unlock_after_intro() -> void:
	var timer := Timer.new()
	timer.one_shot = true
	timer.wait_time = INTERACT_UNLOCK_SECONDS
	add_child(timer)
	timer.timeout.connect(func() -> void: _interact_locked = false)
	timer.start()


#region 货架
func _refresh_page() -> void:
	var profile := UserManager.get_current_profile()
	if profile == null:
		_coin_label.text = "$0"
		_clear_slots()
		return
	_coin_label.text = BattleHud.format_money(profile.coins)
	for child: Node in _slots.get_children():
		_slots.remove_child(child)
		child.queue_free()
	if _pages.is_empty():
		_page_label.visible = false
		_prev_button.disabled = true
		_next_button.disabled = true
		return
	_page = clampi(_page, 0, _pages.size() - 1)
	var items: Array = _pages[_page]
	for i in items.size():
		_slots.add_child(_create_item_slot(items[i], i, profile))
	## 页码只在多页时显示（原版只有一页时连页码都不画）
	var multiple := _pages.size() > 1
	_page_label.visible = multiple
	if multiple:
		_page_label.text = "第 %d / %d 页" % [_page + 1, _pages.size()]
	_prev_button.disabled = not multiple or _page <= 0
	_next_button.disabled = not multiple or _page >= _pages.size() - 1


func _clear_slots() -> void:
	for child: Node in _slots.get_children():
		_slots.remove_child(child)
		child.queue_free()


## 摆一件商品：图标（原版 packet upgrade 是半透明底图 + 槽数文字）、价签、
## 售罄字样、点击框。所有子节点按原版 `DrawItemIcon()` / `DrawItem()` 的偏移摆。
func _create_item_slot(item: Dictionary, index: int, profile: PlayerProfile) -> Control:
	var item_id: StringName = item.get("id", &"")
	var root := Control.new()
	root.name = "Item_%s" % String(item.get("id", "unknown"))
	root.size = SLOT_SIZE
	root.position = _slot_position(index)
	root.mouse_filter = Control.MOUSE_FILTER_PASS

	var icon := TextureRect.new()
	icon.position = Vector2(-7.0, 7.0)
	icon.size = Vector2(65.0, 65.0)
	icon.stretch_mode = TextureRect.STRETCH_KEEP
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.modulate = Color(1.0, 1.0, 1.0, ICON_ALPHA)
	root.add_child(icon)

	if item_id == ITEM_POOL_CLEANER:
		## 原版 `DrawItemIcon()`：清洁车图标是实色，落点 `(aPosX + 1, aPosY + 7)`
		icon.texture = AssetRegistry.get_texture("res://pak/images/icon_poolcleaner.png")
		icon.position = Vector2(1.0, 7.0)
		icon.size = Vector2(47.0, 64.0)
		icon.modulate = Color.WHITE
	elif item_id == ITEM_RAKE:
		## 原版：钉耙图标实色，落点 `(aPosX - 5, aPosY + 10)`，60x61
		icon.texture = AssetRegistry.get_texture("res://pak/images/icon_rake.png")
		icon.position = Vector2(-5.0, 10.0)
		icon.size = Vector2(60.0, 61.0)
		icon.modulate = Color.WHITE
	elif item_id == ITEM_PLANT_GATLING:
		## 原版 `DrawItemIcon()` 走 `DrawSeedPacket()`：整张紫卡原样画在格子上（50x70）
		icon.visible = false
		var card := CardRegistry.find(ModLoader.registries, _item_plant_id(item_id))
		var packet: SeedPacketWidget = AssetRegistry.instantiate(
			"res://src/battle/card/seed_packet_ui.tscn") as SeedPacketWidget
		if packet != null and card != null:
			root.add_child(packet)
			packet.position = Vector2.ZERO
			## `SeedPacketWidget` 用 `@onready` 拿子节点，得等 root 进树后才能 setup
			root.ready.connect(func() -> void:
				packet.setup(-1, card)
				packet.set_chooser_mode())
	else:
		## 卡片槽：半透明种子包底图 + 「买完能到几格」
		icon.texture = AssetRegistry.get_texture("res://pak/images/Store_PacketUpgrade.png")
		## 原版 `[STORE_UPGRADE_SLOTS]` = "{SLOTS}\n卡片槽"，画的是「买完能到几格」
		var slot_text := Label.new()
		slot_text.text = "%d\n卡片槽" % mini(profile.get_card_slot_num() + 1,
			PlayerProfile.MAX_CARD_SLOT_NUM)
		slot_text.position = Vector2(0.0, 6.0)
		slot_text.size = Vector2(55.0, 70.0)
		slot_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		slot_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		slot_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot_text.add_theme_font_override("font", AssetRegistry.get_font(UI_FONT))
		slot_text.add_theme_font_size_override("font_size", 16)
		slot_text.add_theme_color_override("font_color", Color.WHITE)
		slot_text.add_theme_color_override("font_outline_color", Color(0.1, 0.1, 0.1, 1.0))
		slot_text.add_theme_constant_override("outline_size", 3)
		root.add_child(slot_text)

	var price_tag := TextureRect.new()
	price_tag.texture = AssetRegistry.get_texture("res://pak/images/Store_PriceTag.png")
	price_tag.position = Vector2(-3.0, 70.0)
	price_tag.size = Vector2(56.0, 17.0)
	price_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(price_tag)

	var price_label := Label.new()
	price_label.text = BattleHud.format_money(_item_price(profile, item_id))
	price_label.size = price_tag.size
	price_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	price_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	price_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	price_label.add_theme_font_override("font", AssetRegistry.get_font(UI_FONT))
	price_label.add_theme_font_size_override("font_size", 12)
	price_label.add_theme_color_override("font_color", Color.BLACK)
	price_tag.add_child(price_label)

	var sold_out := Label.new()
	sold_out.text = "售罄"
	sold_out.position = Vector2.ZERO
	sold_out.size = CLICK_SIZE
	sold_out.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sold_out.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	sold_out.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sold_out.add_theme_font_override("font", AssetRegistry.get_font(UI_FONT))
	sold_out.add_theme_font_size_override("font_size", 16)
	sold_out.add_theme_color_override("font_color", Color(1.0, 0.0, 0.0, 1.0))
	sold_out.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 1.0))
	sold_out.add_theme_constant_override("outline_size", 3)
	sold_out.visible = _is_sold_out(profile, item_id)
	root.add_child(sold_out)

	var button := Button.new()
	button.flat = true
	button.text = ""
	button.size = CLICK_SIZE
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.disabled = _is_sold_out(profile, item_id)
	var hover_color := Color(1.0, 1.0, 1.0, ICON_ALPHA_HOVER) if item_id == ITEM_PACKET_UPGRADE \
		else Color(1.15, 1.15, 1.15, 1.0)
	var idle_color := Color(1.0, 1.0, 1.0, ICON_ALPHA) if item_id == ITEM_PACKET_UPGRADE \
		else Color.WHITE
	button.mouse_entered.connect(func() -> void:
		icon.modulate = hover_color)
	button.mouse_exited.connect(func() -> void:
		icon.modulate = idle_color)
	button.pressed.connect(_on_item_pressed.bind(item))
	root.add_child(button)
	return root


func _slot_position(index: int) -> Vector2:
	if index <= 3:
		return SLOT_ROW1_ORIGIN + Vector2(SLOT_STEP * float(index), 0.0)
	return SLOT_ROW2_ORIGIN + Vector2(SLOT_STEP * float(index - 4), 0.0)


## 商品 → 植物 id（紫卡）；非植物商品返回空
func _item_plant_id(item_id: StringName) -> StringName:
	if item_id == ITEM_PLANT_GATLING:
		return &"pvz:gatling_pea"
	return &""


## 该商品当前价（内部币值，显示时 ×10）；卡片槽买满也停在最后一档（原版 `GetItemCost` 口径）
func _item_price(profile: PlayerProfile, item_id: StringName) -> int:
	if item_id == ITEM_POOL_CLEANER:
		return PlayerProfile.POOL_CLEANER_PRICE
	if item_id == ITEM_RAKE:
		return PlayerProfile.RAKE_PRICE
	var plant_id := _item_plant_id(item_id)
	if plant_id != &"":
		var plant_price := profile.get_plant_upgrade_price(plant_id)
		if plant_price >= 0:
			return plant_price
	var price := profile.get_card_slot_upgrade_price()
	if price < 0:
		return PlayerProfile.CARD_SLOT_UPGRADE_PRICES.back()
	return price


func _is_sold_out(profile: PlayerProfile, item_id: StringName) -> bool:
	if item_id == ITEM_POOL_CLEANER:
		return profile.owns_pool_cleaner()
	if item_id == ITEM_RAKE:
		return profile.has_rake()
	var plant_id := _item_plant_id(item_id)
	if plant_id != &"":
		return profile.owns_upgrade_plant(plant_id)
	return profile.is_card_slot_upgrade_max()
#endregion


#region 购买
func _on_item_pressed(item: Dictionary) -> void:
	if _interact_locked:
		return
	var item_id: StringName = item.get("id", &"")
	var profile := UserManager.get_current_profile()
	if profile == null:
		return
	var price := _item_price(profile, item_id)
	if _is_sold_out(profile, item_id):
		return
	_play_sfx(SFX_TAP)
	if profile.coins < price:
		_show_message("金币不足", "你现在还无法购买这一物品。打倒更多僵尸，挣更多的钱吧！")
		return
	var on_yes := Callable()
	if item_id == ITEM_PACKET_UPGRADE:
		on_yes = _buy_packet_upgrade.bind(price)
	elif item_id == ITEM_POOL_CLEANER:
		on_yes = _buy_pool_cleaner.bind(price)
	elif item_id == ITEM_RAKE:
		on_yes = _buy_rake.bind(price)
	elif item_id == ITEM_PLANT_GATLING:
		on_yes = _buy_plant_gatling.bind(price)
	else:
		Log.warn("商店：%s 还没有购买逻辑" % String(item_id))
		return
	_show_confirm("购买这件商品？",
		"你确定要买这件商品吗？\n（花费 %s）" % BattleHud.format_money(price), on_yes)


## 扣钱 + 记一档卡槽扩充 + 落盘；刷新货架并弹「更多卡片槽」
func _buy_packet_upgrade(price: int) -> void:
	var profile := UserManager.get_current_profile()
	if profile == null or price <= 0 or profile.is_card_slot_upgrade_max():
		return
	if profile.coins < price:
		return
	if not profile.add_card_slot_upgrade():
		return
	profile.add_coins(-price)
	UserManager.save_users()
	_refresh_page()
	Log.info("商店：买下第 %d 档卡片槽（-%s，现 %d 格，余额 %s）" % [
		profile.card_slot_upgrades, BattleHud.format_money(price),
		profile.get_card_slot_num(), BattleHud.format_money(profile.coins),
	])
	_show_message("更多卡片槽！",
		"现在你可以在每个关卡选择 %d 种植物种子了！" % profile.get_card_slot_num())


## 扣钱 + 记下泳池清洁车 + 落盘；之后所有泳池关的泳池行都换成清洁车
func _buy_pool_cleaner(price: int) -> void:
	var profile := UserManager.get_current_profile()
	if profile == null or price <= 0 or profile.owns_pool_cleaner():
		return
	if profile.coins < price:
		return
	if not profile.grant_pool_cleaner():
		return
	profile.add_coins(-price)
	UserManager.save_users()
	_refresh_page()
	Log.info("商店：买下泳池清洁车（-%s，余额 %s）" % [
		BattleHud.format_money(price), BattleHud.format_money(profile.coins),
	])
	_show_message("泳池清洁车！",
		"现在你的泳池每一行都有清洁车了！它会吸走僵尸，而且不会沉。")


## 扣钱 + 补满 3 把钉耙 + 落盘；之后每关开始摆一把
func _buy_rake(price: int) -> void:
	var profile := UserManager.get_current_profile()
	if profile == null or price <= 0 or profile.has_rake():
		return
	if profile.coins < price:
		return
	if not profile.grant_rake():
		return
	profile.add_coins(-price)
	UserManager.save_users()
	_refresh_page()
	Log.info("商店：买下钉耙 %d 把（-%s，余额 %s）" % [
		PlayerProfile.RAKE_STOCK, BattleHud.format_money(price),
		BattleHud.format_money(profile.coins),
	])
	_show_message("钉耙！",
		"现在每关开始时会多一把钉耙，帮你耙掉靠近房子的僵尸。一共 3 把，用完再来买。")


## 扣钱 + 记下机枪射手 + 落盘；之后选卡界面才会出现这张紫卡
func _buy_plant_gatling(price: int) -> void:
	var profile := UserManager.get_current_profile()
	var plant_id := _item_plant_id(ITEM_PLANT_GATLING)
	if profile == null or price <= 0 or profile.owns_upgrade_plant(plant_id):
		return
	if profile.coins < price:
		return
	if not profile.grant_upgrade_plant(plant_id):
		return
	profile.add_coins(-price)
	UserManager.save_users()
	_refresh_page()
	Log.info("商店：买下机枪射手（-%s，余额 %s）" % [
		BattleHud.format_money(price), BattleHud.format_money(profile.coins),
	])
	_show_message("机枪射手！",
		"机枪射手已经加入你的卡组。选卡时把它带上，它一轮能连发 4 颗豌豆。")
#endregion


#region 翻页 / 返回
func _on_prev_pressed() -> void:
	if _page <= 0:
		return
	_play_sfx(SFX_TAP)
	_page -= 1
	_refresh_page()


func _on_next_pressed() -> void:
	if _page >= _pages.size() - 1:
		return
	_play_sfx(SFX_TAP)
	_page += 1
	_refresh_page()


func _on_back_pressed() -> void:
	_play_sfx(SFX_GRAVEBUTTON)
	GlobalUtils.change_scene(START_MENU_SCENE)


func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key_event := event as InputEventKey
	if not key_event.pressed or key_event.echo:
		return
	if key_event.keycode != KEY_ESCAPE:
		return
	if _dialog != null and _dialog.visible:
		_close_dialog()
	else:
		_on_back_pressed()
#endregion


#region 弹窗（对话框底图 + 按钮底图，和主菜单 MessageBox 同一套素材）
func _build_dialog() -> void:
	_dialog = Control.new()
	_dialog.name = "StoreDialog"
	_dialog.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dialog.mouse_filter = Control.MOUSE_FILTER_STOP
	_dialog.z_index = 200
	_dialog.visible = false
	add_child(_dialog)

	_dialog_dim = ColorRect.new()
	_dialog_dim.color = Color(0.0, 0.0, 0.0, 0.45)
	_dialog_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dialog_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_dialog.add_child(_dialog_dim)
	_dialog_frame = TextureRect.new()
	_dialog_frame.texture = AssetRegistry.get_texture(DIALOG_BG)
	_dialog_frame.set_anchors_preset(Control.PRESET_CENTER)
	_dialog_frame.offset_left = -161.5
	_dialog_frame.offset_top = -155.0
	_dialog_frame.offset_right = 161.5
	_dialog_frame.offset_bottom = 155.0
	_dialog_frame.mouse_filter = Control.MOUSE_FILTER_STOP
	_dialog.add_child(_dialog_frame)

	_dialog_title = _make_label(_dialog_frame, Vector2(30.0, 16.0), Vector2(263.0, 34.0), 18,
		Color(1.0, 0.93, 0.45, 1.0))
	_dialog_body = _make_label(_dialog_frame, Vector2(34.0, 56.0), Vector2(255.0, 188.0), 16,
		Color(0.96, 0.94, 0.82, 1.0))
	_dialog_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	_dialog_ok = _make_button(_dialog_frame, Vector2(101.0, 258.0), "确定")
	_dialog_ok.pressed.connect(_close_dialog)
	_dialog_yes = _make_button(_dialog_frame, Vector2(20.0, 258.0), "是")
	_dialog_yes.pressed.connect(_on_dialog_yes)
	_dialog_no = _make_button(_dialog_frame, Vector2(182.0, 258.0), "否")
	_dialog_no.pressed.connect(_close_dialog)


func _make_label(parent: Control, at: Vector2, box: Vector2, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.position = at
	label.size = box
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", AssetRegistry.get_font(UI_FONT))
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label


func _make_button(parent: Control, at: Vector2, text: String) -> TextureButton:
	var button := TextureButton.new()
	button.position = at
	button.size = Vector2(120.0, 50.0)
	button.texture_normal = AssetRegistry.get_texture(BUTTON_BG)
	button.texture_pressed = button.texture_normal
	button.texture_hover = button.texture_normal
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	parent.add_child(button)
	var label := _make_label(button, Vector2.ZERO, button.size, 18,
		Color(0.98, 0.95, 0.78, 1.0))
	label.text = text
	return button


## 单按钮提示
func _show_message(title: String, body: String) -> void:
	_dialog_yes_action = Callable()
	_dialog_title.text = title
	_dialog_body.text = body
	_dialog_ok.visible = true
	_dialog_yes.visible = false
	_dialog_no.visible = false
	_dialog.visible = true


## 是 / 否确认（「是」执行 [param on_yes]）
func _show_confirm(title: String, body: String, on_yes: Callable) -> void:
	_dialog_yes_action = on_yes
	_dialog_title.text = title
	_dialog_body.text = body
	_dialog_ok.visible = false
	_dialog_yes.visible = true
	_dialog_no.visible = true
	_dialog.visible = true


func _on_dialog_yes() -> void:
	var action := _dialog_yes_action
	_dialog_yes_action = Callable()
	_close_dialog()
	if action.is_valid():
		action.call()


func _close_dialog() -> void:
	_dialog_yes_action = Callable()
	if _dialog != null:
		_dialog.visible = false
#endregion


func _play_sfx(path: String) -> void:
	SoundManager.play_sfx_with_pool(AssetRegistry.get_audio(path))
