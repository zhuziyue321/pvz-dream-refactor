class_name PlantMarigoldComponent
extends PlantBehaviorComponent
## 金盏花：照原版 `Plant::UpdateProductionPlant()` 的「产钱」那一支。
##
## 节拍与向日葵同源（`mLaunchRate = 2500` = 25 秒）：
##   · 出场 `mLaunchCounter = RandRangeInt(300, 1250)`（3~12.5 秒后第一枚）；
##   · 之后每 `RandRangeInt(mLaunchRate - 150, mLaunchRate)`（23.5~25 秒）；
##   · 冒钱前 1 秒整株 additive 提亮（同 `mEatenFlashCountdown`）。
##
## 币种：原版 `Rand(100) < 10 ? COIN_GOLD : COIN_SILVER`（10% 金币 / 90% 银币），
## 运动是 `COIN_MOTION_COIN`（往上抛、落到草坪上等玩家点）。
##
## 本组件不持有金币层：发 `battle.coin_spawn_requested` 事件，由战斗场景换算屏幕坐标、
## 生成 `SilverCoin` / `GoldCoin` 并记账（账本仍然只有一处）。

## 首枚的等待区间（原版 `RandRangeInt(300, 1250)`）
const FIRST_PRODUCE_MIN_TICKS := 300
const FIRST_PRODUCE_MAX_TICKS := 1250
## 后续每枚的随机提前量（原版 `RandRangeInt(mLaunchRate - 150, mLaunchRate)`）
const PRODUCE_JITTER_TICKS := 150
## 金币概率（原版 `Rand(100) < 10`）
const GOLD_CHANCE := 10
## 冒钱前开始憋亮的窗口（原版 `if (mLaunchCounter <= 100)`）
const FLASH_WINDOW_TICKS := 100.0
const FLASH_PEAK_TICKS := 100.0
## 亮度 = `mEatenFlashCountdown * 3`（0~255）
const FLASH_GRAYNESS_PER_TICK := 3.0
const FLASH_FULL_GRAYNESS := 255.0
## 钱从植株上冒出来的位置（原版 `AddCoin(mX, mY, ...)`，60x60 框左上 = 格子左上；
## 这里取格子中心偏下一点，看起来像从花心掉出来）
const COIN_OFFSET := Vector2(40.0, 55.0)

var _countdown := 0.0
var _flash_ticks := 0.0
## 最后一波出完后进入 `STATE_MARIGOLD_ENDING`，再产 6000 tick 就停（原版）
var _ending_left := -1.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	var rate := definition.launch_rate if definition != null else 2500
	var first := _rng.randi_range(FIRST_PRODUCE_MIN_TICKS,
		mini(FIRST_PRODUCE_MAX_TICKS, maxi(rate, FIRST_PRODUCE_MIN_TICKS)))
	_countdown = ticks_to_seconds(float(first))


func _process(delta: float) -> void:
	if not is_active():
		return
	## 原版 `UpdateProductionPlant()`：`HasLevelAwardDropped()` 之后停手；
	## 金盏花另有 `STATE_MARIGOLD_ENDING` —— 最后一波出完再产 6000 tick（60 秒）就收
	if plant != null and plant.is_level_award_dropped():
		plant.set_flash(0.0)
		return
	if _advance_ending(delta):
		return
	_countdown -= delta
	_update_flash(delta)
	if _countdown > 0.0:
		return
	_produce()
	var rate := definition.launch_rate if definition != null else 2500
	_countdown = ticks_to_seconds(float(rate - _rng.randi_range(0, PRODUCE_JITTER_TICKS)))


## 最后一波出完之后再产 6000 tick（原版 `STATE_MARIGOLD_ENDING` 的 `mStateCountdown = 6000`）
##
## 返回 true = 已经收工，这一帧不再产钱。
func _advance_ending(delta: float) -> bool:
	if plant == null:
		return false
	var flow := plant.find_battle_flow()
	if flow == null or not flow.all_waves_are_spawned:
		return false
	if _ending_left < 0.0:
		_ending_left = 60.0
	_ending_left -= delta
	if _ending_left > 0.0:
		return false
	plant.set_flash(0.0)
	return true


## 冒钱前的白闪（与向日葵同一套 `mEatenFlashCountdown` 口径）
func _update_flash(delta: float) -> void:
	var window := ticks_to_seconds(FLASH_WINDOW_TICKS)
	if _countdown <= window:
		var ramp := clampf(1.0 - _countdown / window, 0.0, 1.0)
		_flash_ticks = maxf(_flash_ticks, ramp * FLASH_PEAK_TICKS)
	_flash_ticks = maxf(_flash_ticks - delta * TICKS_PER_SECOND, 0.0)
	plant.set_flash(clampf(_flash_ticks * FLASH_GRAYNESS_PER_TICK / FLASH_FULL_GRAYNESS,
			0.0, 1.0))


## 冒一枚：先定币种，再交给战斗场景生成（屏幕坐标换算与入账都在那边）
func _produce() -> void:
	if plant == null:
		return
	var kind: StringName = &"gold" if _rng.randi_range(0, 99) < GOLD_CHANCE else &"silver"
	CoreEvents.emit(CoreEvents.BATTLE_COIN_SPAWN_REQUESTED, {
		"position": plant.position + COIN_OFFSET,
		"kind": kind,
		"plant": plant,
	})
