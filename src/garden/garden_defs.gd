class_name GardenDefs
extends RefCounted
## 禅境花园的静态数据：四个花园背景、每页格子坐标、价格、物种规则、工具栏顺序。
##
## 坐标 / 价格口径对齐原版 `ZenGarden.cpp`（格子位置取自 `../Dream` 的
## `bg_00_greenhouse.tscn` / `bg_01_mushroom_garden.tscn` / `bg_02_aquarium.tscn`，
## 与 C++ 的 `gGreenhouseGridPlacement` 等表一致）。金币一律用**内部币**：
## 界面显示走 `BattleHud.format_money()`（×10），所以这里的价格是原版美元数 ÷10。
##
## 只放数据与纯函数，不碰场景树 / 存档。

## 花园背景（原版 `ZenGarden::GardenType`）
enum Area { GREENHOUSE, MUSHROOM, AQUARIUM, TREE }
## 成长阶段（原版 `PottedPlantAge`）
enum Stage { SPROUT, SMALL, MEDIUM, FULL }
## 植物当前需求（原版 `PottedPlantNeed`）
enum Need { NONE, WATER, FERTILIZER, BUG_SPRAY, PHONOGRAPH }
## 花园工具（工具栏顺序 + 商店商品 id 共用）
enum Tool {
	WATERING_CAN,
	FERTILIZER,
	BUG_SPRAY,
	PHONOGRAPH,
	CHOCOLATE,
	GLOVE,
	MONEY_SIGN,
	WHEELBARROW,
	TREE_FOOD,
	GOLD_WATERING_CAN,
	SNAIL,
}

const AREA_NAMES: Array[String] = ["阳光房", "蘑菇园", "水族馆", "智慧树"]
const AREA_BACKGROUNDS: Array[String] = [
	"res://pak/images/Background_Greenhouse.jpg",
	"res://pak/images/Background_MushroomGarden.jpg",
	"res://pak/images/aquarium1.jpg",
	"res://pak/reanim/tree_bg.jpg",
]
const AREA_CELL_COUNTS: Array[int] = [32, 8, 8, 0]

## 原版三张格位表（左上角，75×75 格）；顺序 = 存档里的格子下标
const CELLS_GREENHOUSE: Array[Vector2] = [
	Vector2(77, 115), Vector2(157, 110), Vector2(243, 108), Vector2(325, 116),
	Vector2(408, 112), Vector2(490, 108), Vector2(574, 112), Vector2(654, 114),
	Vector2(67, 215), Vector2(150, 210), Vector2(235, 212), Vector2(318, 215),
	Vector2(418, 214), Vector2(503, 212), Vector2(584, 210), Vector2(667, 215),
	Vector2(44, 312), Vector2(131, 310), Vector2(223, 308), Vector2(313, 312),
	Vector2(418, 311), Vector2(510, 305), Vector2(598, 309), Vector2(691, 310),
	Vector2(36, 411), Vector2(127, 409), Vector2(216, 411), Vector2(306, 414),
	Vector2(429, 417), Vector2(518, 415), Vector2(606, 409), Vector2(697, 412),
]
const CELLS_MUSHROOM: Array[Vector2] = [
	Vector2(389, 232), Vector2(358, 327), Vector2(557, 318), Vector2(242, 398),
	Vector2(457, 416), Vector2(109, 474), Vector2(300, 489), Vector2(484, 504),
]
const CELLS_AQUARIUM: Array[Vector2] = [
	Vector2(428, 119), Vector2(639, 205), Vector2(656, 351), Vector2(513, 474),
	Vector2(314, 451), Vector2(122, 346), Vector2(247, 156), Vector2(401, 328),
]
const CELL_SIZE := Vector2(75.0, 75.0)
## 盆底在格子里的 y（花盆 66×64，落底留 3px）；植物脚底落在盆口土面
const POT_BOTTOM_Y := 72.0
const PLANT_SOIL_Y := 27.0
## 水盆的水面更高，水生植物脚底贴水面而不是土面
const PLANT_SOIL_Y_WATER := 12.0
## 花盆贴图的光学中心比包围盒中心偏右，整体左挪一点
const POT_X_NUDGE := -8.0
## 花盆里水生植物用 `Pot_waterplants`（水面），其余 `Pot_zengarden`
const POT_SCENE := "res://assets/reanim/plants/flower_pot/Pot.tscn"
const SPROUT_SCENE := "res://assets/reanim/plants/sprout/ZenGarden_sprout.tscn"
const COIN_SCENES: Array[String] = [
	"res://assets/reanim/coins/silver/CoinSilver.tscn",
	"res://assets/reanim/coins/gold/CoinGold.tscn",
	"res://assets/reanim/coins/diamond/Diamond.tscn",
]
const COIN_VALUES: Array[int] = [1, 5, 100]

