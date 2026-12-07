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
## 原版 `PARTICLE_LANTERN_SHINE`（`LanternShine.xml`）：10 颗光点、0.6~1.2 秒、缓慢自转
const LANTERN_SHINE := {
	"texture": "res://pak/particles/LanternShine.png",
	"count_min": 10,
	"count_max": 10,
	"duration_min": 60.0,
	"duration_max": 120.0,
	"system_duration": 120,
	"radius_min": 0.0,
	"radius_max": 8.0,
	"speed_min": 0.0,
	"speed_max": 0.0,
	"scale_min": 0.7,
	"scale_max": 1.0,
	"random_launch_spin": true,
	"spin_min": -40.0,
	"spin_max": 20.0,
	"alpha_track": [[0.5, 0.0, "linear"], [0.3, 0.5], [0.5, 1.0]],
}
## 原版灯具音效（种下那一下）；光晕是持续粒子，这里每 1.2 秒补一把
const PLANTERN_SOUND := "res://pak/sounds/plantern.ogg"
const SHINE_INTERVAL := 1.2

var _fog_cols := DEFAULT_FOG_COLS
var _fog_rows := DEFAULT_FOG_ROWS
var _shine_left := 0.0


func setup(host: Plant, def: PlantDef) -> void:
	super.setup(host, def)
	_fog_cols = int(param(&"fog_cols", DEFAULT_FOG_COLS))
	_fog_rows = int(param(&"fog_rows", DEFAULT_FOG_ROWS))


func _ready() -> void:
	## 原版 `PlantInitialize()`：进场 `PlaySample(SOUND_PLANTERN)` + 挂 `PARTICLE_LANTERN_SHINE`
	if plant != null and plant.find_battle_map() != null:
		SoundManager.play_foley(AssetRegistry.get_audio(PLANTERN_SOUND))
	_spawn_shine()


func _process(delta: float) -> void:
	if not is_active():
		return
	var map := plant.find_battle_map()
	if map != null:
		map.clear_fog_area(plant.col, plant.lane, _fog_cols, _fog_rows)
	_shine_left -= delta
	if _shine_left <= 0.0:
		_spawn_shine()


func _spawn_shine() -> void:
	_shine_left = SHINE_INTERVAL
	var parent := plant.get_parent() if plant != null else null
	if parent != null:
		TodParticle.spawn(parent, plant.position + Vector2(40.0, 40.0), LANTERN_SHINE)
