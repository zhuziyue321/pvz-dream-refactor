extends Control
## 图鉴（原版 `AlmanacDialog`，实现见 `Lawn/Widget/AlmanacDialog.cpp`）
##
## 三页：索引 → 植物 / 僵尸，页签在索引页是「查看植物 / 查看僵尸」，
## 翻到任一页后左下角换成「索引」、右下角常驻「关闭」。
##
## **数据来源**：
##   · 卡片：`AlmanacText.ALMANAC_SEEDS` 的原版种子顺序（0~48，与 `PlantData.PLANTS` 前 49 条一致）；
##     卡片底图 / 价格 / 冷却取 `CardRegistry`、`PlantDef`；
##   · 僵尸：`AlmanacText.ALMANAC_ZOMBIES` 的原版 enum 顺序（0~25，红眼巨人不在图鉴里）；
##     名字取 `ZombieDef`，文字取 `ZombieData` / `AlmanacText`；
##   · 解锁口径：植物 = 关卡进度（`PlayerProfile.plant_count_for_level()`）+ 商店买过的紫卡；
##     僵尸 = `ZombieDef.starting_level` + 是否击败过（`PlayerProfile.defeated_zombies`），
##     雪人按 `CanSpawnYetis()` 决定「剪影 / 完整」。
##
## 坐标照 C++：
##   · 底图整屏；植物格 8 列 × 52、78 行距，起点 `(26,92)`；模仿者贴图 `(20,23)` 34x43；
##   · 僵尸格 5 列 × 85、80 行距，起点 `(22,86)`；僵王单独 `(192,486)`；
##   · 植物页：地面 `(521,107)`、卡片 `(459,86)`、名字 `(617,288)`、描述 `(485,309,258,230)`、
##     花费 `(485,520)`、冷却 `(600,520)`；植物本体 `(578,140)` + 按类型微调；
##   · 僵尸页：地面 `(518,110)`、卡片 `(455,78)`、名字 `(613,362)`、
##     描述框 `(484,377,258,170)`、僵尸本体 `(559,175)` + 绘制偏移；裁剪窗 `(517,124,197,187)`；
##   · 关闭 `(676,567)` 89x26、索引 `(32,567)` 164x26、「查看植物」`(130,345)` 156x42、
##     「查看僵尸」`(487,345)` 210x48。
##
## 与原版的差异：
##   · 卡面 / 僵尸缩略图是**活的动画**（R2GA 场景），原版是 `ReanimatorCache` 的静态缓存图；
##     缩略图仍按原版逐类型偏移，蹦极按实际包围盒落在窗口里（见 `_fit_thumbnail`）；
##   · 僵尸描述框用 `ScrollContainer` 做滚动（原版是自绘 Scrollbar），页内滚轮行为一致；
##   · 僵尸参数表（韧性 / 速度 / 特性 / 弱点）画在描述上方，文案来自 `../Dream` 的图鉴数据；
##   · 雪橇小队只补 4 名乘客的静态跳姿，原版那套 `IMAGE_ZOMBIE_BOBSLED_INSIDE` 叠图未移植。

const START_MENU_SCENE := "res://src/menus/start_menu/start_menu.tscn"

const INDEX_BACK := "res://pak/images/Almanac_IndexBack.jpg"
const PLANT_BACK := "res://pak/images/Almanac_PlantBack.jpg"
const ZOMBIE_BACK := "res://pak/images/Almanac_ZombieBack.jpg"
const ZOMBIE_WINDOW := "res://pak/images/Almanac_ZombieWindow.png"
const ZOMBIE_WINDOW2 := "res://pak/images/Almanac_ZombieWindow2.png"
const ZOMBIE_BLANK := "res://pak/images/Almanac_ZombieBlank.png"
const IMITATER_IMAGE := "res://pak/images/Almanac_Imitater.png"
const SEED_PACKET_SCENE := "res://src/battle/card/seed_packet_ui.tscn"

const GROUND_DAY := "res://pak/images/Almanac_GroundDay.jpg"
const GROUND_NIGHT := "res://pak/images/Almanac_GroundNight.jpg"
const GROUND_POOL := "res://pak/images/Almanac_GroundPool.jpg"
const GROUND_NIGHT_POOL := "res://pak/images/Almanac_GroundNightPool.jpg"
const GROUND_ROOF := "res://pak/images/Almanac_GroundRoof.jpg"
const GROUND_ICE := "res://pak/images/Almanac_GroundIce.jpg"

const SFX_TAP := "res://pak/sounds/tap.ogg"
const SFX_GRAVEBUTTON := "res://pak/sounds/gravebutton.ogg"
const SFX_BLEEP := "res://pak/sounds/bleep.ogg"

const PAGE_INDEX := 0
const PAGE_PLANTS := 1
const PAGE_ZOMBIES := 2

## 原版 `NUM_ALMANAC_SEEDS`（0~48，模仿者收尾；花园幼苗 / 保龄球坚果不进图鉴）
const SEED_COUNT := 49
## 普通种子数（0~39）；40~48 是商店紫卡，按 `PlayerProfile.upgrade_plants` 判
const NORMAL_SEED_COUNT := 40
const SEED_IMITATER_INDEX := 48

