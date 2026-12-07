extends Control
## 自制关卡选关页：5 列 × 4 行分页网格，卡片上直接写关卡名
##
## 布局照 Dream `mods_builtin/custom_level/custom_choose_level.tscn`（同一套选关贴图：
## `Challenge_Blank` 卡片 + `Challenge_Window` 悬停框 + `MiniGame_trophy` 通关标记），
## 区别只有一处：本工程的关卡来源多一条「模组目录下的 levels/」，所以提示文案里两个目录都写。
##
## 数据全走 `custom_level_catalog.gd`；**能不能进关**以 `level` 表为准 ——
## 关卡在启动时登记（见 `main.gd`），所以运行中才丢进来的关卡会显示成半透明「重启后可用」。
##
## 进关参数（`BattleLauncher.enter()` 的形状）在 `_build_entry()` 里拼：
## 比冒险 / 挑战多两个键 —— `custom_level: true`（不写进度）与 `return_scene`（打完回本页）。

const Catalog := preload("custom_level_catalog.gd")

## 回主菜单
const START_MENU_SCENE := "res://src/menus/start_menu/start_menu.tscn"
## 选关贴图（原版 pak 素材，只读引用）
const BLANK_TEXTURE := "res://pak/images/Challenge_Blank.png"
const WINDOW_TEXTURE := "res://pak/images/Challenge_Window.png"
const WINDOW_HIGHLIGHT_TEXTURE := "res://pak/images/Challenge_Window_Highlight.png"
const TROPHY_TEXTURE := "res://pak/images/MiniGame_trophy.png"
const BUTTON_TEXTURE := "res://pak/images/SeedChooser_Button2.png"
const BUTTON_GLOW_TEXTURE := "res://pak/images/SeedChooser_Button2_Glow.png"
## 卡片尺寸（原版 `Challenge_Blank` 的 104x115）
const CARD_SIZE := Vector2(104.0, 115.0)
## 网格列数 / 每页条数（5 × 4 = 20，与 Dream 一致）
const GRID_COLUMNS := 5
const ROWS_PER_PAGE := 4
const PER_PAGE := GRID_COLUMNS * ROWS_PER_PAGE
## 卡片名字色（原版选关按钮的深蓝黑）
const NAME_COLOR := Color(0.152941, 0.133333, 0.337255, 1.0)
## 未登记卡片的压暗
const UNREGISTERED_MODULATE := Color(1.0, 1.0, 1.0, 0.45)

@onready var _grid: GridContainer = $Stage/View/Grid
@onready var _empty: Label = $Stage/View/Empty
@onready var _hint: Label = $Stage/Hint
@onready var _page_label: Label = $Stage/LabelPage
@onready var _last_button: TextureButton = $Stage/Last
@onready var _next_button: TextureButton = $Stage/Next
@onready var _help_button: TextureButton = $Stage/Help
@onready var _menu_button: TextureButton = $Stage/MainMenu

## 本次扫到的关卡（`custom_level_catalog.gd` 的形状）
var _entries: Array[Dictionary] = []
## 通关次数 `{关卡 id: 次数}`
var _records: Dictionary = {}
## 当前页（0 起）
var _page := 0
## 帮助覆盖层（点「帮助」现搭，关掉即释放）
var _help_layer: Control = null


func _ready() -> void:
	_grid.columns = GRID_COLUMNS
	_last_button.pressed.connect(_step_page.bind(-1))
	_next_button.pressed.connect(_step_page.bind(1))
	_help_button.pressed.connect(_show_help)
	_menu_button.pressed.connect(_back_to_menu)
	_refresh()


## 重新扫描目录并重建当前页
##
## 扫到的东西和 `level` 表不一定一致：本页只按「表里有没有」决定能不能点，
## 表里没有的照样显示（半透明），玩家能看出「文件放对了，但还没重启」。
func _refresh() -> void:
	_entries = Catalog.scan()
	_records = Catalog.load_records()
	_page = 0
	_rebuild_page()
	Log.info("自制关卡选关页：扫到 %d 个关卡（玩家目录 %s）"
		% [_entries.size(), Catalog.PLAYER_DIR])


func _rebuild_page() -> void:
	for child: Node in _grid.get_children():
		child.queue_free()
	_empty.visible = _entries.is_empty()
	if _entries.is_empty():
		_empty.text = "还没有自制关卡\n把一个 `extends BattleLevel` 的关卡脚本放进\n%s\n（一关一个子目录，目录名 = 关卡 id）" \
			% Catalog.get_player_dir_display()
	var total_pages := _page_count()
	_page = clampi(_page, 0, total_pages - 1)
	var begin := _page * PER_PAGE
	var end_index := mini(begin + PER_PAGE, _entries.size())
	for i in range(begin, end_index):
		_grid.add_child(_make_card(_entries[i]))
	_hint.text = "共 %d 关 · 这里只读 user://custom_level 与各模组 levels/（新放进来的重启后出现）" % _entries.size()
	_update_pager(total_pages)