## 商店价格（内部币；原版美元 ÷10）
const PRICE_MUSHROOM := 3000
const PRICE_AQUARIUM := 3000
const PRICE_TREE := 1000
const PRICE_MARIGOLD := 250
const PRICE_GOLD_CAN := 1000
const PRICE_PHONOGRAPH := 1500
const PRICE_GLOVE := 100
const PRICE_SNAIL := 300
const PRICE_FERTILIZER := 75
const PRICE_BUG_SPRAY := 100
const PRICE_TREE_FOOD := 250
const PRICE_WHEELBARROW := 2
## 一次买几个消耗品（树肥料一次 1 袋）
const FERTILIZER_PER_BUY := 5
const BUG_SPRAY_PER_BUY := 5
const TREE_FOOD_PER_BUY := 1
const TOOL_MAX_OWN := 20
const TREE_FOOD_MAX_OWN := 10
const TREE_FOOD_START := 5
const MARIGOLD_DAILY_LIMIT := 3

## 盆栽售价（内部币；原版 `GetPlantSellPrice` 的美元 ÷10）
const SELL_MARIGOLD: Array[int] = [15, 20, 25, 30]
const SELL_NORMAL: Array[int] = [15, 30, 50, 80]
const SELL_FULL_AQUATIC_OR_NOCTURNAL := 100

## 时间（秒）
const WATER_MIN_INTERVAL := 3
const WATER_NEED_INTERVAL := 15
const HAPPY_LASTS := 3600
const FERTILIZED_LASTS := 3600
const CHOCOLATE_LASTS := 300
const STINKY_AWAKE_LASTS := 180
const STINKY_CHOCOLATE_LASTS := 3600
## 满级产币间隔（原版帧数 / 60）
const PRODUCTION_MIN_SECONDS := 30.0
const PRODUCTION_MAX_SECONDS := 250.0
const PRODUCTION_SLOW_START_MINUTES := 5.0
const PRODUCTION_SLOW_FULL_MINUTES := 30.0

## 夜行植物（原版 `Plant::IsNocturnal`）：放在阳光房里不需要照顾
const NOCTURNAL: Array[StringName] = [
	&"pvz:puff_shroom", &"pvz:sun_shroom", &"pvz:fume_shroom", &"pvz:hypno_shroom",
	&"pvz:scaredy_shroom", &"pvz:ice_shroom", &"pvz:doom_shroom", &"pvz:sea_shroom",
	&"pvz:magnet_shroom", &"pvz:gloom_shroom",
]

## 商店（从花园点进去再退回花园）：空串 = 从主菜单进商店，返回主菜单
static var store_return_scene := ""


#region 查询
static func get_cells(area: int) -> Array[Vector2]:
	match area:
		Area.GREENHOUSE:
			return CELLS_GREENHOUSE
		Area.MUSHROOM:
			return CELLS_MUSHROOM
		Area.AQUARIUM:
			return CELLS_AQUARIUM
	return []


static func get_cell_count(area: int) -> int:
	return int(AREA_CELL_COUNTS[clampi(area, 0, AREA_CELL_COUNTS.size() - 1)])


## 该背景的页数 / 是否已拥有（阳光房默认拥有；智慧树买树时一并解锁）
static func area_is_owned(save, area: int) -> bool:
	if area == Area.GREENHOUSE:
		return true
	if area == Area.TREE:
		return save.tree_bought
	return save.owned_areas.has(area)


