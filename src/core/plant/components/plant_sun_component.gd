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
## 冒阳光前整株会亮一下（原版 `Plant::UpdateProductionPlant()` 的 `mEatenFlashCountdown`）：
##   · 倒数 100 tick（1 秒）内 `TodAnimateCurve(100, 0, mLaunchCounter, 0, 100, LINEAR)`，
##     即从 0 线性爬到 100，冒的那一刻最亮；
##   · 冒完每 tick 掉 1（`mEatenFlashCountdown--`），再用 1 秒褪掉；
##   · 亮度 = `ClampInt(mEatenFlashCountdown * 3, 0, 255)`，喂给 `Plant.set_flash()` 的 additive。
## 原版是整株 additive 提亮，看起来就是向日葵「深呼吸憋着光」再吐一颗阳光。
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
## 冒阳光前开始憋亮的窗口（原版 `if (mLaunchCounter <= 100)`）
const FLASH_WINDOW_TICKS := 100.0
## 憋亮的峰值（原版那条曲线的上界，也是 `mEatenFlashCountdown` 的最大值）
const FLASH_PEAK_TICKS := 100.0
## 每 tick 的亮度增量（原版 `mEatenFlashCountdown * 3`，上限 255）
const FLASH_GRAYNESS_PER_TICK := 3.0
## additive 强度的上限口径（原版灰度是 0~255）
const FLASH_FULL_GRAYNESS := 255.0

var _sun_value := 25
var _countdown := 0.0
## 现在有多亮（单位 tick，0~100）；原版 `mEatenFlashCountdown`
var _flash_ticks := 0.0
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
	_update_flash(delta)
	if _countdown > 0.0:
		return
	_produce()
	var rate := definition.launch_rate if definition != null else 2500
	_countdown = ticks_to_seconds(
		float(rate - _rng.randi_range(0, PRODUCE_JITTER_TICKS)))


## 冒阳光前的白闪（原版 `mEatenFlashCountdown`）：先爬到峰值，再每 tick 掉 1
func _update_flash(delta: float) -> void:
	var window := ticks_to_seconds(FLASH_WINDOW_TICKS)
	if _countdown <= window:
		## TodAnimateCurve(100, 0, mLaunchCounter, 0, 100, LINEAR)：越接近 0 越亮
		var ramp := clampf(1.0 - _countdown / window, 0.0, 1.0)
		_flash_ticks = maxf(_flash_ticks, ramp * FLASH_PEAK_TICKS)
	_flash_ticks = maxf(_flash_ticks - delta * TICKS_PER_SECOND, 0.0)
	plant.set_flash(clampf(_flash_ticks * FLASH_GRAYNESS_PER_TICK / FLASH_FULL_GRAYNESS,
			0.0, 1.0))


#region 内部
## 冒一颗：位置是板坐标（阳光层的局部坐标与之一致），生成与入账归战斗场景
func _produce() -> void:
	CoreEvents.emit(CoreEvents.BATTLE_SUN_SPAWN_REQUESTED, {
		"position": plant.position + SUN_OFFSET,
		"value": _sun_value,
		"plant": plant,
	})
#endregion
