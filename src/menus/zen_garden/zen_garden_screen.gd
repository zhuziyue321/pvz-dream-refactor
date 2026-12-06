extends Control
## 禅境花园（原版 `Board` 的 `GAMEMODE_ZEN_GARDEN`，界面逻辑集中在 `Lawn/ZenGarden.cpp`）。
##
## 现在能玩的一圈：
##   · 四个花园页：阳光房 32 盆 / 蘑菇园 8 盆 / 水族馆 8 盆 / 智慧树；
##   · 盆栽：幼苗 → 小 → 中 → 成熟（浇水 3~5 次 + 肥料），需求气泡 / 夜行植物 /
##     每日需求（杀虫剂 / 留声机）；
##   · 工具：水壶（金水壶范围浇水）、肥料、杀虫剂、留声机、巧克力、手套（搬盆）、
##     卖钱牌、独轮车（跨页搬盆）、树肥料；
##   · 钱：浇水 / 成长 / 满足需求 / 成熟产币，点一下飞进右上角钱袋；
##   · 蜗牛臭臭：在阳光房捡钱、点醒、吃巧克力加速；
##   · 商店两页（工具 / 背景与树），存档在 `user://users/<id>/garden.json`。
##
## 与原版的差异（也写进 `docs/模块/禅境花园.md`）：
##   · 智慧树用 10 档静态贴图 + 缩放脉冲，没有 51 档生长动画；
##   · 蜗牛用四张部件贴图做简易爬行，没有 `Stinky.reanim` 的转向 / 进出壳动画；
##   · 翻页 / 离开花园时把地上的钱统一收走（原版会丢掉没捡的）；
##   · 盆栽来源目前只有「首次进园送 2 盆金盏花」+ 商店金盏花幼苗，
##     冒险掉盆栽还没接（战斗战利品那一支仍是 0）。

const START_MENU_SCENE := "res://src/menus/start_menu/start_menu.tscn"
const STORE_SCENE := "res://src/menus/store_screen/store_screen.tscn"
const SELF_SCENE := "res://src/menus/zen_garden/zen_garden_screen.tscn"
const UI_FONT := "res://assets/fonts/方正少儿_GBK.ttf"
const DIALOG_BG := "res://assets/image/ui/ui_common/dialog_BG.png"
const BUTTON_BG := "res://assets/image/ui/ui_common/button_BG.png"

const SFX_TAP := "res://pak/sounds/tap.ogg"
const SFX_BLEEP := "res://pak/sounds/bleep.ogg"
const SFX_GRAVE := "res://pak/sounds/gravebutton.ogg"
const SFX_COIN := "res://pak/sounds/coin.ogg"
const SFX_POINTS := "res://pak/sounds/points.ogg"
const SFX_WATER := "res://pak/sounds/watering.ogg"
const SFX_FERTILIZER := "res://pak/sounds/fertilizer.ogg"
const SFX_BUG := "res://pak/sounds/bugspray.ogg"
const SFX_PHONOGRAPH := "res://pak/sounds/phonograph.ogg"
const SFX_GROW := "res://pak/sounds/plantgrow.ogg"
const SFX_PLANT := "res://pak/sounds/plant.ogg"
const SFX_CHIME := "res://pak/sounds/chime.ogg"
const SFX_SHOVEL := "res://pak/sounds/shovel.ogg"

const TOOLBAR_SLOT := Vector2(64.0, 66.0)
const TOOLBAR_ORIGIN := Vector2(0.0, 0.0)
const MONEY_POS := Vector2(604.0, 4.0)
const NEXT_POS := Vector2(742.0, 2.0)
const STORE_POS := Vector2(684.0, 64.0)
const MENU_POS := Vector2(694.0, 538.0)
const WHEELBARROW_POS := Vector2(18.0, 498.0)
const MONEY_TARGET := Vector2(674.0, 20.0)

@onready var _stage: Control = $Stage
@onready var _bg: TextureRect = $Stage/BG

var _save: GardenSave = null
var _profile: PlayerProfile = null
var _area := GardenDefs.Area.GREENHOUSE
var _page := 0
var _owned_areas: Array[int] = []

var _world: Node2D = null
var _plant_layer: Node2D = null
var _decor_layer: Node2D = null
var _coin_layer: Node2D = null
var _plants: Dictionary = {}
var _cell_rects: Array[Rect2] = []
var _coins: Array[GardenCoin] = []
var _stinky: GardenStinky = null
var _tree: GardenTree = null
var _wheelbarrow: Sprite2D = null

var _ui: Control = null
var _toolbar: Control = null
var _tool_slots: Dictionary = {}
var _money_label: Label = null
var _area_label: Label = null
var _advice_label: Label = null
var _next_button: TextureButton = null
var _store_button: TextureButton = null
var _menu_button: TextureButton = null
var _cursor: TextureRect = null

var _tool := -1
var _carried: Dictionary = {}
var _carried_from_area := -1
var _carried_from_cell := -1
var _carry_preview: GardenPlant = null

var _dialog: Control = null
var _dialog_dim: ColorRect = null
var _dialog_title: Label = null
var _dialog_body: Label = null
var _dialog_ok: TextureButton = null
var _dialog_yes: TextureButton = null
var _dialog_no: TextureButton = null
var _dialog_yes_action := Callable()