func _page_count() -> int:
	return maxi(1, ceili(float(_entries.size()) / float(PER_PAGE)))


func _step_page(delta: int) -> void:
	_page += delta
	_rebuild_page()


func _update_pager(total_pages: int) -> void:
	_page_label.text = "第 %d / %d 页" % [_page + 1, total_pages]
	_last_button.disabled = _page <= 0
	_next_button.disabled = _page >= total_pages - 1
	_last_button.modulate = Color(1, 1, 1, 0.45) if _last_button.disabled else Color.WHITE
	_next_button.modulate = Color(1, 1, 1, 0.45) if _next_button.disabled else Color.WHITE


#region 卡片
## 一张关卡卡片：底卡 + 悬停框按钮 + 关卡名 + 通关奖杯
func _make_card(entry: Dictionary) -> Control:
	var level_id := _level_id_of(entry)
	var registered := not BattleLevels.find_definition(ModLoader.registries, level_id).is_empty()

	var card := TextureRect.new()
	card.custom_minimum_size = CARD_SIZE
	card.texture = AssetRegistry.get_texture(BLANK_TEXTURE)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var button := TextureButton.new()
	button.name = "Button"
	button.position = Vector2(-7.0, -2.0)
	button.size = Vector2(118.0, 120.0)
	button.texture_normal = AssetRegistry.get_texture(WINDOW_TEXTURE)
	button.texture_hover = AssetRegistry.get_texture(WINDOW_HIGHLIGHT_TEXTURE)
	button.texture_pressed = AssetRegistry.get_texture(WINDOW_HIGHLIGHT_TEXTURE)
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.focus_mode = Control.FOCUS_NONE
	button.tooltip_text = "关卡 id：%s\n脚本：%s" % [String(level_id), String(entry.get("source", ""))]
	card.add_child(button)

	var name_label := Label.new()
	name_label.name = "Name"
	name_label.text = String(entry.get("name", ""))
	name_label.position = Vector2(2.0, 78.0)
	name_label.size = Vector2(CARD_SIZE.x - 4.0, 34.0)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_label.add_theme_font_size_override("font_size", 12)
	name_label.add_theme_color_override("font_color", NAME_COLOR)
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(name_label)

	var clears := int(_records.get(String(level_id), 0))
	if clears > 0:
		var trophy := TextureRect.new()
		trophy.texture = AssetRegistry.get_texture(TROPHY_TEXTURE)
		trophy.position = Vector2(-9.0, -6.0)
		trophy.size = Vector2(48.0, 47.0)
		trophy.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		trophy.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		trophy.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(trophy)
		if clears > 1:
			var count := Label.new()
			count.text = "×%d" % clears
			count.position = Vector2(-9.0, 30.0)
			count.size = Vector2(48.0, 16.0)
			count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			count.add_theme_font_size_override("font_size", 11)
			count.add_theme_color_override("font_color", Color(1.0, 0.93, 0.45, 1.0))
			count.add_theme_color_override("font_outline_color", Color(0, 0, 0, 1))
			count.add_theme_constant_override("outline_size", 3)
			count.mouse_filter = Control.MOUSE_FILTER_IGNORE
			card.add_child(count)

	if registered:
		button.pressed.connect(_on_level_pressed.bind(entry))
	else:
		## 文件在、`level` 表里没有：启动后才登记，只能等重启
		card.modulate = UNREGISTERED_MODULATE
		button.disabled = true
		button.tooltip_text += "\n（本次运行没登记，重启游戏后可用）"
		var hint := Label.new()
		hint.text = "重启后可用"
		hint.position = Vector2(0.0, 40.0)
		hint.size = Vector2(CARD_SIZE.x, 18.0)
		hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hint.add_theme_font_size_override("font_size", 11)
		hint.add_theme_color_override("font_color", Color(1.0, 0.35, 0.25, 1.0))
		hint.add_theme_color_override("font_outline_color", Color(0, 0, 0, 1))
		hint.add_theme_constant_override("outline_size", 3)
		hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(hint)
	return card


func _level_id_of(entry: Dictionary) -> String:
	return "custom_level:" + String(entry.get("id", ""))
#endregion


#region 进关
## 点卡片：按登记表拼一份进关参数 → 交给 `BattleLauncher`
func _on_level_pressed(entry: Dictionary) -> void:
	var params := _build_entry(entry)
	if params.is_empty():
		return
	if not BattleLauncher.enter(params):
		return
	Log.info("自制关卡选关页：进入 %s（%s）"
		% [String(params["display_name"]), String(params["level_id"])])