## 原版 `SeedType` 顺序 = `PlantData.PLANTS` 前 49 条的登记顺序（图鉴格子按这条排）
const ALMANAC_SEEDS: Array[StringName] = [
	&"pvz:peashooter", &"pvz:sunflower", &"pvz:cherry_bomb", &"pvz:wall_nut",
	&"pvz:potato_mine", &"pvz:snow_pea", &"pvz:chomper", &"pvz:repeater",
	&"pvz:puff_shroom", &"pvz:sun_shroom", &"pvz:fume_shroom", &"pvz:grave_buster",
	&"pvz:hypno_shroom", &"pvz:scaredy_shroom", &"pvz:ice_shroom", &"pvz:doom_shroom",
	&"pvz:lily_pad", &"pvz:squash", &"pvz:threepeater", &"pvz:tangle_kelp",
	&"pvz:jalapeno", &"pvz:spikeweed", &"pvz:torchwood", &"pvz:tall_nut",
	&"pvz:sea_shroom", &"pvz:plantern", &"pvz:cactus", &"pvz:blover",
	&"pvz:split_pea", &"pvz:starfruit", &"pvz:pumpkin", &"pvz:magnet_shroom",
	&"pvz:cabbage_pult", &"pvz:flower_pot", &"pvz:kernel_pult", &"pvz:coffee_bean",
	&"pvz:garlic", &"pvz:umbrella_leaf", &"pvz:marigold", &"pvz:melon_pult",
	&"pvz:gatling_pea", &"pvz:twin_sunflower", &"pvz:gloom_shroom", &"pvz:cattail",
	&"pvz:winter_melon", &"pvz:gold_magnet", &"pvz:spike_rock", &"pvz:cob_cannon",
	&"pvz:imitater",
]

## 原版 `ZombieType` 顺序（0~25）；`ZombieData` 的登记顺序在路障 / 撑杆跳之后与它不同，
## 所以图鉴格子必须按这张表排，不能按注册顺序。
const ALMANAC_ZOMBIES: Array[StringName] = [
	&"pvz:normal", &"pvz:flag", &"pvz:cone", &"pvz:pole_vaulter", &"pvz:bucket",
	&"pvz:newspaper", &"pvz:screen_door", &"pvz:football", &"pvz:dancer",
	&"pvz:backup_dancer", &"pvz:ducky_tube", &"pvz:snorkel", &"pvz:zomboni",
	&"pvz:bobsled", &"pvz:dolphin_rider", &"pvz:jack_in_the_box", &"pvz:balloon",
	&"pvz:digger", &"pvz:pogo", &"pvz:yeti", &"pvz:bungee", &"pvz:ladder",
	&"pvz:catapult", &"pvz:gargantuar", &"pvz:imp", &"pvz:boss",
]

const ZOMBIE_BOSS := &"pvz:boss"
const ZOMBIE_YETI := &"pvz:yeti"
const ZOMBIE_BOBSLED := &"pvz:bobsled"
const ZOMBIE_ZOMBONI := &"pvz:zomboni"
const ZOMBIE_BUNGEE := &"pvz:bungee"
const ZOMBIE_CATAPULT := &"pvz:catapult"
const ZOMBIE_IMITATER := &"pvz:imitater"

## 只能靠别的僵尸带出来的类型（原版 `Board::IsZombieTypeSpawnedOnly()`）
const SPAWN_ONLY: Array[StringName] = [&"pvz:backup_dancer", &"pvz:bobsled", &"pvz:imp"]

## 植物页地面：水生三株走泳池、海蘑菇走夜泳池；蘑菇 / 墓碑吞噬者 / 路灯花走夜晚；花盆走屋顶
const POOL_PLANTS: Array[StringName] = [&"pvz:lily_pad", &"pvz:tangle_kelp", &"pvz:cattail"]
const NIGHT_PLANTS: Array[StringName] = [
	&"pvz:puff_shroom", &"pvz:sun_shroom", &"pvz:fume_shroom", &"pvz:hypno_shroom",
	&"pvz:scaredy_shroom", &"pvz:ice_shroom", &"pvz:doom_shroom", &"pvz:gloom_shroom",
	&"pvz:magnet_shroom", &"pvz:grave_buster", &"pvz:plantern",
]

## 植物本体在植物页的落点（原版 `ALMANAC_PLANT_POSITION_X/Y` + `SetupPlant()` 的微调）
const PLANT_POSITION := Vector2(578.0, 140.0)
const PLANT_POSITION_OFFSETS := {
	&"pvz:tall_nut": Vector2(0.0, 18.0),
	&"pvz:cob_cannon": Vector2(-40.0, 0.0),
	&"pvz:flower_pot": Vector2(0.0, -20.0),
	&"pvz:coffee_bean": Vector2(0.0, 20.0),
	&"pvz:grave_buster": Vector2(0.0, 55.0),
}

## 僵尸本体落点（原版 `ALMANAC_ZOMBIE_POSITION_X/Y`）
const ZOMBIE_POSITION := Vector2(559.0, 175.0)
## 僵尸页裁剪窗（原版 `g->SetClipRect(-42, -51, 197, 187)`，相对本体落点）
const ZOMBIE_CLIP_OFFSET := Vector2(-42.0, -51.0)
const ZOMBIE_CLIP_SIZE := Vector2(197.0, 187.0)

## 原版 `Zombie::GetDrawPos()` 的 `mImageOffsetX/Y`（画的时候整体挪，不影响逻辑坐标）。
## `ZombieDef.DRAW_OFFSETS` 只收了战斗用得到的那几条，图鉴这里按原版补全。
const ZOMBIE_IMAGE_OFFSETS := {
	&"pvz:football": Vector2(0.0, -16.0),
	&"pvz:yeti": Vector2(0.0, -20.0),
	&"pvz:catapult": Vector2(-25.0, -18.0),
	&"pvz:pogo": Vector2(0.0, 16.0),
	&"pvz:balloon": Vector2(0.0, 17.0),
	&"pvz:pole_vaulter": Vector2(-6.0, -11.0),
	&"pvz:zomboni": Vector2(68.0, -23.0),
	&"pvz:gargantuar": Vector2(0.0, -8.0),
	&"pvz:bobsled": Vector2(0.0, -12.0),
}
## 僵尸页 `DrawZombies()` 在本体上再加的展示偏移（只影响这一页）
const ZOMBIE_DETAIL_OFFSETS := {
	&"pvz:zomboni": Vector2(-30.0, 5.0),
	&"pvz:gargantuar": Vector2(0.0, 40.0),
	&"pvz:football": Vector2(-10.0, 0.0),
	&"pvz:balloon": Vector2(0.0, -20.0),
	&"pvz:bungee": Vector2(15.0, 0.0),
	&"pvz:catapult": Vector2(-10.0, 0.0),
	&"pvz:boss": Vector2(-540.0, -175.0),
}

