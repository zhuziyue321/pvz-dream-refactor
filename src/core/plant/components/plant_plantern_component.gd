class_name PlantPlanternComponent
extends PlantBehaviorComponent
## 路灯花：照原版 `Plant::UpdatePlantern()` —— 每 tick 调
## `Board::ClearFogAroundPlant(this, 4)`，把自己周围一片雾团清成透明。
##
## 原版 `ClearFogAroundPlant()` 的 size = 4 口径不是正方形：**列 ±3、行 ±1**
## （`aDistX > 3 || (aDistY > 1 && y < MAX_GRID_SIZE_Y)` 才跳过），
## 所以照数据表拆成 `fog_cols` / `fog_rows` 两个半宽，路灯花默认 (3, 1)。
##
## 雾本身在 `BattleMap` 里按帧往回长（原版 `UpdateFog()`：清 6/tick、长 3/tick），
## 只要路灯花还活着，这一片就一直是透的；铲掉后不到 1 秒雾就合上。

const DEFAULT_FOG_COLS := 3
const DEFAULT_FOG_ROWS := 1

var _fog_cols := DEFAULT_FOG_COLS
var _fog_rows := DEFAULT_FOG_ROWS


func setup(host: Plant, def: PlantDef) -> void:
	super.setup(host, def)
	_fog_cols = int(param(&"fog_cols", DEFAULT_FOG_COLS))
	_fog_rows = int(param(&"fog_rows", DEFAULT_FOG_ROWS))


func _process(_delta: float) -> void:
	if not is_active():
		return
	var map := plant.find_battle_map()
	if map != null:
		map.clear_fog_area(plant.col, plant.lane, _fog_cols, _fog_rows)
