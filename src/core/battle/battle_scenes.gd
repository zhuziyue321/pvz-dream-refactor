class_name BattleScenes
extends RefCounted
## 本体的六个战斗场景 + `battle_scene` 注册表的登记 / 取用。
##
## 六个场景就是原版 `BackgroundType` 里会被冒险模式用到的那几套环境
## （白天前院 / 夜晚前院 / 后院泳池 / 后院浓雾 / 屋顶 / 月夜屋顶）。
##
## 拆成两半看：
##   · **数据**（本文件 + `BattleSceneSetting`）：昼夜 / 雾 / 地形 / 掉阳光 / 小推车，
##     进 `battle_scene` 注册表，关卡只记场景 id；
##   · **场景**（`src/battle/maps/*.tscn`，一图一个）：只放四层容器 + 底图纹理，
##     地图逻辑（几何 / 每格地形 / 昼夜 / 泳池 / 雾）全在 `BattleMap` 一个脚本里。
## 与 Dream「一个场景一个 `.gd` 设置类 + 若干 bg 场景」等价，只是改成注册表登记（类 Forge 口径）。
##
## 登记时机：`CoreBattleContent.register_all()`，由 `ModLoader.prepare_install()` 在
## 任何模组 `on_load()` 之前调用 —— 所以模组在自己的关卡里可以直接引用 `pvz:front_day`。
##
## 取用：`BattleScenes.find(ModLoader.registries, BattleScenes.ROOF)`
## （本类刻意不引用 `ModLoader`，避免与 autoload 形成脚本环）。

## 注册表名
const TABLE := &"battle_scene"

#region 核心场景 id
const FRONT_DAY := &"pvz:front_day"
const FRONT_NIGHT := &"pvz:front_night"
const BACKYARD := &"pvz:backyard"
const FOG := &"pvz:fog"
const ROOF := &"pvz:roof"
const MOON_ROOF := &"pvz:moon_roof"
## 最终 boss（5-10）：夜屋顶 + `background6boss`，几何与屋顶逐格相同
const BOSS := &"pvz:boss"

const ALL_IDS: Array[StringName] = [
	FRONT_DAY, FRONT_NIGHT, BACKYARD, FOG, ROOF, MOON_ROOF, BOSS,
]
#endregion

#region 底图（原版 `IMAGE_BACKGROUND1..5`；pak 只读，不自制替代品）
const BG_FRONT_DAY := "res://pak/images/background1.jpg"
const BG_FRONT_NIGHT := "res://pak/images/background2.jpg"
const BG_BACKYARD := "res://pak/images/background3.jpg"
const BG_FOG := "res://pak/images/background4.jpg"
const BG_ROOF := "res://pak/images/background5.jpg"
## 僵王关专属夜景（原版 `IMAGE_BACKGROUND6BOSS`，带月亮 / 星空）
const BG_BOSS := "res://pak/images/background6boss.jpg"
#endregion

#region 地图场景（一图一个；场景只有四层容器 + 底图，逻辑在 `BattleMap`）
const MAP_FRONT_DAY := "res://src/battle/maps/front_day.tscn"
const MAP_FRONT_NIGHT := "res://src/battle/maps/front_night.tscn"
const MAP_BACKYARD := "res://src/battle/maps/backyard.tscn"
const MAP_FOG := "res://src/battle/maps/fog.tscn"
const MAP_ROOF := "res://src/battle/maps/roof.tscn"
const MAP_MOON_ROOF := "res://src/battle/maps/moon_roof.tscn"
## 僵王关：同一套屋顶几何，只把底图换成 `background6boss`
const MAP_BOSS := "res://src/battle/maps/boss.tscn"
#endregion

## 月夜屋顶没有专属底图（DLC 素材不在仓库），用屋顶底图压暗 + 偏蓝模拟夜色。
## 将来 `assets/` 有了 1066x600 的月夜屋顶图，改成那边路径并把 tint 还原成白色即可。
const MOON_ROOF_TINT := Color(0.55, 0.62, 0.85, 1.0)

## 泳池 / 浓雾：6 行，第 3、4 行（下标 2、3）是水道 —— 原版 `map_pool.tres` 的 plant_cell_type。
## 常量数组刻意不标 `Array[BattleSceneSetting.Terrain]`：跨类枚举当泛型参数写容易踩类型擦除，
## 赋值时由 `BattleSceneSetting.row_terrain.assign()` 收口。
const POOL_ROW_TERRAIN: Array = [
	BattleSceneSetting.Terrain.LAND,
	BattleSceneSetting.Terrain.LAND,
	BattleSceneSetting.Terrain.POOL,
	BattleSceneSetting.Terrain.POOL,
	BattleSceneSetting.Terrain.LAND,
	BattleSceneSetting.Terrain.LAND,
]