## 缩略图逐类型偏移（原版 `DrawZombies()` 的 `TranslateF` 表；坐标是缓存图的落点补偿）
const ZOMBIE_THUMB_OFFSETS := {
	&"pvz:pole_vaulter": Vector2(-24.25, -3.0),
	&"pvz:flag": Vector2(2.0, 10.0),
	&"pvz:cone": Vector2(0.0, 12.0),
	&"pvz:bucket": Vector2(0.0, 9.0),
	&"pvz:football": Vector2(-15.0, -1.0),
	&"pvz:zomboni": Vector2(-25.0, 3.0),
	&"pvz:dolphin_rider": Vector2(-2.0, -10.0),
	&"pvz:pogo": Vector2(0.0, -3.0),
	&"pvz:gargantuar": Vector2(15.0, 17.0),
	&"pvz:imp": Vector2(-8.0, -7.0),
	&"pvz:bungee": Vector2(-4.0, 3.0),
	&"pvz:backup_dancer": Vector2(-2.0, 5.0),
	&"pvz:snorkel": Vector2(-10.0, 0.0),
	&"pvz:yeti": Vector2(0.0, 4.0),
	&"pvz:catapult": Vector2(-24.0, -1.0),
	&"pvz:bobsled": Vector2(0.0, -8.0),
	&"pvz:ladder": Vector2(0.0, -3.0),
}

const SEED_GRID_ORIGIN := Vector2(26.0, 92.0)
const SEED_GRID_STEP := Vector2(52.0, 78.0)
const IMITATER_POSITION := Vector2(20.0, 23.0)
const ZOMBIE_GRID_ORIGIN := Vector2(22.0, 86.0)
const ZOMBIE_GRID_STEP := Vector2(85.0, 80.0)
const ZOMBIE_BOSS_POSITION := Vector2(192.0, 486.0)

## 僵尸缩略图：缓存图把 reanim 原点画在 (40,40)、再整体 ×0.5 → 落点补偿 (20,20)
const THUMB_CACHE_ORIGIN := Vector2(20.0, 20.0)
const THUMB_SCALE := 0.5

@onready var _stage: Control = $Stage
@onready var _back: TextureRect = $Stage/Back
@onready var _title: Label = $Stage/Title
@onready var _index_layer: Control = $Stage/IndexLayer
@onready var _plant_spot: Control = $Stage/IndexLayer/PlantSpot
@onready var _index_zombie_spot: Control = $Stage/IndexLayer/ZombieSpot
@onready var _plant_tab: BaseButton = $Stage/IndexLayer/PlantButton
@onready var _zombie_tab: BaseButton = $Stage/IndexLayer/ZombieButton
@onready var _plant_layer: Control = $Stage/PlantLayer
@onready var _plant_grid: Control = $Stage/PlantLayer/Grid
@onready var _flash: TextureRect = $Stage/PlantLayer/Flash
@onready var _plant_ground: TextureRect = $Stage/PlantLayer/Ground
@onready var _plant_character: Control = $Stage/PlantLayer/Character
@onready var _plant_name: Label = $Stage/PlantLayer/Name
@onready var _plant_desc: Label = $Stage/PlantLayer/DescScroll/Desc
@onready var _plant_desc_scroll: ScrollContainer = $Stage/PlantLayer/DescScroll
@onready var _plant_cost: Label = $Stage/PlantLayer/Cost
@onready var _plant_recharge: Label = $Stage/PlantLayer/Recharge
@onready var _zombie_layer: Control = $Stage/ZombieLayer
@onready var _zombie_grid: Control = $Stage/ZombieLayer/Grid
@onready var _zombie_ground: TextureRect = $Stage/ZombieLayer/Ground
@onready var _zombie_clip: Control = $Stage/ZombieLayer/CharacterClip
@onready var _zombie_name: Label = $Stage/ZombieLayer/Name
@onready var _zombie_header: Label = $Stage/ZombieLayer/Header
@onready var _zombie_body: Label = $Stage/ZombieLayer/BodyScroll/Body
@onready var _zombie_body_scroll: ScrollContainer = $Stage/ZombieLayer/BodyScroll
@onready var _close_button: TextureButton = $Stage/CloseButton
@onready var _index_button: TextureButton = $Stage/IndexButton

## 是否在看僵尸页（兼容旧的 `_zombie_page` 口径）
var _page := PAGE_INDEX
## 当前选中的种子下标 / 僵尸下标（都是 `ALMANAC_*` 表的下标）
var _selected_seed := 0
var _selected_zombie := 0
## 鼠标悬停的格子（-1 = 没悬停）
var _hover_seed := -1
var _hover_zombie := -1
## 植物 / 僵尸格子是否已建（这两页的动画实例多，只在第一次进页时建）
var _plant_grid_built := false
var _zombie_grid_built := false
## 下标 → 格子节点 / 可点区域（悬停高亮与命中测试用）
var _seed_rects: Dictionary = {}
var _zombie_cells: Dictionary = {}
## 正在展示的植物 / 僵尸（切页 / 换条目时释放）
var _plant_animator: Node = null
var _zombie_animator: Node = null
var _followers: Array[Node] = []

## 覆盖层模式：由战斗暂停菜单实例化时置 true，关闭只销毁自己、不切场景
## （原版图鉴是模态子对话框，关掉回到暂停菜单；独立进图鉴才回主菜单）
var overlay_mode := false