var _advice_left := 0.0
var _save_left := 0.0
var _money_dirty := false
var _leaving := false
var _tooltip_plant: GardenPlant = null


func _ready() -> void:
	_profile = UserManager.get_current_profile()
	_save = GardenSave.load_from_dir(UserManager.get_current_user_dir())
	_owned_areas = GardenDefs.get_owned_areas(_save)
	_build_stage()
	_build_ui()
	_build_dialog()
	_grant_first_visit()
	_area = _owned_areas[0] if not _owned_areas.is_empty() else GardenDefs.Area.GREENHOUSE
	_page = 0
	_rebuild_area()
	_refresh_toolbar()
	_refresh_money()
	Log.info("禅境花园：进入（%d 个花园页 / %d 盆植物 / 余额 %s）" % [
		_owned_areas.size(), _count_plants(),
		BattleHud.format_money(_profile.coins) if _profile != null else "$0",
	])


func _count_plants() -> int:
	var total := 0
	for area: int in _owned_areas:
		for i in GardenDefs.get_cell_count(area):
			if _save.has_plant(area, i):
				total += 1
	return total


#region 场景搭建
func _build_stage() -> void:
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bg.size = Vector2(800, 600)
	_world = Node2D.new()
	_world.name = "World"
	_stage.add_child(_world)
	_plant_layer = Node2D.new()
	_plant_layer.name = "Plants"
	_plant_layer.z_index = 10
	_world.add_child(_plant_layer)
	_decor_layer = Node2D.new()
	_decor_layer.name = "Decor"
	_world.add_child(_decor_layer)
	_coin_layer = Node2D.new()
	_coin_layer.name = "Coins"
	_coin_layer.z_index = 60
	_world.add_child(_coin_layer)


func _build_ui() -> void:
	_ui = Control.new()
	_ui.name = "UI"
	_ui.size = Vector2(800, 600)
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.z_index = 100
	_stage.add_child(_ui)

	_toolbar = Control.new()
	_toolbar.name = "Toolbar"
	_toolbar.size = Vector2(TOOLBAR_SLOT.x * 9.0, TOOLBAR_SLOT.y)
	_toolbar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(_toolbar)
	for i in GardenDefs.TOOLBAR.size():
		_build_tool_slot(i, GardenDefs.TOOLBAR[i])

	_money_label = _make_label(_ui, MONEY_POS, Vector2(128, 34), 22, Color(1.0, 0.95, 0.55))
	_money_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

	_area_label = _make_label(_ui, Vector2(604, 36), Vector2(132, 26), 18, Color(1, 1, 1))
	_area_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT

	_next_button = TextureButton.new()
	_next_button.texture_normal = AssetRegistry.get_texture("res://pak/images/Zen_NextGarden.png")
	_next_button.position = NEXT_POS
	_next_button.size = Vector2(56, 56)
	_next_button.ignore_texture_size = true
	_next_button.stretch_mode = TextureButton.STRETCH_SCALE
	_next_button.focus_mode = Control.FOCUS_NONE
	_next_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_next_button.pressed.connect(_on_next_pressed)
	_next_button.mouse_entered.connect(_play_sfx.bind(SFX_BLEEP))
	_ui.add_child(_next_button)

	_store_button = TextureButton.new()
	_store_button.texture_normal = AssetRegistry.get_texture("res://pak/images/zenshopbutton.png")
	_store_button.position = STORE_POS
	_store_button.size = Vector2(100, 52)
	_store_button.ignore_texture_size = true
	_store_button.stretch_mode = TextureButton.STRETCH_SCALE
	_store_button.focus_mode = Control.FOCUS_NONE
	_store_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_store_button.pressed.connect(_on_store_pressed)
	_store_button.mouse_entered.connect(_play_sfx.bind(SFX_BLEEP))
	_ui.add_child(_store_button)

	_menu_button = TextureButton.new()
	_menu_button.texture_normal = AssetRegistry.get_texture("res://pak/images/Store_MainMenuButton.png")
	_menu_button.position = MENU_POS
	_menu_button.size = Vector2(96, 56)
	_menu_button.ignore_texture_size = true
	_menu_button.stretch_mode = TextureButton.STRETCH_SCALE
	_menu_button.focus_mode = Control.FOCUS_NONE
	_menu_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_menu_button.pressed.connect(_on_back_pressed)
	_menu_button.mouse_entered.connect(_play_sfx.bind(SFX_BLEEP))
	_ui.add_child(_menu_button)

	_advice_label = _make_label(_ui, Vector2(12, 552), Vector2(560, 40), 17, Color(0.85, 1.0, 0.6))
	_advice_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	_cursor = TextureRect.new()
	_cursor.name = "ToolCursor"
	_cursor.size = Vector2(64, 64)
	_cursor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cursor.z_index = 200
	_cursor.visible = false
	_ui.add_child(_cursor)