## 拼进关参数（`BattleLauncher / battle_screen` 认的形状）
##
## 比冒险 / 挑战多两个键：`custom_level: true`（不写进度）与 `return_scene`（打完回本页）。
## 关卡定义从这里现建一份：`level` 表里存的只是脚本路径，实例上的波数 / 场景才是准的。
func _build_entry(entry: Dictionary) -> Dictionary:
	var level_id := _level_id_of(entry)
	var level := BattleLevels.create(ModLoader.registries, level_id)
	if level == null:
		Log.error("自制关卡选关页：关卡 %s 建不起来（见上方 BattleLevels 日志）" % level_id)
		return {}
	return {
		## 自制关卡不占冒险序号：level 固定 0，进度相关逻辑全靠 `custom_level`
		"level": 0,
		"level_id": level.level_id,
		"display_name": level.display_name,
		"custom_level": true,
		"round": 1,
		"scene_id": level.scene_id,
		"flow_id": level.flow_id,
		"wave_count": level.get_wave_count(1),
		"first_wave_delay": level.get_first_wave_delay(1),
		"is_replay": int(_records.get(String(level.level_id), 0)) > 0,
		## 打完 / 中途退出都回本页（`battle_screen._return_to_menu()`）
		"return_scene": scene_file_path,
	}


func _back_to_menu() -> void:
	GlobalUtils.change_scene(START_MENU_SCENE)
#endregion


#region 帮助
## 「帮助」覆盖层：目录 / 写法 / 重启生效 / 进度口径，一页说完
func _show_help() -> void:
	if _help_layer != null and is_instance_valid(_help_layer):
		_help_layer.visible = true
		return
	var layer := Control.new()
	layer.name = "HelpLayer"
	layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(layer)

	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.0, 0.0, 0.0, 0.62)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(dim)

	var panel := PanelContainer.new()
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -340.0
	panel.offset_top = -230.0
	panel.offset_right = 340.0
	panel.offset_bottom = 230.0
	panel.add_theme_stylebox_override("panel", UiStyle.box(
		Color(0.0862745, 0.0941176, 0.0705882, 0.97), 12.0,
		Color(0.85098, 0.780392, 0.4, 1.0), 2, 20.0))
	layer.add_child(panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	panel.add_child(column)

	var title := UiStyle.label("帮助 · 自制关卡", UiStyle.FONT_SIZE_SECTION)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)

	var body := Label.new()
	body.text = _help_text()
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_font_size_override("font_size", UiStyle.FONT_SIZE_SMALL)
	body.add_theme_color_override("font_color", UiStyle.TEXT_MUTED)
	scroll.add_child(body)

	var close_row := HBoxContainer.new()
	close_row.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_child(close_row)
	var close := _make_text_button("关闭")
	close.pressed.connect(_hide_help)
	close_row.add_child(close)
	_help_layer = layer


func _hide_help() -> void:
	if _help_layer != null and is_instance_valid(_help_layer):
		_help_layer.visible = false


func _help_text() -> String:
	var lines: PackedStringArray = [
		"【放在哪】",
		"· 玩家目录：%s" % Catalog.get_player_dir_display(),
		"· 一关一个子目录（目录名 = 关卡 id，只能小写 a-z 0-9 _ . -）；也可以直接把 xxx.gd 丢进目录（文件名 = 关卡 id）。",
		"· 模组可以在自己目录下的 levels/ 里带关卡，本模组自带的「浓雾 · 50 波」就是一例。",
		"",
		"【怎么写】",
		"· 关卡脚本 extends BattleLevel：参数写 _init()，流程写 run_flow()（参考 mods/custom_level/levels/fog_50_waves/level.gd）。",
		"· 自制关卡 adventure_level 保持 0，不要占用冒险序号。",
		"· 资源一律 res:// 绝对路径；日志用 Log.info()。",
		"",
		"【什么时候生效】",
		"· 关卡在游戏启动时登记进 level 表：新放进来的关卡要重启游戏才出现在本页。",
		"· 只改了脚本内容（目录没动）重启后同样生效。",
		"",
		"【结算口径】",
		"· 自制关卡不写冒险 / 挑战存档、不掉战利品；赢了直接回本页。",
		"· 通关次数记在本模组自己的 user://custom_level_state.json 里。",
	]
	return "\n".join(lines)


## 小号文字按钮（与页面底部那排同贴图）
func _make_text_button(text: String) -> TextureButton:
	var button := TextureButton.new()
	button.texture_normal = AssetRegistry.get_texture(BUTTON_TEXTURE)
	button.texture_hover = AssetRegistry.get_texture(BUTTON_GLOW_TEXTURE)
	button.texture_pressed = AssetRegistry.get_texture(BUTTON_GLOW_TEXTURE)
	button.custom_minimum_size = Vector2(111.0, 26.0)
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.focus_mode = Control.FOCUS_NONE
	var label := Label.new()
	label.text = text
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 14)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(label)
	return button
#endregion


## ESC / 菜单键：帮助开着先关帮助，否则回主菜单
func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed(KeyBindings.ACTION_MENU):
		return
	get_viewport().set_input_as_handled()
	if _help_layer != null and is_instance_valid(_help_layer) and _help_layer.visible:
		_hide_help()
		return
	_back_to_menu()