## 由宿主在 `add_child()` 前调用（战斗暂停菜单里的「查看图鉴」）
func set_overlay_mode(value: bool) -> void:
	overlay_mode = value


func _ready() -> void:
	_close_button.pressed.connect(_on_close_pressed)
	_index_button.pressed.connect(_on_index_pressed)
	_plant_tab.pressed.connect(_on_plant_tab_pressed)
	_zombie_tab.pressed.connect(_on_zombie_tab_pressed)
	for button: BaseButton in [_close_button, _index_button, _plant_tab, _zombie_tab]:
		button.mouse_entered.connect(_play_sfx.bind(SFX_BLEEP))
	_build_index_previews()
	_show_page(PAGE_INDEX)
	var profile := UserManager.get_current_profile()
	Log.info("图鉴：打开（等级 %d，已击败僵尸 %d 种）" % [
		profile.level if profile != null else 0,
		profile.defeated_zombies.size() if profile != null else 0,
	])


## 每帧做格子悬停：原版 `SeedHitTest()` / `ZombieHitTest()` 每帧算一次
func _process(_delta: float) -> void:
	var mouse := _stage.get_local_mouse_position()
	if _page == PAGE_PLANTS:
		_update_seed_hover(_seed_hit_test(mouse))
	elif _page == PAGE_ZOMBIES:
		_update_zombie_hover(_zombie_hit_test(mouse))
	elif _hover_seed != -1 or _hover_zombie != -1:
		_update_seed_hover(-1)
		_update_zombie_hover(-1)


## 覆盖层模式下 `Esc` 也能收起来（回到下面的暂停菜单）
func _unhandled_input(event: InputEvent) -> void:
	if overlay_mode and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_on_close_pressed()


#region 页面切换
func _show_page(page: int) -> void:
	_page = page
	var zombie_page := page == PAGE_ZOMBIES
	var index_page := page == PAGE_INDEX
	_back.texture = AssetRegistry.get_texture(
		INDEX_BACK if index_page else ZOMBIE_BACK if zombie_page else PLANT_BACK)
	_title.text = "图鉴索引" if index_page else "僵尸图鉴" if zombie_page else "植物图鉴"
	_title.add_theme_color_override("font_color",
		Color(0.86, 0.86, 0.86) if index_page else Color(0.0, 0.77, 0.0) if zombie_page
		else Color(0.84, 0.62, 0.17))
	_title.add_theme_font_size_override("font_size", 26 if index_page else 24 if zombie_page else 22)
	_title.position.y = 28.0 if index_page else 26.0 if zombie_page else 26.0
	_set_layer_active(_index_layer, index_page)
	_set_layer_active(_plant_layer, not index_page and not zombie_page)
	_set_layer_active(_zombie_layer, zombie_page)
	_index_button.visible = not index_page
	_plant_tab.visible = index_page
	_zombie_tab.visible = index_page
	_flash.visible = false
	_hover_seed = -1
	_hover_zombie = -1
	if index_page:
		_clear_characters()
		return
	if zombie_page:
		_build_zombie_grid()
		_refresh_zombie_detail()
		return
	_build_plant_grid()
	_refresh_plant_detail()


func _set_layer_active(layer: Control, active: bool) -> void:
	layer.visible = active
	layer.process_mode = Node.PROCESS_MODE_INHERIT if active else Node.PROCESS_MODE_DISABLED


func _on_plant_tab_pressed() -> void:
	_play_sfx(SFX_TAP)
	_show_page(PAGE_PLANTS)


func _on_zombie_tab_pressed() -> void:
	_play_sfx(SFX_GRAVEBUTTON)
	_show_page(PAGE_ZOMBIES)


func _on_index_pressed() -> void:
	_play_sfx(SFX_TAP)
	_show_page(PAGE_INDEX)


func _on_close_pressed() -> void:
	_play_sfx(SFX_GRAVEBUTTON)
	if overlay_mode:
		queue_free()
		return
	GlobalUtils.change_scene(START_MENU_SCENE)


func _play_sfx(path: String) -> void:
	SoundManager.play_sfx_with_pool(AssetRegistry.get_audio(path))
#endregion


#region 索引页
## 索引页的向日葵 + 普通僵尸（原版 `SetPage(ALMANAC_PAGE_INDEX)` 里临时建的那两只）
func _build_index_previews() -> void:
	var plant := PlantRegistry.create_animator(ModLoader.registries, &"pvz:sunflower")
	if plant != null:
		_plant_spot.add_child(plant)
		plant.position = Vector2(167.0, 255.0)
		plant.play_idle()
	var zombie := ZombieRegistry.create_animator(ModLoader.registries, &"pvz:normal")
	if zombie != null:
		_index_zombie_spot.add_child(zombie)
		zombie.position = Vector2(535.0, 215.0)
		zombie.play_idle()
#endregion


#region 植物页
## 按原版种子顺序摆卡：进关卡能拿到的普通卡 + 商店买过的 9 张紫卡
func _build_plant_grid() -> void:
	if _plant_grid_built:
		return
	_plant_grid_built = true
	var profile := UserManager.get_current_profile()
	var unlocked := _unlocked_plant_count(profile)
	for index in ALMANAC_SEEDS.size():
		var plant_id: StringName = ALMANAC_SEEDS[index]
		if not _is_seed_available(index, plant_id, unlocked, profile):
			continue
		if plant_id == ZOMBIE_IMITATER:
			_build_imitater_cell(index)
			continue
		var card := CardRegistry.find(ModLoader.registries, plant_id)
		var packet := AssetRegistry.instantiate(SEED_PACKET_SCENE) as SeedPacketWidget
		if packet == null or card == null:
			Log.warn("图鉴：%s 的卡片 / 场景建不起来，跳过这一格" % String(plant_id))
			continue
		_plant_grid.add_child(packet)
		packet.position = _seed_position(index)
		packet.setup(-1, card)
		packet.set_chooser_mode()
		packet.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		packet.clicked.connect(func(_slot: int) -> void: _select_seed(index))
		_seed_rects[index] = Rect2(packet.position, SeedPacketWidget.CARD_SIZE)


