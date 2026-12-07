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
## 原版 `UpdateSunShroom()`：`FOLEY_PLANTGROW`
const GROW_SOUND := "res://pak/sounds/plantgrow.ogg"
## 原版 `UpdateProductionPlant()` 冒阳光那一下：`FOLEY_SPAWN_SUN`
##
## 查 `Sexy.TodLib/TodFoley.cpp` 的映射表，`FOLEY_SPAWN_SUN` 挂的就是 `SOUND_THROW`
## （和射手开火同一个采样，不是缺失素材）。
const SPAWN_SUN_SOUND := "res://pak/sounds/throw.ogg"
## 原版 `PlayBodyReanim("anim_grow", ..., 12.0f)` / `anim_bigidle` 12~15 fps
const GROW_ANIM_FPS := 12.0
const BIG_IDLE_RATE_MIN := 12.0
const BIG_IDLE_RATE_MAX := 15.0
## R2GA 转出的 `.tres` 是 reanim 的 12 fps
const REANIM_FPS := 12.0
## 阳光菇小形态的影子缩放（原版 `Plant::DrawShadow()` 的 `STATE_SUNSHROOM_SMALL`）
const SMALL_SHADOW_SCALE := 0.5

var _sun_value := 25
## 一次冒几颗（双胞向日葵 = 2，其余 1）
var _sun_count := 1
## 长大后的面值（阳光菇 15 → 25）
var _big_sun_value := 25
## 距长大还有多少秒（<= 0 = 不会长大）
var _grow_left := 0.0
var _grown := true
var _growing := false
## 生长动画的兜底计时（动画缺失时也能长大）
var _grow_anim_left := 0.0
var _countdown := 0.0
## 现在有多亮（单位 tick，0~100）；原版 `mEatenFlashCountdown`
var _flash_ticks := 0.0
var _rng := RandomNumberGenerator.new()


func setup(host: Plant, def: PlantDef) -> void:
	super.setup(host, def)
	_sun_value = maxi(int(param(&"sun_value", 25)), 1)
	_sun_count = maxi(int(param(&"sun_count", 1)), 1)
	_big_sun_value = maxi(int(param(&"big_sun_value", _sun_value)), 1)
	_grow_left = float(param(&"grow_time", 0.0))
	_grown = _grow_left <= 0.0
	_rng.randomize()


func _ready() -> void:
	var rate := definition.launch_rate if definition != null else 2500
	var first := _rng.randi_range(FIRST_PRODUCE_MIN_TICKS,
		mini(FIRST_PRODUCE_MAX_TICKS, maxi(rate, FIRST_PRODUCE_MIN_TICKS)))
	_countdown = ticks_to_seconds(float(first))
	if plant != null and plant.animator != null:
		plant.animator.animation_finished.connect(_on_animation_finished)


func _process(delta: float) -> void:
	if not is_active():
		return
	_update_shadow()
	## 我是僵尸：纸板向日葵不产阳光，改成被啃掉血时掉（`Plant._on_damaged()`）
	if plant != null and plant.is_izombie_paper():
		return
	## 原版 `UpdateProductionPlant()` 开头：`if (mBoard->HasLevelAwardDropped()) return;`
	if plant != null and plant.is_level_award_dropped():
		plant.set_flash(0.0)
		return
	if _growing:
		_advance_grow_anim(delta)
		return
	if not _grown:
		_grow_left -= delta
		if _grow_left <= 0.0:
			_start_grow()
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
## 阳光菇的影子跟着生长状态缩放（原版 `Plant::DrawShadow()`）：
## 小形态 0.5、生长动画里按 `mAnimTime` 从 0.5 线性到 1.0、长成后 1.0。
## 其余产阳光植物（向日葵 / 双胞）`_grown` 恒真，落到 1.0，等于不动。
func _update_shadow() -> void:
	if plant == null or plant.shadow == null:
		return
	var shadow_scale := 1.0
	if not _grown:
		shadow_scale = SMALL_SHADOW_SCALE
	elif _growing and definition != null and plant.animator != null:
		var grow_name := definition.get_animation_name(&"grow")
		var length := plant.animator.get_animation_length(grow_name)
		var playhead := plant.animator.get_playback_position(grow_name)
		if length > 0.0 and playhead >= 0.0:
			shadow_scale = SMALL_SHADOW_SCALE + (1.0 - SMALL_SHADOW_SCALE) \
					* clampf(playhead / length, 0.0, 1.0)
	plant.shadow.set_scale_factor(shadow_scale)


## 到点长大：播 `grow`（原版 `UpdateSunShroom()` 的 SMALL → GROWING），期间停产出
func _start_grow() -> void:
	_growing = true
	_grow_anim_left = 1.0
	plant.set_flash(0.0)
	SoundManager.play_foley(AssetRegistry.get_audio(GROW_SOUND))
	if not play_action(&"grow", false, GROW_ANIM_FPS / REANIM_FPS,
			Plant.SHORT_BLEND_SECONDS):
		_finish_grow()


## 生长动画兜底：动画缺失 / 信号丢了也能在 1 秒后长大
func _advance_grow_anim(delta: float) -> void:
	_grow_anim_left -= delta
	if _grow_anim_left <= 0.0:
		_finish_grow()


## 长成：换 `bigidle` 循环，面值升到 25
func _finish_grow() -> void:
	if not _growing:
		return
	_growing = false
	_grown = true
	_sun_value = _big_sun_value
	## 之后 `play_idle()`（含眨眼回待机）都站大形态
	plant.idle_role = &"bigidle"
	play_action(&"bigidle", true, _rng.randf_range(BIG_IDLE_RATE_MIN, BIG_IDLE_RATE_MAX) / REANIM_FPS,
			Plant.SHORT_BLEND_SECONDS)


func _on_animation_finished(anim_name: StringName) -> void:
	if not _growing or definition == null:
		return
	if anim_name == definition.get_animation_name(&"grow"):
		_finish_grow()


## 播一个动作（没有该动作时静默返回 false）
##
## [param blend_seconds] 换动作的姿势混合（原版 `UpdateSunShroom()` 的 `theBlendTime = 10`）
func play_action(role: StringName, loop: bool, speed: float = 1.0,
		blend_seconds: float = 0.0) -> bool:
	if definition == null or plant == null:
		return false
	var anim_name := definition.get_animation_name(role)
	if anim_name == &"":
		return false
	return plant.play_animation(anim_name, loop, speed, blend_seconds)


## 冒一颗：位置是板坐标（阳光层的局部坐标与之一致），生成与入账归战斗场景
##
## 双胞向日葵照原版一次 `AddCoin` 两枚、**位置完全相同**（`COIN_MOTION_FROM_PLANT` 各给一套
## 随机初速，两枚自然散开），所以这里也只循环发同一个点，不额外加偏移。
func _produce() -> void:
	## 原版 `UpdateProductionPlant()`：先 `PlayFoley(FOLEY_SPAWN_SUN)` 再生成
	SoundManager.play_foley(AssetRegistry.get_audio(SPAWN_SUN_SOUND), 0.0, &"foley_spawn_sun")
	for _index in _sun_count:
		CoreEvents.emit(CoreEvents.BATTLE_SUN_SPAWN_REQUESTED, {
			"position": plant.position + SUN_OFFSET,
			"value": _sun_value,
			"scale": 1.0 if _grown else 0.5,
			"plant": plant,
		})
#endregion
