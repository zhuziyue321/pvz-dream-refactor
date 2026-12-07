class_name PlantCoinMagnetComponent
extends PlantBehaviorComponent
## 吸金菇：照原版 `Plant::UpdateGoldMagnetShroom()` / `FindGoldMagnetTarget()` 的「吸钱」那一支。
##
##   · 每 `mLaunchCounter`（原版 `RandRangeInt(200, 300)`，这里取 `scan_ticks` 的 2 倍节奏）问一次
##     「场上有能吸的钱吗」；
##   · 有就播 `anim_attract`，钱在 `suck_seconds` 内飞进钱袋；吸完回待机；
##   · 全场索敌（原版 `Rect(mX - 400, mY - 400, 800, 800)` 的近似：不限行、不限距离）。
##
## 本组件不持有金币层，也不认识 `CoinBase`：发 `battle.coin_magnet_requested`，
## 由战斗场景从 UI 层挑最近的一枚「已经能捡」的钱并让它走收钱流程（账本仍然只有一处）。

## 吸钱动画（原版 `PlayBodyReanim("anim_attract", ...)`）
const ATTRACT_ANIM := &"attract"
## 一轮吸钱动作的动画帧率（原版 `mAnimRate = 12`）
const ATTRACT_FPS := 12.0
## 两次扫描之间的间隔区间（原版 `mLaunchCounter = RandRangeInt(200, 300)`）
const NEXT_SCAN_MIN_TICKS := 200
const NEXT_SCAN_MAX_TICKS := 300

## 距离下一次扫描还有多久
var _scan_left := 0.0
## 还在播吸钱动作的剩余秒数（> 0 时不扫描）
var _suck_left := 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	_scan_left = ticks_to_seconds(float(param(&"scan_ticks", 50)))


func _process(delta: float) -> void:
	if not is_active():
		return
	if _suck_left > 0.0:
		_suck_left -= delta
		if _suck_left <= 0.0:
			plant.play_idle(Plant.SHORT_BLEND_SECONDS)
		return
	_scan_left -= delta
	if _scan_left > 0.0:
		return
	_scan_left = ticks_to_seconds(
			float(_rng.randi_range(NEXT_SCAN_MIN_TICKS, NEXT_SCAN_MAX_TICKS)))
	## 原版 `UpdateGoldMagnetShroom()`：先 `Rand(50) == 0` 掷一次，再确认场上没有别的吸金菇正在吸
	if _rng.randi_range(0, 49) != 0 or _another_magnet_sucking():
		return
	_try_suck()


## 场上有没有别的吸金菇正在吸（原版 `!IsAGoldMagnetAboutToSuck()`）
func _another_magnet_sucking() -> bool:
	var parent := plant.get_parent() if plant != null else null
	if parent == null:
		return false
	for child: Node in parent.get_children():
		var other := child as Plant
		if other == null or other == plant:
			continue
		var magnet := other.behavior as PlantCoinMagnetComponent
		if magnet != null and magnet._suck_left > 0.0:
			return true
	return false


## 问一句战斗场景「有没有能吸的钱」；吸到才播动作、才进入冷却
func _try_suck() -> void:
	var payload := CoreEvents.emit(CoreEvents.BATTLE_COIN_MAGNET_REQUESTED, {
		"position": plant.position,
		"plant": plant,
	})
	if not bool(payload.get("found", false)):
		return
	_suck_left = float(param(&"suck_seconds", 0.6))
	plant.play_animation(ATTRACT_ANIM, false, ATTRACT_FPS / Plant.REANIM_FPS,
			Plant.SHORT_BLEND_SECONDS)