func _build_tool_slot(index: int, tool: int) -> void:
	var root := Control.new()
	root.name = "Slot%d" % index
	root.position = TOOLBAR_ORIGIN + Vector2(TOOLBAR_SLOT.x * float(index), 0.0)
	root.size = TOOLBAR_SLOT
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toolbar.add_child(root)

	var bg := TextureRect.new()
	bg.texture = AssetRegistry.get_texture("res://pak/images/ShovelBank.png")
	bg.position = Vector2.ZERO
	bg.size = TOOLBAR_SLOT
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bg)

	var icon := TextureRect.new()
	icon.position = Vector2(7, 7)
	icon.size = Vector2(50, 50)
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture = AssetRegistry.get_texture(GardenDefs.TOOL_TEXTURES[tool])
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(icon)

	var count := Label.new()
	count.position = Vector2(34, 42)
	count.size = Vector2(28, 22)
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	count.add_theme_font_override("font", AssetRegistry.get_font(UI_FONT))
	count.add_theme_font_size_override("font_size", 16)
	count.add_theme_color_override("font_color", Color(1, 1, 1))
	count.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	count.add_theme_constant_override("outline_size", 3)
	count.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(count)

	var button := Button.new()
	button.flat = true
	button.size = TOOLBAR_SLOT
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.pressed.connect(_on_tool_slot_pressed.bind(tool))
	button.mouse_entered.connect(_play_sfx.bind(SFX_BLEEP))
	root.add_child(button)

	_tool_slots[tool] = {"root": root, "icon": icon, "count": count, "button": button}
#endregion


#region 花园页
func _rebuild_area() -> void:
	_collect_all_coins()
	_clear_area_nodes()
	_cell_rects.clear()
	var bg_path := GardenDefs.AREA_BACKGROUNDS[_area]
	_bg.texture = AssetRegistry.get_texture(bg_path)
	_area_label.text = GardenDefs.AREA_NAMES[_area]
	_next_button.visible = _owned_areas.size() > 1
	_store_button.visible = _area != GardenDefs.Area.TREE
	_tool = -1
	_update_cursor()
	if _area == GardenDefs.Area.TREE:
		_build_tree()
	else:
		_build_cells_and_plants()
		if _area != GardenDefs.Area.GREENHOUSE:
			_build_wheelbarrow()
		if _area == GardenDefs.Area.GREENHOUSE and _save.is_tool_bought(GardenDefs.Tool.SNAIL):
			_build_stinky()
	_refresh_toolbar()
	_refresh_advice_default()


func _clear_area_nodes() -> void:
	for child: Node in _plant_layer.get_children():
		child.queue_free()
	_plants.clear()
	for child: Node in _decor_layer.get_children():
		child.queue_free()
	_wheelbarrow = null
	if _stinky != null and is_instance_valid(_stinky):
		_stinky.queue_free()
	_stinky = null
	if _tree != null and is_instance_valid(_tree):
		_tree.queue_free()
	_tree = null


func _build_cells_and_plants() -> void:
	var cells := GardenDefs.get_cells(_area)
	for i in cells.size():
		var pos: Vector2 = cells[i]
		_cell_rects.append(Rect2(pos, GardenDefs.CELL_SIZE))
		var data := _save.get_plant(_area, i)
		if not data.is_empty():
			_spawn_plant(i, data)


func _spawn_plant(cell: int, data: Dictionary) -> GardenPlant:
	var plant := GardenPlant.new()
	plant.position = GardenDefs.get_cells(_area)[cell]
	plant.name = "Plant%d" % cell
	_plant_layer.add_child(plant)
	plant.setup(_area, cell, data)
	plant.coin_requested.connect(_on_plant_coin_requested)
	plant.visual_changed.connect(_on_plant_visual_changed)
	_plants[cell] = plant
	return plant


func _remove_plant_node(cell: int) -> void:
	var plant: Variant = _plants.get(cell)
	_plants.erase(cell)
	if is_instance_valid(plant) and plant is GardenPlant:
		(plant as GardenPlant).queue_free()


func _build_wheelbarrow() -> void:
	_wheelbarrow = Sprite2D.new()
	_wheelbarrow.texture = AssetRegistry.get_texture("res://pak/images/Zen_WheelBarrow.png")
	_wheelbarrow.centered = false
	_wheelbarrow.position = WHEELBARROW_POS
	_wheelbarrow.z_index = 3
	_decor_layer.add_child(_wheelbarrow)


func _build_stinky() -> void:
	_stinky = GardenStinky.new()
	_stinky.name = "Stinky"
	_stinky.setup(_save.stinky_pos, Callable(self, "_get_coins"), MONEY_TARGET)
	_world.add_child(_stinky)


func _build_tree() -> void:
	_tree = GardenTree.new()
	_tree.name = "TreeOfWisdom"
	_tree.setup(_save.tree_height)
	_world.add_child(_tree)
	_world.move_child(_tree, 0)


func _get_coins() -> Array:
	var alive: Array = []
	for coin: Variant in _coins:
		if is_instance_valid(coin) and coin is GardenCoin:
			alive.append(coin)
	return alive
#endregion


#region 输入
func _unhandled_input(event: InputEvent) -> void:
	if _dialog != null and _dialog.visible:
		return
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if not mouse.pressed:
			return
		if mouse.button_index == MOUSE_BUTTON_RIGHT:
			_cancel_tool()
			get_viewport().set_input_as_handled()
			return
		if mouse.button_index == MOUSE_BUTTON_LEFT:
			_handle_left_click(_stage.get_local_mouse_position())
			get_viewport().set_input_as_handled()
			return
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and not key.echo and key.keycode == KEY_ESCAPE:
			_cancel_tool()
			get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	_follow_cursor()
	_prune_coins()
	if _advice_left > 0.0:
		_advice_left -= delta
		if _advice_left <= 0.0:
			_refresh_advice_default()
	_save_left -= delta
	if _save_left <= 0.0:
		_save_left = 8.0
		_save_now()
	if _money_dirty:
		_money_dirty = false
		UserManager.save_users()