static func get_owned_areas(save) -> Array[int]:
	var out: Array[int] = []
	for area: int in [Area.GREENHOUSE, Area.MUSHROOM, Area.AQUARIUM, Area.TREE]:
		if area_is_owned(save, area):
			out.append(area)
	return out


static func is_nocturnal(species: StringName) -> bool:
	return NOCTURNAL.has(species)


## 水生物种：走植物表里的 `is_aquatic` 标记（睡莲 / 缠绕水草 / 海蘑菇 / 香蒲）
static func is_aquatic(species: StringName) -> bool:
	var def := PlantRegistry.find(ModLoader.registries, species)
	return def != null and def.is_aquatic()


static func is_mushroom(species: StringName) -> bool:
	var def := PlantRegistry.find(ModLoader.registries, species)
	return def != null and def.is_mushroom()


## 这个花园收不收这株植物（原版 CanPlantAt 的三条背景规则）
static func area_accepts(area: int, species: StringName) -> bool:
	if species == &"" or species == &"pvz:sprout":
		return false
	if area == Area.AQUARIUM:
		return is_aquatic(species)
	if is_aquatic(species):
		return false
	if area == Area.MUSHROOM:
		return is_mushroom(species) or is_nocturnal(species)
	return true


## 随机物种池：全植物去掉金盏花 / 花盆 / 幼苗 / 保龄球坚果这类非花园植物
static func random_species() -> StringName:
	var pool: Array[StringName] = []
	for plant_id: StringName in PlantRegistry.get_registered_ids(ModLoader.registries):
		if plant_id in [&"pvz:marigold", &"pvz:flower_pot", &"pvz:sprout",
				&"pvz:wall_nut_bowling", &"pvz:explode_o_nut"]:
			continue
		pool.append(plant_id)
	if pool.is_empty():
		return &"pvz:marigold"
	return pool.pick_random()


## 盆栽售价（原版 GetPlantSellPrice）
static func sell_price(data: Dictionary) -> int:
	var stage := clampi(int(data.get("stage", Stage.SPROUT)), 0, Stage.FULL)
	var species := StringName(str(data.get("species", "")))
	if species == &"pvz:marigold":
		return SELL_MARIGOLD[stage]
	if stage == Stage.FULL and (is_aquatic(species) or is_nocturnal(species)):
		return SELL_FULL_AQUATIC_OR_NOCTURNAL
	return SELL_NORMAL[stage]


## 工具栏槽位 → 工具枚举（顺序固定，见原版 GetZenButtonRect）
const TOOLBAR: Array[int] = [
	Tool.WATERING_CAN, Tool.FERTILIZER, Tool.BUG_SPRAY, Tool.PHONOGRAPH,
	Tool.CHOCOLATE, Tool.GLOVE, Tool.MONEY_SIGN, Tool.WHEELBARROW, Tool.TREE_FOOD,
]

const TOOL_TEXTURES: Dictionary = {
	Tool.WATERING_CAN: "res://pak/images/WateringCan.png",
	Tool.GOLD_WATERING_CAN: "res://pak/images/WateringCanGold.png",
	Tool.FERTILIZER: "res://pak/images/Fertilizer.png",
	Tool.BUG_SPRAY: "res://pak/images/bug_spray.png",
	Tool.PHONOGRAPH: "res://pak/images/Phonograph.png",
	Tool.CHOCOLATE: "res://pak/images/chocolate.png",
	Tool.GLOVE: "res://pak/images/Zen_GardenGlove.png",
	Tool.MONEY_SIGN: "res://pak/images/Zen_MoneySign.png",
	Tool.WHEELBARROW: "res://pak/images/Zen_WheelBarrow.png",
	Tool.TREE_FOOD: "res://pak/images/TreeFood.png",
	Tool.SNAIL: "res://pak/reanim/Stinky_turn3.png",
}

const NEED_ICONS: Dictionary = {
	Need.BUG_SPRAY: 1,
	Need.PHONOGRAPH: 2,
}
#endregion