## 模仿者格子：原版画 `Almanac_Imitater`（34x43），不是一张卡片
func _build_imitater_cell(index: int) -> void:
	var icon := TextureRect.new()
	icon.texture = AssetRegistry.get_texture(IMITATER_IMAGE)
	icon.position = IMITATER_POSITION
	icon.size = Vector2(34.0, 43.0)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_plant_grid.add_child(icon)
	var button := Button.new()
	button.flat = true
	button.focus_mode = Control.FOCUS_NONE
	button.position = IMITATER_POSITION
	button.size = Vector2(34.0, 46.0)
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.pressed.connect(func() -> void: _select_seed(index))
	_plant_grid.add_child(button)
	_seed_rects[index] = Rect2(IMITATER_POSITION, Vector2(34.0, 46.0))


## 种子格落点：原版 `GetSeedPosition()`（模仿者单独摆在左上角）
func _seed_position(index: int) -> Vector2:
	if index == SEED_IMITATER_INDEX:
		return IMITATER_POSITION
	return SEED_GRID_ORIGIN + Vector2(
		float(index % 8) * SEED_GRID_STEP.x, float(index / 8) * SEED_GRID_STEP.y)


func _select_seed(index: int) -> void:
	if index == _selected_seed and _page == PAGE_PLANTS:
		return
	_selected_seed = index
	_play_sfx(SFX_TAP)
	_refresh_plant_detail()


func _refresh_plant_detail() -> void:
	var plant_id: StringName = ALMANAC_SEEDS[_selected_seed]
	var def := PlantRegistry.find(ModLoader.registries, plant_id)
	var card := CardRegistry.find(ModLoader.registries, plant_id)
	_clear_characters()
	_plant_ground.texture = AssetRegistry.get_texture(_plant_ground_path(plant_id))
	if def != null:
		var animator := PlantRegistry.create_animator(ModLoader.registries, plant_id)
		if animator != null:
			_plant_character.add_child(animator)
			animator.position = PLANT_POSITION + PLANT_POSITION_OFFSETS.get(plant_id, Vector2.ZERO)
			animator.play_idle()
			_plant_animator = animator
		_plant_name.text = def.display_name
	var entry := AlmanacText.plant_entry(plant_id)
	var parts: Array[String] = []
	for key: String in ["desc", "flavor"]:
		var text := str(entry.get(key, ""))
		if not text.is_empty():
			parts.append(text)
	_plant_desc.text = "\n\n".join(parts)
	_plant_desc_scroll.scroll_vertical = 0
	## 模仿者没有花费 / 冷却（原版这两项对 SEED_IMITATER 不画）；拿不到卡片时也不画
	var shows_stats := plant_id != ZOMBIE_IMITATER and card != null
	_plant_cost.visible = shows_stats
	_plant_recharge.visible = shows_stats
	if shows_stats and card != null:
		_plant_cost.text = "阳光：%d" % card.sun_cost
		_plant_recharge.text = "冷却：%s" % _recharge_text(card.refresh_seconds)


## 这一株的地面底图：原版 `DrawPlants()` 的分支
func _plant_ground_path(plant_id: StringName) -> String:
	if plant_id == &"pvz:sea_shroom":
		return GROUND_NIGHT_POOL
	if POOL_PLANTS.has(plant_id):
		return GROUND_POOL
	if NIGHT_PLANTS.has(plant_id):
		return GROUND_NIGHT
	if plant_id == &"pvz:flower_pot":
		return GROUND_ROOF
	return GROUND_DAY


## 冷却文案：原版 `mRefreshTime == 750 / 3000 / 其它`（本作存的是秒）
func _recharge_text(refresh_seconds: float) -> String:
	var ticks := roundi(refresh_seconds * 100.0)
	if ticks <= 750:
		return "快"
	if ticks <= 3000:
		return "慢"
	return "很慢"


## 已解锁的普通植物数（原版 `GetSeedsAvailable()`）：通关冒险 / 创造模式直接全开
func _unlocked_plant_count(profile: PlayerProfile) -> int:
	if profile == null:
		return SEED_COUNT
	if profile.creator_mode or profile.finished_adventure > 0:
		return SEED_COUNT
	return PlayerProfile.plant_count_for_level(profile.level, SEED_COUNT)


## 某张种子包是否在图鉴里出现：普通卡看关卡进度，紫卡看商店购买记录
func _is_seed_available(index: int, plant_id: StringName,
		unlocked: int, profile: PlayerProfile) -> bool:
	if index >= NORMAL_SEED_COUNT:
		return profile != null and profile.owns_upgrade_plant(plant_id)
	return index < unlocked


func _seed_hit_test(mouse: Vector2) -> int:
	if not _plant_layer.visible:
		return -1
	for index: int in _seed_rects:
		if (_seed_rects[index] as Rect2).has_point(mouse):
			return index
	return -1


func _update_seed_hover(index: int) -> void:
	if index == _hover_seed:
		return
	_hover_seed = index
	if index < 0 or index == SEED_IMITATER_INDEX:
		_flash.visible = false
		return
	_flash.position = _seed_position(index)
	_flash.visible = true
#endregion