## 前院 / 屋顶：5 行同一种地形
const FRONT_ROW_TERRAIN: Array = [
	BattleSceneSetting.Terrain.LAND,
	BattleSceneSetting.Terrain.LAND,
	BattleSceneSetting.Terrain.LAND,
	BattleSceneSetting.Terrain.LAND,
	BattleSceneSetting.Terrain.LAND,
]
const ROOF_ROW_TERRAIN: Array = [
	BattleSceneSetting.Terrain.ROOF,
	BattleSceneSetting.Terrain.ROOF,
	BattleSceneSetting.Terrain.ROOF,
	BattleSceneSetting.Terrain.ROOF,
	BattleSceneSetting.Terrain.ROOF,
]


#region 登记
## 把六个核心场景登记进 `battle_scene` 表；返回成功条数
static func register_into(registries: ModRegistries) -> int:
	if registries == null:
		Log.error("BattleScenes：注册表集合不可用，场景登记被跳过")
		return 0
	var registered := 0
	for setting: BattleSceneSetting in build_all():
		if not setting.is_valid():
			Log.error("BattleScenes：场景数据不完整，登记被跳过（id=%s）" % String(setting.id))
			continue
		if registries.register(TABLE, setting.id, setting):
			registered += 1
	return registered


## 建出六个核心场景（每次调用都是新实例；登记后由注册表持有，不要再改）
static func build_all() -> Array[BattleSceneSetting]:
	return [
		_make(FRONT_DAY, "前院·白天", BattleSceneSetting.Stage.FRONT,
			FRONT_ROW_TERRAIN, true, false, true, true, BG_FRONT_DAY, MAP_FRONT_DAY),
		_make(FRONT_NIGHT, "前院·夜晚", BattleSceneSetting.Stage.FRONT,
			FRONT_ROW_TERRAIN, false, false, false, true, BG_FRONT_NIGHT, MAP_FRONT_NIGHT),
		_make(BACKYARD, "后院·泳池", BattleSceneSetting.Stage.POOL,
			POOL_ROW_TERRAIN, true, false, true, true, BG_BACKYARD, MAP_BACKYARD),
		_make(FOG, "后院·浓雾", BattleSceneSetting.Stage.POOL,
			POOL_ROW_TERRAIN, false, true, false, true, BG_FOG, MAP_FOG),
		_make(ROOF, "屋顶·白天", BattleSceneSetting.Stage.ROOF,
			ROOF_ROW_TERRAIN, true, false, true, true, BG_ROOF, MAP_ROOF),
		_make(MOON_ROOF, "月夜屋顶", BattleSceneSetting.Stage.ROOF,
			ROOF_ROW_TERRAIN, false, false, false, true, BG_ROOF, MAP_MOON_ROOF,
			MOON_ROOF_TINT),
		_make(BOSS, "屋顶·僵王", BattleSceneSetting.Stage.ROOF,
			ROOF_ROW_TERRAIN, false, false, false, true, BG_BOSS, MAP_BOSS),
	]


## 一条场景数据的构造（字段顺序见 `BattleSceneSetting` 的声明）
static func _make(
		scene_id: StringName,
		scene_display_name: String,
		scene_stage: BattleSceneSetting.Stage,
		row_terrain: Array,
		day: bool,
		fog: bool,
		day_sun: bool,
		lawn_mower: bool,
		background: String,
		map_scene: String,
		tint: Color = Color.WHITE
	) -> BattleSceneSetting:
	var setting := BattleSceneSetting.new()
	setting.id = scene_id
	setting.display_name = scene_display_name
	setting.stage = scene_stage
	setting.row_terrain.assign(row_terrain)
	setting.is_day = day
	setting.is_fog = fog
	setting.is_day_sun = day_sun
	setting.has_lawn_mower = lawn_mower
	setting.background_path = background
	setting.map_scene = map_scene
	## pak 里没有原版曲子（只有 .ogg 音效），BGM 一律留空；换上素材后再填
	setting.bgm_path = ""
	setting.color_tint = tint
	return setting
#endregion


#region 取用
## 按 id 取场景设置；表没建 / 没这条 / id 非法都返回 null（不记 error，查询是正常路径）
static func find(registries: ModRegistries, scene_id: Variant) -> BattleSceneSetting:
	if registries == null:
		return null
	var table := registries.get_registry(TABLE)
	if table == null:
		Log.warn("BattleScenes：`%s` 表还不存在（核心内容没登记？）" % String(TABLE))
		return null
	return table.get_entry(scene_id) as BattleSceneSetting


## 已登记的场景 id（登记顺序）；表不存在返回空数组
static func get_registered_ids(registries: ModRegistries) -> Array[StringName]:
	var ids: Array[StringName] = []
	if registries == null:
		return ids
	var table := registries.get_registry(TABLE)
	if table == null:
		return ids
	ids.assign(table.get_ids())
	return ids
#endregion