func _follow_cursor() -> void:
	if _cursor.visible:
		_cursor.position = _stage.get_local_mouse_position() - _cursor.size * 0.5
	if is_instance_valid(_carry_preview):
		var mouse := _stage.get_local_mouse_position()
		_carry_preview.position = mouse - Vector2(GardenDefs.CELL_SIZE.x * 0.5,
			GardenDefs.PLANT_SOIL_Y)


func _handle_left_click(point: Vector2) -> void:
	for i in range(_coins.size() - 1, -1, -1):
		var coin: Variant = _coins[i]
		if is_instance_valid(coin) and coin is GardenCoin and (coin as GardenCoin).contains_point(point):
			(coin as GardenCoin).collect_to(MONEY_TARGET)
			_play_sfx(SFX_COIN)
			return
	if _area == GardenDefs.Area.TREE:
		_handle_tree_click(point)
		return
	if _stinky != null and is_instance_valid(_stinky) \
			and point.distance_to(_stinky.position) < 56.0:
		if _tool == GardenDefs.Tool.CHOCOLATE and _save.get_tool_num(GardenDefs.Tool.CHOCOLATE) > 0:
			_save.use_tool_num(GardenDefs.Tool.CHOCOLATE)
			_stinky.feed_chocolate()
			_play_sfx(SFX_CHIME)
			_refresh_toolbar()
			return
		_stinky.wake_up()
		_save_advice("臭臭醒了，它会自己捡地上的钱。")
		return
	if _area != GardenDefs.Area.GREENHOUSE and point.distance_to(
			WHEELBARROW_POS + GardenDefs.CELL_SIZE * 0.5) < 52.0:
		_handle_wheelbarrow_click()
		return
	var cell := _cell_at(point)
	if cell < 0:
		if not _carried.is_empty() and _area != GardenDefs.Area.TREE:
			_save_advice("把植物放在花盆格子里面。")
		return
	if _carried.is_empty() and not _plants.has(cell) and not _save.has_plant(_area, cell):
		return
	var plant: Variant = _plants.get(cell)
	if is_instance_valid(plant) and plant is GardenPlant:
		var target := plant as GardenPlant
		if _tool == GardenDefs.Tool.GLOVE:
			_pick_up_plant(target)
			return
		if _tool == GardenDefs.Tool.MONEY_SIGN:
			_confirm_sell(target)
			return
		if _tool == GardenDefs.Tool.CHOCOLATE:
			if target.feed_chocolate():
				_save.use_tool_num(GardenDefs.Tool.CHOCOLATE)
				_play_sfx(SFX_CHIME)
				_refresh_toolbar()
				_save_now()
			else:
				_save_advice("只有成熟又开心的植物才吃巧克力。")
			return
		if _tool == GardenDefs.Tool.WATERING_CAN or _tool == GardenDefs.Tool.GOLD_WATERING_CAN:
			_water_plant(target, _tool == GardenDefs.Tool.GOLD_WATERING_CAN)
			return
		if _tool == GardenDefs.Tool.FERTILIZER:
			_apply_consumable(target, GardenDefs.Tool.FERTILIZER, SFX_FERTILIZER)
			return
		if _tool == GardenDefs.Tool.BUG_SPRAY:
			_apply_consumable(target, GardenDefs.Tool.BUG_SPRAY, SFX_BUG)
			return
		if _tool == GardenDefs.Tool.PHONOGRAPH:
			if target.satisfy(GardenDefs.Tool.PHONOGRAPH):
				_play_sfx(SFX_PHONOGRAPH)
				_save_now()
			else:
				target.flash_bubble()
				_save_advice("它现在不想听音乐。")
			return
		target.flash_bubble()
		_save_advice(_plant_status_text(target))
		return
	if not _carried.is_empty():
		_place_carried(_area, cell)


func _cell_at(point: Vector2) -> int:
	for i in _cell_rects.size():
		if (_cell_rects[i] as Rect2).has_point(point):
			return i
	return -1


func _handle_wheelbarrow_click() -> void:
	if not _carried.is_empty():
		if _save.get_wheelbarrow().is_empty():
			_save.set_wheelbarrow(_carried)
			_carried = {}
			_carried_from_area = -1
			_carried_from_cell = -1
			_clear_carry_preview()
			_set_tool(-1)
			_save_now()
			_save_advice("植物放进独轮车里了，可以翻页后再拿出来。")
		else:
			_save_advice("独轮车已经有一盆植物了。")
		return
	var stored := _save.get_wheelbarrow()
	if stored.is_empty():
		_save_advice("独轮车是空的。用手套把植物搬过来，或者把手里这盆放进去。")
		return
	_save.set_wheelbarrow({})
	_start_carry(stored, -1, -1)
	_set_tool(GardenDefs.Tool.GLOVE)
	_save_now()