#region 僵尸页
## 按原版 enum 顺序摆 26 个窗口；没解锁的格子画空白图，不可点
func _build_zombie_grid() -> void:
	if _zombie_grid_built:
		return
	_zombie_grid_built = true
	var profile := UserManager.get_current_profile()
	for index in ALMANAC_ZOMBIES.size():
		var zombie_id: StringName = ALMANAC_ZOMBIES[index]
		var cell := _create_zombie_cell(index, zombie_id, profile)
		if cell != null:
			_zombie_cells[index] = cell


## 建一个窗口格并**立刻挂进栅格**（缩略图要对齐裁切窗，得先在树里才有全局变换）
func _create_zombie_cell(index: int, zombie_id: StringName,
		profile: PlayerProfile) -> Control:
	var position := _zombie_position(index)
	var cell := Control.new()
	cell.name = "Zombie_%s" % String(zombie_id).get_slice(":", 1)
	cell.position = position
	cell.size = Vector2(76.0, 76.0)
	cell.clip_contents = true
	cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_zombie_grid.add_child(cell)
	var window := TextureRect.new()
	window.size = Vector2(76.0, 76.0)
	window.mouse_filter = Control.MOUSE_FILTER_IGNORE
	window.texture = AssetRegistry.get_texture(ZOMBIE_WINDOW)
	cell.add_child(window)
	var shown := _zombie_is_shown(zombie_id, profile)
	if not shown:
		window.texture = AssetRegistry.get_texture(ZOMBIE_BLANK)
		return cell
	var clip := Control.new()
	clip.position = Vector2(2.0, 2.0)
	clip.size = Vector2(72.0, 72.0)
	clip.clip_contents = true
	clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cell.add_child(clip)
	var def := ZombieRegistry.find(ModLoader.registries, zombie_id)
	var animator := ZombieRegistry.create_animator(ModLoader.registries, zombie_id)
	if animator != null:
		clip.add_child(animator)
		animator.scale = Vector2(THUMB_SCALE, THUMB_SCALE)
		animator.position = _thumb_position(zombie_id)
		_play_static(animator, def)
		if _zombie_is_silhouette(zombie_id, profile):
			animator.set_body_tint(Color(0.0, 0.0, 0.0, 0.157))
		## 蹦极 / 僵王的缓存落点和本体原点对不上，按实际包围盒落进窗口
		_fit_thumbnail(animator, clip)
	var overlay := TextureRect.new()
	overlay.size = Vector2(76.0, 76.0)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.texture = AssetRegistry.get_texture(ZOMBIE_WINDOW2)
	cell.add_child(overlay)
	var blog := TextureRect.new()
	blog.name = "Glow"
	blog.size = Vector2(76.0, 76.0)
	blog.mouse_filter = Control.MOUSE_FILTER_IGNORE
	blog.texture = AssetRegistry.get_texture(ZOMBIE_WINDOW)
	var material := CanvasItemMaterial.new()
	material.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	blog.material = material
	blog.modulate = Color(1.0, 1.0, 1.0, 48.0 / 255.0)
	blog.visible = false
	cell.add_child(blog)
	var button := Button.new()
	button.flat = true
	button.focus_mode = Control.FOCUS_NONE
	button.size = Vector2(76.0, 76.0)
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.pressed.connect(func() -> void: _select_zombie(index))
	cell.add_child(button)
	return cell


## 缩略图落点：原版缓存图 `(aPosX + 1, aPosY - 6)` + 缓存原点补偿 `(20,20)` + 逐类型偏移
func _thumb_position(zombie_id: StringName) -> Vector2:
	## 相对格子裁切区（裁切区在格子内偏移 (2,2)）
	var base := Vector2(1.0, -6.0) + THUMB_CACHE_ORIGIN - Vector2(2.0, 2.0)
	return base + ZOMBIE_THUMB_OFFSETS.get(zombie_id, Vector2.ZERO)


## 用实际包围盒把整只推进裁切窗（只给落点对不上的类型用：蹦极 / 僵王）
func _fit_thumbnail(animator: Node2D, clip: Control) -> void:
	var def := animator.get("definition") as ZombieDef
	if def == null:
		return
	if def.id != ZOMBIE_BUNGEE and def.id != ZOMBIE_BOSS:
		return
	var bounds := _bounds_in(clip, animator)
	if bounds.size.x <= 0.0 or bounds.size.y <= 0.0:
		return
	var center := bounds.get_center()
	var boss := def.id == ZOMBIE_BOSS
	if boss:
		## 僵王是巨型机体，76x76 里按比例缩进整只（原版是硬裁一块，认不出是谁）
		_fit_box(animator, clip, 4.0)
		return
	var offset := Vector2(clip.size.x * 0.5 - center.x, 0.0)
	offset.y = clip.size.y - 4.0 - bounds.end.y
	animator.position += offset


## 整只按比例缩进目标框并居中（给窗口塞不下的大体型用）
func _fit_box(animator: Node2D, clip: Control, pad: float) -> void:
	var local := _bounds_in(animator, animator)
	if local.size.x <= 0.0 or local.size.y <= 0.0:
		return
	var scale := minf(
		(clip.size.x - pad * 2.0) / local.size.x,
		(clip.size.y - pad * 2.0) / local.size.y)
	animator.scale = Vector2(scale, scale)
	animator.position = clip.size * 0.5 - local.get_center() * scale


func _select_zombie(index: int) -> void:
	if index == _selected_zombie and _page == PAGE_ZOMBIES:
		return
	_selected_zombie = index
	_play_sfx(SFX_TAP)
	_refresh_zombie_detail()


