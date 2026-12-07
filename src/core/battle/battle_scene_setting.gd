class_name BattleSceneSetting
extends RefCounted
## 一个战斗场景（关卡环境）的数据：地形 / 行数 / 昼夜 / 雾 / 天降阳光 / 底图。
##
## 登记在 `battle_scene` 注册表里（见 `BattleScenes` 与 `CoreBattleContent`），
## 关卡只记场景 id（`pvz:front_day` …），具体「几行、哪几行是水、掉不掉阳光」
## 一律由这里的字段给出 —— 业务代码不要按关卡号硬编码这些。
##
## 地形口径照原版 `Board::StageHasPool()` / `StageHasRoof()` / `StageHas6Rows()`：
##   前院 5 行全草地；后院（泳池）6 行，第 3、4 行是水道；屋顶 5 行斜面。
##
## 与 Dream `SceneSettingBase` 的差别：那边是带 `@export` 的 `Resource` 脚本类；
## 本项目内容一律进注册表（类 Forge 口径），所以这里是纯数据对象，
## 由 `BattleScenes` 建好并登记，模组登记自己的场景同样只是 `new()` 一份填字段。

## 主场景槽位（原版三种「草坪几何」；具体格子由地图数据给，这里只用于判定水生 / 花盆 / 坡度）
enum Stage { FRONT, POOL, ROOF }
## 单行地形
enum Terrain { LAND, POOL, ROOF }

## 注册表 key（`pvz:front_day` 这类，由 `BattleScenes` 填）
var id: StringName = &""
## 显示名（日志 / 提示用，如「前院·白天」）
var display_name: String = ""
## 主场景槽位
var stage: Stage = Stage.FRONT
## 逐行地形：数组长度就是行数（前院 / 屋顶 5，后院 6）
var row_terrain: Array[Terrain] = []
## 是否白天（false = 夜晚：蘑菇不睡觉、咖啡豆不推荐）
var is_day: bool = true
## 是否有浓雾
var is_fog: bool = false
## 是否天降阳光（夜晚关为 false，阳光靠阳光菇）
var is_day_sun: bool = true
## 本场地有没有小推车（屋顶由商店购买决定：没买屋顶清洁车时整个屋顶关一辆都不摆）
var has_lawn_mower: bool = true
## 底图（`res://` 绝对路径；原版 background1~5）
var background_path: String = ""
## 地图场景（`res://src/battle/maps/*.tscn`）：**一个地图一个场景**，根节点 `BattleMap`
var map_scene: String = ""
## 背景音乐（`res://` 绝对路径；pak 里只有音效、没有原版曲子时留空）
var bgm_path: String = ""
## 整张底图的染色（月夜屋顶这类没有专属底图的场景用；白 = 不染）
var color_tint: Color = Color.WHITE


## 行数（= `row_terrain` 长度；没填地形时按槽位给默认 5 / 6）
func get_rows() -> int:
	if not row_terrain.is_empty():
		return row_terrain.size()
	return 6 if stage == Stage.POOL else 5


## 格子高（原版 `GridToPixelY()` 的步长：前院 100，6 行场景 / 屋顶 85）
func get_cell_height() -> float:
	return 100.0 if stage == Stage.FRONT else 85.0


## 水道行号（`row_terrain` 里 `POOL` 的行；没有水返回空数组）
func get_pool_rows() -> Array[int]:
	var rows: Array[int] = []
	for row in get_rows():
		if get_terrain(row) == Terrain.POOL:
			rows.append(row)
	return rows


## 某一行地形；越界按草地算
func get_terrain(row: int) -> Terrain:
	if row < 0 or row >= row_terrain.size():
		return Terrain.POOL if stage == Stage.POOL else Terrain.LAND
	return row_terrain[row]


## 这一行是不是水道（原版 `Plant::IsAquatic()` 的落位判据）
func is_aquatic_row(row: int) -> bool:
	return get_terrain(row) == Terrain.POOL


## 是否泳池场地（原版 `Board::StageHasPool()`）
func is_pool_stage() -> bool:
	return stage == Stage.POOL


## 是否屋顶场地（原版 `Board::StageHasRoof()`）：斜面、要花盆、地刺不可用
func is_roof_stage() -> bool:
	return stage == Stage.ROOF


## 是否夜晚（原版 `Board::StageIsNight()`）
func is_night() -> bool:
	return not is_day


## 种植是否必须垫花盆
func needs_flower_pot() -> bool:
	return is_roof_stage()


## 数据是否可用（登记前自检；缺 id / 名字 / 底图 / 地图场景都算坏数据）
func is_valid() -> bool:
	return id != &"" \
		and not display_name.is_empty() \
		and not background_path.is_empty() \
		and not map_scene.is_empty()