func _handle_tree_click(point: Vector2) -> void:
	if _tree == null or not _tree.can_hit(point):
		return
	if _tool == GardenDefs.Tool.TREE_FOOD:
		if _save.get_tool_num(GardenDefs.Tool.TREE_FOOD) <= 0:
			_save_advice("没有树肥料了，去商店买一袋。")
			return
		_save.use_tool_num(GardenDefs.Tool.TREE_FOOD)
		_tree.grow()
		_save.tree_height = _tree.height
		_play_sfx(SFX_GROW)
		_refresh_toolbar()
		_save_now()
		return
	_tree.talk()
#endregion


#region 工具
func _on_tool_slot_pressed(tool: int) -> void:
	_play_sfx(SFX_TAP)
	if not _tool_available(tool):
		_save_advice(_tool_unavailable_text(tool))
		return
	if tool == GardenDefs.Tool.WHEELBARROW:
		_handle_wheelbarrow_click()
		return
	if tool == GardenDefs.Tool.GLOVE and not _carried.is_empty() and _tool == tool:
		_cancel_tool()
		return
	_set_tool(tool if _tool != tool else -1)


func _set_tool(tool: int) -> void:
	_tool = tool
	_refresh_toolbar()
	_update_cursor()


func _cancel_tool() -> void:
	if _tool == GardenDefs.Tool.GLOVE and not _carried.is_empty():
		_return_carried()
	_set_tool(-1)


func _tool_available(tool: int) -> bool:
	if tool == GardenDefs.Tool.WHEELBARROW:
		return _area != GardenDefs.Area.GREENHOUSE and _area != GardenDefs.Area.TREE
	if tool == GardenDefs.Tool.TREE_FOOD:
		return _area == GardenDefs.Area.TREE
	if tool == GardenDefs.Tool.MONEY_SIGN:
		return _area != GardenDefs.Area.TREE
	if _area == GardenDefs.Area.TREE:
		return false
	if tool == GardenDefs.Tool.WATERING_CAN:
		return true
	if tool == GardenDefs.Tool.FERTILIZER:
		return _save.get_tool_num(tool) > 0
	if tool == GardenDefs.Tool.BUG_SPRAY:
		return _save.get_tool_num(tool) > 0
	if tool == GardenDefs.Tool.CHOCOLATE:
		return _save.get_tool_num(tool) > 0
	if tool == GardenDefs.Tool.PHONOGRAPH:
		return _save.is_tool_bought(tool)
	if tool == GardenDefs.Tool.GLOVE:
		return _save.is_tool_bought(tool)
	return false


func _tool_unavailable_text(tool: int) -> String:
	match tool:
		GardenDefs.Tool.FERTILIZER:
			return "肥料用完了，去商店买一包吧。"
		GardenDefs.Tool.BUG_SPRAY:
			return "杀虫剂用完了，去商店买一瓶吧。"
		GardenDefs.Tool.CHOCOLATE:
			return "没有巧克力。"
		GardenDefs.Tool.PHONOGRAPH:
			return "还没有留声机，去商店买一台。"
		GardenDefs.Tool.GLOVE:
			return "还没有手套，去商店买一副。"
		GardenDefs.Tool.TREE_FOOD:
			return "树肥料要在商店买。"
		_:
			return "现在用不了这个工具。"


func _refresh_toolbar() -> void:
	var gold := _save.is_tool_bought(GardenDefs.Tool.GOLD_WATERING_CAN)
	for tool: int in _tool_slots.keys():
		var node: Dictionary = _tool_slots[tool]
		var root: Control = node["root"]
		var icon: TextureRect = node["icon"]
		var count: Label = node["count"]
		var button: Button = node["button"]
		var available := _tool_available(tool)
		button.disabled = false
		root.modulate = Color(1, 1, 1, 1.0) if available else Color(0.55, 0.55, 0.55, 0.72)
		icon.texture = AssetRegistry.get_texture(
			GardenDefs.TOOL_TEXTURES[GardenDefs.Tool.GOLD_WATERING_CAN]
			if tool == GardenDefs.Tool.WATERING_CAN and gold
			else GardenDefs.TOOL_TEXTURES[tool])
		var show_count := tool in [GardenDefs.Tool.FERTILIZER, GardenDefs.Tool.BUG_SPRAY,
			GardenDefs.Tool.CHOCOLATE, GardenDefs.Tool.TREE_FOOD]
		if show_count:
			count.text = "x%d" % _save.get_tool_num(tool)
			count.visible = true
		else:
			count.visible = false
		if tool == _tool:
			root.modulate = Color(1.0, 0.94, 0.55, 1.0)
			icon.scale = Vector2(1.08, 1.08)
		else:
			icon.scale = Vector2.ONE


func _update_cursor() -> void:
	if _tool < 0:
		_cursor.visible = false
		return
	var texture_path: String = GardenDefs.TOOL_TEXTURES.get(_tool, "")
	if _tool == GardenDefs.Tool.WATERING_CAN and _save.is_tool_bought(GardenDefs.Tool.GOLD_WATERING_CAN):
		texture_path = GardenDefs.TOOL_TEXTURES[GardenDefs.Tool.GOLD_WATERING_CAN]
	if texture_path.is_empty():
		_cursor.visible = false
		return
	_cursor.texture = AssetRegistry.get_texture(texture_path)
	_cursor.visible = true