func _refresh_zombie_detail() -> void:
	var zombie_id: StringName = ALMANAC_ZOMBIES[_selected_zombie]
	var def := ZombieRegistry.find(ModLoader.registries, zombie_id)
	var profile := UserManager.get_current_profile()
	var silhouette := _zombie_is_silhouette(zombie_id, profile)
	_clear_characters()
	_zombie_ground.texture = AssetRegistry.get_texture(
		GROUND_ICE if zombie_id == ZOMBIE_ZOMBONI or zombie_id == ZOMBIE_BOBSLED else GROUND_DAY)
	_zombie_name.text = "???" if silhouette else (def.display_name if def != null else "")
	var animator := ZombieRegistry.create_animator(ModLoader.registries, zombie_id)
	if animator != null:
		## 雪橇小队：4 名乘客先加（压在车体下面），原版位置 mPosX + 50 + 50 * i
		if zombie_id == ZOMBIE_BOBSLED and def != null:
			_add_bobsled_followers(def)
		_zombie_clip.add_child(animator)
		animator.position = _zombie_detail_position(zombie_id)
		_play_zombie_detail(animator, def)
		if silhouette:
			animator.set_body_tint(Color(0.0, 0.0, 0.0, 0.157))
		_zombie_animator = animator
		if zombie_id == ZOMBIE_BUNGEE or zombie_id == ZOMBIE_BOSS:
			_fit_detail(animator)
	_refresh_zombie_text(zombie_id, def, profile, silhouette)


## 本体落点：`(559,175)` 换到裁切窗 `(517,124)` 的局部坐标 = `(42,51)`，
## 再加 `GetDrawPos()` 偏移与本页展示偏移
func _zombie_detail_position(zombie_id: StringName) -> Vector2:
	return -ZOMBIE_CLIP_OFFSET \
		+ ZOMBIE_IMAGE_OFFSETS.get(zombie_id, Vector2.ZERO) \
		+ ZOMBIE_DETAIL_OFFSETS.get(zombie_id, Vector2.ZERO)


## 蹦极：本体原点在吊索上，按包围盒把身体落到窗口底部；僵王：巨体只居中
func _fit_detail(animator: Node2D) -> void:
	var bounds := _bounds_in(_zombie_clip, animator)
	if bounds.size.x <= 0.0 or bounds.size.y <= 0.0:
		return
	var def := animator.get("definition") as ZombieDef
	var center := bounds.get_center()
	var offset := Vector2(_zombie_clip.size.x * 0.5 - center.x, 0.0)
	if def != null and def.id == ZOMBIE_BOSS:
		_fit_box(animator, _zombie_clip, 6.0)
		return
	offset.y = _zombie_clip.size.y - 8.0 - bounds.end.y
	animator.position += offset


func _add_bobsled_followers(def: ZombieDef) -> void:
	var jump := StringName(def.reanim_name + "_jump")
	for i in 4:
		var follower := ZombieRegistry.create_animator(ModLoader.registries, ZOMBIE_BOBSLED)
		if follower == null:
			continue
		_zombie_clip.add_child(follower)
		follower.position = -ZOMBIE_CLIP_OFFSET + Vector2(50.0 + 50.0 * float(i), 0.0) \
			+ ZOMBIE_IMAGE_OFFSETS.get(ZOMBIE_BOBSLED, Vector2.ZERO)
		follower.play(jump, false, 20.0 / 12.0, 1.0)
		_followers.append(follower)


func _refresh_zombie_text(zombie_id: StringName, def: ZombieDef,
		profile: PlayerProfile, silhouette: bool) -> void:
	var described := _zombie_has_description(zombie_id, profile)
	_zombie_header.visible = false
	_zombie_header.text = ""
	_zombie_body.text = ""
	var header_height := 0
	if described:
		var entry := AlmanacText.zombie_entry(zombie_id)
		var lines: PackedStringArray = PackedStringArray()
		for pair: Variant in entry.get("params", []):
			if pair is Array and (pair as Array).size() >= 2:
				lines.append("%s：%s" % [str(pair[0]), str(pair[1])])
		_zombie_header.text = "\n".join(lines)
		_zombie_header.visible = not _zombie_header.text.is_empty()
		var parts: Array[String] = []
		var desc := str(entry.get("desc", ""))
		if not desc.is_empty() and desc.trim_suffix("。") != (def.display_name if def != null else ""):
			parts.append(desc)
		var flavor := str(entry.get("flavor", ""))
		if not flavor.is_empty():
			parts.append(flavor)
		_zombie_body.text = "\n\n".join(parts)
		if _zombie_header.visible:
			var font := _zombie_header.get_theme_font(&"font")
			var measured := font.get_multiline_string_size(
				_zombie_header.text, HORIZONTAL_ALIGNMENT_LEFT, 258.0, 13)
			header_height = ceili(measured.y) + 4
	else:
		_zombie_body.text = "尚未遇到这种僵尸。"
		if silhouette:
			_zombie_body.text = "你还没有遇到这种僵尸。"
	_zombie_header.position = Vector2(484.0, 377.0)
	_zombie_header.size = Vector2(258.0, float(header_height))
	var body_top := 377.0 + float(header_height) + (6.0 if header_height > 0 else 0.0)
	_zombie_body_scroll.position = Vector2(484.0, body_top)
	_zombie_body_scroll.size = Vector2(250.0, 547.0 - body_top)
	_zombie_body_scroll.scroll_vertical = 0


func _zombie_position(index: int) -> Vector2:
	if ALMANAC_ZOMBIES[index] == ZOMBIE_BOSS:
		return ZOMBIE_BOSS_POSITION
	return ZOMBIE_GRID_ORIGIN + Vector2(
		float(index % 5) * ZOMBIE_GRID_STEP.x, float(index / 5) * ZOMBIE_GRID_STEP.y)


func _zombie_hit_test(mouse: Vector2) -> int:
	if not _zombie_layer.visible:
		return -1
	for index: int in _zombie_cells:
		var cell := _zombie_cells[index] as Control
		if cell != null and Rect2(cell.position, cell.size).has_point(mouse):
			return index
	return -1


