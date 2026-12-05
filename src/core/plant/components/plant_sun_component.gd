class_name PlantSunComponent
extends PlantBehaviorComponent
## 产阳光植物（向日葵 / 以后的双子向日葵、阳光菇）：照原版 `Plant::UpdateProductionPlant()`。
##
## 节拍（原版口径，100 tick/s）：
##   · 出场时 `mLaunchCounter = RandRangeInt(300, 1250)`（3~12.5 秒后第一颗）；
##   · 之后每次 `RandRangeInt(mLaunchRate - 150, mLaunchRate)`（向日葵 23.5~25 秒）。
##
## 阳光落在哪：原版 `AddCoin(mX, mY, COIN_SUN, COIN_MOTION_FROM_PLANT)`，60x60 框左上角
## = 格子左上角；本项目的 `Sun` 根节点是 reanim 原点（框中心），所以偏移 `(30, 30)`。
##
## 本组件不持有阳光层、也不认识 `BattleManager`：发一条 `battle.sun_spawn_requested` 事件，
## 由战斗场景把它交给阳光生成器（账本仍然只有 `SeedBank` 一份）。

## 首颗的最短 / 最长等待（原版 `RandRangeInt(300, 1250)`）
const FIRST_PRODUCE_MIN_TICKS := 300
const FIRST_PRODUCE_MAX_TICKS := 1250
## 后续每颗的随机提前量（原版 `mLaunchCounter = RandRangeInt(mLaunchRate - 150, mLaunchRate)`）
const PRODUCE_JITTER_TICKS := 150
## 阳光根节点相对植物原点的偏移（原版 60x60 框左上 → 框中心）
const SUN_OFFSET := Vector2(30.0, 30.0)

var _sun_value := 25
var _countdown := 0.0
var _rng := RandomNumberGenerator.new()


func setup(host: Plant, def: PlantDef) -> void:
	super.setup(host, def)
	_sun_value = maxi(int(param(&"sun_value", 25)), 1)
	_rng.randomize()


func _ready() -> void:
	var rate := definition.launch_rate if definition != null else 2500
	var first := _rng.randi_range(FIRST_PRODUCE_MIN_TICKS,
		mini(FIRST_PRODUCE_MAX_TICKS, maxi(rate, FIRST_PRODUCE_MIN_TICKS)))
	_countdown = ticks_to_seconds(float(first))


func _process(delta: float) -> void:
	if not is_active():
		return
	_countdown -= delta
	if _countdown > 0.0:
		return
	_produce()
	var rate := definition.launch_rate if definition != null else 2500
	_countdown = ticks_to_seconds(
		float(rate - _rng.randi_range(0, PRODUCE_JITTER_TICKS)))


#region 内部
## 冒一颗：位置是板坐标（阳光层的局部坐标与之一致），生成与入账归战斗场景
func _produce() -> void:
	CoreEvents.emit(CoreEvents.BATTLE_SUN_SPAWN_REQUESTED, {
		"position": plant.position + SUN_OFFSET,
		"value": _sun_value,
		"plant": plant,
	})
#endregion