func _water_plant(target: GardenPlant, gold: bool) -> void:
	var ok := target.satisfy(GardenDefs.Tool.WATERING_CAN)
	if not ok:
		target.flash_bubble()
		_save_advice("它现在不需要浇水。")
		return
	_play_sfx(SFX_WATER)
	_spawn_water_effect(target)
	if gold:
		for key: Variant in _plants.keys():
			var other: Variant = _plants[key]
			if is_instance_valid(other) and other is GardenPlant and other != target:
				var p := other as GardenPlant
				if p.global_position.distance_to(target.global_position) < 140.0:
					p.satisfy(GardenDefs.Tool.WATERING_CAN)
	_save_now()
	_tutorial_on_water()


func _apply_consumable(target: GardenPlant, tool: int, sfx: String) -> void:
	if _save.get_tool_num(tool) <= 0:
		_save_advice(_tool_unavailable_text(tool))
		return
	if not target.satisfy(tool):
		target.flash_bubble()
		_save_advice("它现在不需要这个。")
		return
	_save.use_tool_num(tool)
	_play_sfx(sfx)
	_refresh_toolbar()
	_save_now()
	if tool == GardenDefs.Tool.FERTILIZER:
		_tutorial_on_fertilizer()
#endregion


#region 搬盆 / 卖盆
func _pick_up_plant(plant: GardenPlant) -> void:
	_start_carry(plant.get_data(), _area, plant.cell)
	_save.erase_plant(_area, plant.cell)
	_remove_plant_node(plant.cell)
	_save_now()


func _start_carry(data: Dictionary, from_area: int, from_cell: int) -> void:
	_carried = data.duplicate(true)
	_carried_from_area = from_area
	_carried_from_cell = from_cell
	_clear_carry_preview()
	_carry_preview = GardenPlant.new()
	_world.add_child(_carry_preview)
	_carry_preview.setup(-1, -1, _carried)
	_carry_preview.modulate = Color(1, 1, 1, 0.78)
	_carry_preview.z_index = 80
	_carry_preview.set_process(false)
	_save_advice("拿着这盆植物，翻页或点空花盆放下；右键放回原处。")


func _clear_carry_preview() -> void:
	if is_instance_valid(_carry_preview):
		_carry_preview.queue_free()
	_carry_preview = null


func _place_carried(area: int, cell: int) -> void:
	if _carried.is_empty():
		return
	var species := StringName(str(_carried.get("species", "")))
	if not GardenDefs.area_accepts(area, species):
		_save_advice(_area_reject_text(area, species))
		return
	if _save.has_plant(area, cell):
		_save_advice("这个花盆已经有植物了。")
		return
	_save.set_plant(area, cell, _carried)
	_carried = {}
	_carried_from_area = -1
	_carried_from_cell = -1
	_clear_carry_preview()
	_set_tool(-1)
	_spawn_plant(cell, _save.get_plant(area, cell))
	_play_sfx(SFX_PLANT)
	_save_now()


func _area_reject_text(area: int, species: StringName) -> String:
	if area == GardenDefs.Area.AQUARIUM:
		return "水族馆只能放水生植物。"
	if area == GardenDefs.Area.MUSHROOM:
		return "蘑菇园只收蘑菇和夜行植物。"
	if GardenDefs.is_aquatic(species):
		return "水生植物要放到水族馆里。"
	return "这盆植物不能放在这里。"


func _return_carried() -> void:
	if _carried.is_empty():
		return
	if _carried_from_area >= 0 and _carried_from_cell >= 0 \
			and not _save.has_plant(_carried_from_area, _carried_from_cell):
		var area := _carried_from_area
		var cell := _carried_from_cell
		_save.set_plant(area, cell, _carried)
		if area == _area:
			_spawn_plant(cell, _save.get_plant(area, cell))
		_carried = {}
		_carried_from_area = -1
		_carried_from_cell = -1
		_clear_carry_preview()
		_save_now()
		return
	if _save.get_wheelbarrow().is_empty():
		_save.set_wheelbarrow(_carried)
		_carried = {}
		_carried_from_area = -1
		_carried_from_cell = -1
		_clear_carry_preview()
		_save_now()
		return
	for area: int in _owned_areas:
		if area == GardenDefs.Area.TREE:
			continue
		if GardenDefs.area_accepts(area, StringName(str(_carried.get("species", "")))) \
				and _save.find_empty_cell(area) >= 0:
			var cell := _save.find_empty_cell(area)
			if cell >= 0:
				_save.set_plant(area, cell, _carried)
				_carried = {}
				_clear_carry_preview()
				_save_now()
				return
	_save_advice("没有地方放这盆植物了。")


func _confirm_sell(plant: GardenPlant) -> void:
	var price := GardenDefs.sell_price(plant.get_data())
	var species_name := _species_display_name(StringName(str(plant.get_data().get("species", ""))))
	_show_confirm("卖掉这盆植物？",
		"戴夫愿意用 %s 买下这盆%s。\n卖掉之后就找不回来了。" % [
			BattleHud.format_money(price), species_name],
		_do_sell.bind(plant.cell, price))