func _update_zombie_hover(index: int) -> void:
	if index == _hover_zombie:
		return
	if _hover_zombie >= 0 and _zombie_cells.has(_hover_zombie):
		var old := _zombie_cells[_hover_zombie] as Control
		var glow := old.get_node_or_null(^"Glow") as TextureRect
		if glow != null:
			glow.visible = false
	_hover_zombie = index
	if index >= 0 and _zombie_cells.has(index):
		var cell := _zombie_cells[index] as Control
		var glow := cell.get_node_or_null(^"Glow") as TextureRect
		if glow != null:
			glow.visible = true
#endregion


#region 僵尸解锁口径（照 `AlmanacDialog::ZombieIsShown / ZombieHasDescription / ZombieHasSilhouette`）
## 原版 `LawnApp::CanSpawnYetis()`：通关一轮，且第二轮打到雪人关（或已经通关两轮）
func _can_spawn_yetis(profile: PlayerProfile) -> bool:
	if profile == null:
		return false
	return profile.finished_adventure >= 1 \
		and (profile.finished_adventure >= 2 or profile.level >= 40)


## 雪人「剪影」：还不能刷出来，但已经知道它存在（通关一周目 / 打到 2-10 之后）
func _zombie_is_silhouette(zombie_id: StringName, profile: PlayerProfile) -> bool:
	if zombie_id != ZOMBIE_YETI or profile == null or _can_spawn_yetis(profile):
		return false
	return profile.finished_adventure >= 1 or profile.level > 40


## 窗口里有没有这只僵尸（没解锁画空白格）
func _zombie_is_shown(zombie_id: StringName, profile: PlayerProfile) -> bool:
	if profile == null:
		return true
	if zombie_id == ZOMBIE_YETI:
		return _can_spawn_yetis(profile) or _zombie_is_silhouette(zombie_id, profile)
	if profile.creator_mode or profile.finished_adventure >= 1:
		return true
	var def := ZombieRegistry.find(ModLoader.registries, zombie_id)
	var start := def.starting_level if def != null else 0
	if start <= 0:
		return true
	return start <= profile.level \
		and (start != profile.level or not SPAWN_ONLY.has(zombie_id)
			or profile.has_defeated_zombie(zombie_id))


## 窗口里有没有描述文字（没遇到就只画「尚未遇到」）
func _zombie_has_description(zombie_id: StringName, profile: PlayerProfile) -> bool:
	if profile == null:
		return true
	var def := ZombieRegistry.find(ModLoader.registries, zombie_id)
	var start := def.starting_level if def != null else 0
	if zombie_id == ZOMBIE_YETI:
		if not _can_spawn_yetis(profile):
			return false
		if profile.finished_adventure >= 2:
			return true
	elif profile.creator_mode or profile.finished_adventure >= 1:
		return true
	if start <= 0:
		return true
	return start <= profile.level \
		and (start != profile.level or profile.has_defeated_zombie(zombie_id))
#endregion


#region 角色实例 / 动画
func _clear_characters() -> void:
	for node: Node in [_plant_animator, _zombie_animator]:
		if node != null and is_instance_valid(node):
			node.queue_free()
	for node: Node in _followers:
		if node != null and is_instance_valid(node):
			node.queue_free()
	_plant_animator = null
	_zombie_animator = null
	_followers.clear()


## 缩略图 / 卡面口径：定格在待机帧（原版缓存图就是静态帧）
func _play_static(animator: ZombieAnimator, def: ZombieDef) -> void:
	if def == null:
		return
	var anim_name := def.get_animation_name(ZombieDef.ROLE_IDLE)
	if anim_name == &"":
		anim_name = def.get_animation_name(ZombieDef.ROLE_WALK)
	if anim_name == &"":
		return
	animator.play_static(anim_name)


## 展示页动画：原版图鉴里的僵尸不在棋盘上，播 idle / idle2；三种只有专用动作的走覆盖表
func _play_zombie_detail(animator: ZombieAnimator, def: ZombieDef) -> void:
	if def == null:
		return
	match def.id:
		ZOMBIE_ZOMBONI:
			animator.play(StringName(def.reanim_name + "_drive"), true, 1.0)
		ZOMBIE_BUNGEE:
			animator.play(StringName(def.reanim_name + "_drop"), true, 2.0)
		ZOMBIE_CATAPULT:
			animator.play(StringName(def.reanim_name + "_idle"), true, 8.0 / 12.0)
		_:
			animator.play_idle()


## 节点在某坐标系下的实际画面包围盒（只算可见、有贴图的 `Sprite2D`）
func _bounds_in(space: CanvasItem, root: Node2D) -> Rect2:
	var result := Rect2()
	var first := true
	for child: Node in root.find_children("*", "Sprite2D", true, false):
		var sprite := child as Sprite2D
		if sprite == null or not sprite.visible or sprite.texture == null:
			continue
		var xf := space.get_global_transform().affine_inverse() * sprite.get_global_transform()
		var rect := _transformed_rect(xf, sprite.get_rect())
		result = rect if first else result.merge(rect)
		first = false
	return result


func _transformed_rect(xf: Transform2D, rect: Rect2) -> Rect2:
	var p0 := xf * rect.position
	var p1 := xf * Vector2(rect.end.x, rect.position.y)
	var p2 := xf * rect.end
	var p3 := xf * Vector2(rect.position.x, rect.end.y)
	var min_x := minf(minf(p0.x, p1.x), minf(p2.x, p3.x))
	var min_y := minf(minf(p0.y, p1.y), minf(p2.y, p3.y))
	var max_x := maxf(maxf(p0.x, p1.x), maxf(p2.x, p3.x))
	var max_y := maxf(maxf(p0.y, p1.y), maxf(p2.y, p3.y))
	return Rect2(Vector2(min_x, min_y), Vector2(max_x - min_x, max_y - min_y))
#endregion