func _do_sell(cell: int, price: int) -> void:
	var plant: Variant = _plants.get(cell)
	if not (plant is GardenPlant):
		return
	_save.erase_plant(_area, cell)
	_remove_plant_node(cell)
	if _profile != null:
		_profile.add_coins(price)
		_money_dirty = true
	_refresh_money()
	_play_sfx(SFX_POINTS)
	_save_advice("卖出去了，+%s。" % BattleHud.format_money(price))
	_save_now()


func _species_display_name(species: StringName) -> String:
	var def := PlantRegistry.find(ModLoader.registries, species)
	return def.display_name if def != null else String(species)
#endregion


#region 钱 / 蜗牛 / 树
func _on_plant_coin_requested(kind: int, world_position: Vector2) -> void:
	var coin := GardenCoin.new()
	coin.setup(kind, world_position + Vector2(randf_range(-16, 16), randf_range(-6, 6)))
	coin.scored.connect(_on_coin_scored)
	_coin_layer.add_child(coin)
	_coins.append(coin)


func _on_coin_scored(value: int) -> void:
	if _profile == null:
		return
	_profile.add_coins(value)
	_money_dirty = true
	_refresh_money()
	_play_sfx(SFX_COIN)


func _collect_all_coins() -> void:
	for coin: Variant in _coins:
		if is_instance_valid(coin) and coin is GardenCoin and not (coin as GardenCoin)._picked:
			if _profile != null:
				_profile.add_coins((coin as GardenCoin).value)
				_money_dirty = true
			(coin as GardenCoin).queue_free()
	_coins.clear()
	_refresh_money()


func _prune_coins() -> void:
	for i in range(_coins.size() - 1, -1, -1):
		var coin: Variant = _coins[i]
		if not is_instance_valid(coin) or not (coin is GardenCoin):
			_coins.remove_at(i)


func _refresh_money() -> void:
	if _money_label == null:
		return
	_money_label.text = BattleHud.format_money(_profile.coins) if _profile != null else "$0"


func _on_plant_visual_changed() -> void:
	_save_now()
#endregion


#region 页 / 商店 / 返回
func _on_next_pressed() -> void:
	if _owned_areas.size() <= 1:
		return
	_play_sfx(SFX_TAP)
	_save_plant_nodes()
	if _stinky != null and is_instance_valid(_stinky):
		_save.stinky_pos = _stinky.position
	_page = (_page + 1) % _owned_areas.size()
	_area = _owned_areas[_page]
	_rebuild_area()
	_save_now()


func _on_store_pressed() -> void:
	_play_sfx(SFX_TAP)
	_save_now()
	GardenDefs.store_return_scene = SELF_SCENE
	GlobalUtils.change_scene(STORE_SCENE)


func _on_back_pressed() -> void:
	_play_sfx(SFX_GRAVE)
	_leave_garden()


func _leave_garden() -> void:
	if _leaving:
		return
	_leaving = true
	if not _carried.is_empty():
		_return_carried()
	_save_plant_nodes()
	if _stinky != null and is_instance_valid(_stinky):
		_save.stinky_pos = _stinky.position
	_collect_all_coins()
	_save_now()
	GlobalUtils.change_scene(START_MENU_SCENE)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE:
		if _save != null and not _leaving:
			_save_plant_nodes()
			_save.save()
#endregion


#region 存档
func _save_plant_nodes() -> void:
	for cell: Variant in _plants.keys():
		var plant: Variant = _plants[cell]
		if is_instance_valid(plant) and plant is GardenPlant:
			_save.set_plant(_area, int(cell), (plant as GardenPlant).get_data())


func _save_now() -> void:
	if _save == null:
		return
	_save_plant_nodes()
	if _stinky != null and is_instance_valid(_stinky):
		_save.stinky_pos = _stinky.position
	_save.save()
	if _money_dirty:
		_money_dirty = false
		UserManager.save_users()
#endregion


#region 新手引导 / 提示
func _grant_first_visit() -> void:
	if _save.first_visit:
		if not _save.tutorial_done:
			_save_advice("拿起左上角的水壶，给金盏花浇水。")
		return
	var free_left := 2
	for cell in 32:
		if free_left <= 0:
			break
		if not _save.has_plant(GardenDefs.Area.GREENHOUSE, cell):
			_save.set_plant(GardenDefs.Area.GREENHOUSE, cell,
				GardenSave.make_new_plant(&"pvz:marigold"))
			free_left -= 1
	_save.first_visit = true
	_save.save()
	_show_message("欢迎来到禅境花园！",
		"这两盆金盏花送给你。\n先拿左上角的水壶给它们浇水，\n等它们想要肥料时，去商店买一包肥料。\n\n成熟以后，它们会自己掉钱。")


func _tutorial_on_water() -> void:
	if _save.tutorial_done:
		return
	_save_advice("继续浇水，浇到它头顶的气泡变成肥料袋为止。")


func _tutorial_on_fertilizer() -> void:
	if _save.tutorial_done:
		return
	_save.tutorial_done = true
	_save.save()
	_show_message("干得好！",
		"这株植物长大了。\n继续照顾它，它会给你掉金币和钻石。\n花园里的钱点一下就能收进钱袋。")


func _plant_status_text(plant: GardenPlant) -> String:
	match plant.get_need():
		GardenDefs.Need.WATER:
			return "%s想喝水了。" % _species_display_name(StringName(str(plant.data.get("species", ""))))
		GardenDefs.Need.FERTILIZER:
			return "它想要肥料。"
		GardenDefs.Need.BUG_SPRAY:
			return "它有虫了，需要杀虫剂。"
		GardenDefs.Need.PHONOGRAPH:
			return "它想听点音乐。"
		_:
			return "它现在很满足。"


func _save_advice(text: String) -> void:
	_advice_label.text = text
	_advice_left = 4.0


func _refresh_advice_default() -> void:
	if _area == GardenDefs.Area.TREE:
		_advice_label.text = "选树肥料点树，可以让它长高。点树它会说话。"
		return
	if not _save.tutorial_done and not _save.first_visit:
		return
	if not _save.tutorial_done:
		if _save.get_tool_num(GardenDefs.Tool.FERTILIZER) > 0:
			_advice_label.text = "选肥料，撒在想要肥料的那盆植物上。"
		else:
			_advice_label.text = "拿左上角的水壶浇水；气泡变肥料袋后去商店买肥料。"
		return
	_advice_label.text = "水壶浇水 / 肥料催长 / 气泡里的虫子用杀虫剂 / 音符用留声机。"
#endregion


#region 弹窗
func _build_dialog() -> void:
	_dialog = Control.new()
	_dialog.name = "GardenDialog"
	_dialog.size = Vector2(800, 600)
	_dialog.mouse_filter = Control.MOUSE_FILTER_STOP
	_dialog.z_index = 300
	_dialog.visible = false
	_ui.add_child(_dialog)

	_dialog_dim = ColorRect.new()
	_dialog_dim.color = Color(0, 0, 0, 0.45)
	_dialog_dim.size = Vector2(800, 600)
	_dialog_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_dialog.add_child(_dialog_dim)

	var frame := TextureRect.new()
	frame.texture = AssetRegistry.get_texture(DIALOG_BG)
	frame.position = Vector2(238.5, 145.0)
	frame.size = Vector2(323, 310)
	frame.mouse_filter = Control.MOUSE_FILTER_STOP
	_dialog.add_child(frame)

	_dialog_title = _make_label(frame, Vector2(30, 16), Vector2(263, 34), 18, Color(1.0, 0.93, 0.45))
	_dialog_body = _make_label(frame, Vector2(34, 56), Vector2(255, 188), 16, Color(0.96, 0.94, 0.82))
	_dialog_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	_dialog_ok = _make_dialog_button(frame, Vector2(101, 258), "确定")
	_dialog_ok.pressed.connect(_close_dialog)
	_dialog_yes = _make_dialog_button(frame, Vector2(24, 258), "是")
	_dialog_yes.pressed.connect(_on_dialog_yes)
	_dialog_no = _make_dialog_button(frame, Vector2(178, 258), "否")
	_dialog_no.pressed.connect(_close_dialog)


func _make_dialog_button(parent: Control, pos: Vector2, text: String) -> TextureButton:
	var button := TextureButton.new()
	button.texture_normal = AssetRegistry.get_texture(BUTTON_BG)
	button.position = pos
	button.size = Vector2(120, 40)
	button.focus_mode = Control.FOCUS_NONE
	parent.add_child(button)
	var label := _make_label(button, Vector2.ZERO, button.size, 18, Color(0.15, 0.42, 0.12))
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return button


func _show_message(title: String, body: String) -> void:
	_dialog_title.text = title
	_dialog_body.text = body
	_dialog_ok.visible = true
	_dialog_yes.visible = false
	_dialog_no.visible = false
	_dialog.visible = true


func _show_confirm(title: String, body: String, on_yes: Callable) -> void:
	_dialog_title.text = title
	_dialog_body.text = body
	_dialog_ok.visible = false
	_dialog_yes.visible = true
	_dialog_no.visible = true
	_dialog_yes_action = on_yes
	_dialog.visible = true


func _on_dialog_yes() -> void:
	var action := _dialog_yes_action
	_dialog_yes_action = Callable()
	_close_dialog()
	if action.is_valid():
		action.call()


func _close_dialog() -> void:
	_dialog.visible = false
#endregion


#region 小件
func _make_label(parent: Control, pos: Vector2, size: Vector2, font_size: int,
		color: Color) -> Label:
	var label := Label.new()
	label.position = pos
	label.size = size
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", AssetRegistry.get_font(UI_FONT))
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color(0.05, 0.05, 0.05))
	label.add_theme_constant_override("outline_size", 4)
	parent.add_child(label)
	return label


func _play_sfx(path: String) -> void:
	SoundManager.play_sfx_with_pool(AssetRegistry.get_audio(path))


func _spawn_water_effect(target: GardenPlant) -> void:
	for i in 5:
		var drop := Sprite2D.new()
		drop.texture = AssetRegistry.get_texture("res://pak/images/waterdrop.png")
		drop.position = target.position + Vector2(randf_range(18, 56), 14.0 + i * 3.0)
		drop.modulate = Color(0.8, 0.9, 1.0, 0.9)
		drop.z_index = 70
		_world.add_child(drop)
		var tween := create_tween()
		tween.tween_property(drop, "position:y", drop.position.y - 26.0, 0.35)\
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.parallel().tween_property(drop, "modulate:a", 0.0, 0.45)
		tween.tween_callback(drop.queue_free)
#endregion
