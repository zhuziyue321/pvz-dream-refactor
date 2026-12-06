class_name StormWeather
extends Control
## 4-10 暴雨夜：原版 `Challenge::UpdateStormyNight()` + `DrawWeather()` /
## `DrawRain()` / `DrawStormNight()` / `DrawStormFlash()`。
##
## 画面 = 雨 + 黑幕/闪电两层，顺序照 `DrawWeather()`：**先雨、再黑幕**，
## 所以雨只在闪电亮起来的那一瞬看得见；平时整块草坪 alpha 255 纯黑
## （原版就是这个表现：`DrawStormNight()` 的 else 分支直接铺 `Color::Black`）。
##
## 状态机按原版 100 tick/s（`STORM_FLASH_TIME = 150` tick = 1.5 秒）：
##   · `FLASH_1`：counter 300→150 一段全亮闪（白光 255）、150→0 一段半亮闪（92）；
##   · `FLASH_2`：counter 300→0 一段 3 秒的全亮闪；
##   · `FLASH_3`：counter 150→0 一段 1.5 秒的全亮闪；
##   · 其余（counter 还在阈值以上）= 整屏纯黑。
## counter 归零后随机挑下一段：`STORM_FLASH_TIME + RandRangeInt(300, 400 或 750)`
## （两个上限各 50%），状态 `RandRangeInt(FLASH_1, FLASH_3)`。
## 雷声照原版在 counter == 300（FLASH_1/2）与 == 150（FLASH_1/3）各响一次。
##
## 层级：由 `BattleMap.start_storm_weather()` 挂在 `Effects` 上、压在雾之上，盖满整个视口。
## 卡槽条 / 铲子 / 菜单木牌在 `HudLayer`(-1) 里、会被黑幕盖掉，所以黑幕在这些矩形上**留洞**
## （原版是黑幕铺满后由 `DrawUIBottom()` / `DrawTopRightUI()` 把 UI 补画一遍）；
## 洞由 HUD 给（`BattleHud.get_storm_blackout_rects()`），每帧现取，窗口缩放跟着走。
## 进度条 / 钱库 / 波次横幅在 `TopHudLayer`(9) 上，本来就画在雷雨之上，不用留洞。
##
## 未照抄的地方（差异见 `docs/模块/关卡4-10.md` §5）：
##   · 暂停时把 `counter` 掐到 1 的怪招不做 —— Godot 暂停直接不跑 `_process`；
##   · 场上有没有雪人的间隔缩短（`CountZombieByType(ZOMBIE_YETI)`）不做；
##   · 结算后停进 `NORMAL` 黑屏的分支不做（结算面板本来就盖在上面）。

## 原版 `IMAGE_RAIN`（100x100 一格的雨丝贴图，平铺）
const RAIN_TEXTURE := "res://pak/particles/Rain.png"
## 原版 `FOLEY_RAIN`（循环、暂停静音）/ `FOLEY_THUNDER`（一次一条）
const RAIN_FOLEY := "res://pak/sounds/rain.ogg"
const THUNDER_FOLEY := "res://pak/sounds/thunder.ogg"

## 原版 tick 率
const TICKS_PER_SECOND := 100.0
## 原版 `Challenge.h`：`STORM_FLASH_TIME = 150`
const STORM_FLASH_TIME := 150.0
## 开战那一段：`StartLevel()` 最后把状态写成 `FLASH_1 / counter = 400`（先黑 4 秒）
const START_COUNTER := 400.0
## `FLASH_1` 后半段的白光上限（原版 `DrawStormFlash(counter, 92)`）
const FLASH_DIM_AMOUNT := 92.0
## 近景雨的放大倍数（原版 `aRainScaleCls = 1.5f`）
const NEAR_RAIN_SCALE := 1.5
## 暗度抖动重新取值的间隔（原版按 `mMainCounter / 6` 播种 → 每 6 tick 换一次）
const FLICKER_TICKS := 6.0

## 原版 `mChallengeState` 的雷雨三态（`NORMAL` 就是纯黑，不用存）
enum StormState { FLASH_1 = 1, FLASH_2 = 2, FLASH_3 = 3 }

var _rain_texture: Texture2D = null
var _rain_player: AudioStreamPlayer = null
var _rng := RandomNumberGenerator.new()
## 原版 `aBoardOffsetX`：棋盘 x 取整到 100 的负偏移，让雨的格子跟棋盘对齐
var _board_offset_x := 0.0
var _state := int(StormState.FLASH_1)
var _counter := START_COUNTER
## 原版 `mEffectCounter`：雨的下落相位（tick 累加）
var _tick_clock := 0.0
## 当前暗度抖动量（原版 `aDrawRand.NextNoAssert(64) - 32`）
var _flicker := 0.0
var _flicker_bucket := -1
## 黑幕要留洞的 UI 矩形（**视口坐标**，每帧现取；空 = 整屏都盖）
var _holes_provider := Callable()


## 绑定地图：取棋盘原点算雨的横偏移，起雨声，状态复位成开战那一段
##
## [param holes_provider] 返回 `Array[Rect2]`（视口坐标）：黑幕在这些矩形上不画，
## 让底下 `HudLayer`(-1) 里的卡槽条 / 铲子 / 菜单露出来。
func setup(map: BattleMap, holes_provider := Callable()) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	_holes_provider = holes_provider
	_board_offset_x = _resolve_board_offset(map.get_battle_origin().x if map != null else 0.0)
	_state = int(StormState.FLASH_1)
	_counter = START_COUNTER
	_tick_clock = 0.0
	_flicker_bucket = -1
	_rng.randomize()
	_rain_texture = AssetRegistry.get_texture(RAIN_TEXTURE)
	if _rain_texture != null:
		## 平铺要打开重复采样（`draw_texture_rect(..., tile = true)`）
		texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	else:
		Log.error("StormWeather：取不到雨贴图 %s" % RAIN_TEXTURE)
	_start_rain_audio()
	queue_redraw()


## 离开场景树：雨声是循环播放的，得自己停
func _exit_tree() -> void:
	SoundManager.stop_sfx_looped(_rain_player)
	_rain_player = null


## 每帧推进状态机：雨相位 / 暗度抖动 / counter / 雷声
func _process(delta: float) -> void:
	var ticks := delta * TICKS_PER_SECOND
	_tick_clock += ticks
	var bucket := int(_tick_clock / FLICKER_TICKS)
	if bucket != _flicker_bucket:
		_flicker_bucket = bucket
		_flicker = float(_rng.randi_range(-32, 31))
	var prev := _counter
	_counter = maxf(_counter - ticks, 0.0)
	## 原版：FLASH_1/2 在 counter == 300 响一次，FLASH_1/3 在 == 150 再响一次
	var thunder := false
	if _state == int(StormState.FLASH_1) or _state == int(StormState.FLASH_2):
		thunder = _crossed(prev, 300.0)
	if _state == int(StormState.FLASH_1) or _state == int(StormState.FLASH_3):
		thunder = thunder or _crossed(prev, STORM_FLASH_TIME)
	if thunder:
		_play_thunder()
	if _counter <= 0.0:
		_next_cycle()
	queue_redraw()


#region 绘制（原版 `DrawWeather()` / `DrawRain()` / `DrawStormNight()` / `DrawStormFlash()`）
func _draw() -> void:
	_draw_rain()
	_draw_storm_night()


## 雨：远景 100px 一格（1.0 倍）、近景 150px 一格（1.5 倍），各按自己的周期滚动
func _draw_rain() -> void:
	if _rain_texture == null:
		return
	var far_x := _curve(0.0, 100.0, fmod(_tick_clock, 100.0), 0.0, -100.0)
	var far_y := _curve(0.0, 20.0, fmod(_tick_clock, 20.0), -100.0, 0.0)
	draw_texture_rect(_rain_texture,
		Rect2(Vector2(far_x + _board_offset_x, far_y), size + Vector2(200.0, 200.0)), true)
	var near_x := _curve(0.0, 161.0, fmod(_tick_clock, 161.0), 0.0, -100.0)
	var near_y := _curve(0.0, 33.0, fmod(_tick_clock, 33.0), -100.0, 0.0)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(NEAR_RAIN_SCALE, NEAR_RAIN_SCALE))
	draw_texture_rect(_rain_texture,
		Rect2(Vector2((near_x + _board_offset_x) / NEAR_RAIN_SCALE, near_y / NEAR_RAIN_SCALE),
			size / NEAR_RAIN_SCALE + Vector2(200.0, 200.0)), true)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## 黑幕 / 闪电：按当前状态与 counter 选一段曲线，其余情况一律纯黑
func _draw_storm_night() -> void:
	if _state == int(StormState.FLASH_1) and _counter < 300.0:
		if _counter > STORM_FLASH_TIME:
			_draw_storm_flash(_counter - STORM_FLASH_TIME, 255.0)
		else:
			_draw_storm_flash(_counter, FLASH_DIM_AMOUNT)
	elif _state == int(StormState.FLASH_2) and _counter < 300.0:
		_draw_storm_flash(_counter * 0.5, 255.0)
	elif _state == int(StormState.FLASH_3) and _counter < STORM_FLASH_TIME:
		_draw_storm_flash(_counter, 255.0)
	else:
		_fill_except_holes(Color.BLACK)


## 一段闪：先按暗度铺黑，再叠一层从白到透明的亮光
##
## 暗度 = `TodAnimateCurve(150, 0, t, 255 - 亮光上限, 255)` + 抖动：t = 150 时最亮、t = 0 时纯黑；
## 白光 = `TodAnimateCurve(150, 75, t, 亮光上限, 0)`：只有前 0.75 秒有不透明白光。
func _draw_storm_flash(the_time: float, the_max_amount: float) -> void:
	var darkness := _curve(STORM_FLASH_TIME, 0.0, the_time,
		255.0 - the_max_amount, 255.0) + _flicker
	_fill_except_holes(Color(0.0, 0.0, 0.0, clampf(darkness, 0.0, 255.0) / 255.0))
	var light := _curve(STORM_FLASH_TIME, 75.0, the_time, the_max_amount, 0.0)
	_fill_except_holes(Color(1.0, 1.0, 1.0, clampf(light, 0.0, 255.0) / 255.0))


## 铺满整屏，但把 `_holes_provider` 给的矩形挖空（卡槽条 / 铲子 / 菜单要露出来）
##
## 做法：孔的上下沿把画面切成横带，每条横带里再按孔的左右沿切竖块，
## 只画剩下的部分。孔按视口坐标给，这里减掉本节点位置换成本地坐标。
func _fill_except_holes(color: Color) -> void:
	var rect := _full_rect()
	var holes := _local_holes(rect)
	if holes.is_empty():
		draw_rect(rect, color)
		return
	var cuts := PackedFloat32Array([rect.position.y, rect.end.y])
	for hole in holes:
		cuts.append(hole.position.y)
		cuts.append(hole.end.y)
	var sorted := Array(cuts)
	sorted.sort()
	for index in sorted.size() - 1:
		var top: float = sorted[index]
		var bottom: float = sorted[index + 1]
		if bottom - top <= 0.01:
			continue
		var middle := (top + bottom) * 0.5
		var spans: Array[Vector2] = []
		for hole in holes:
			if middle < hole.position.y or middle > hole.end.y:
				continue
			spans.append(Vector2(hole.position.x, hole.end.x))
		spans.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
		var cursor := rect.position.x
		for span in spans:
			if span.x > cursor:
				draw_rect(Rect2(cursor, top, span.x - cursor, bottom - top), color)
			cursor = maxf(cursor, span.y)
		if cursor < rect.end.x:
			draw_rect(Rect2(cursor, top, rect.end.x - cursor, bottom - top), color)


## 把 HUD 给的视口矩形换成本地坐标并裁到画面内（按上沿排序，方便切带）
func _local_holes(rect: Rect2) -> Array[Rect2]:
	var holes: Array[Rect2] = []
	if not _holes_provider.is_valid():
		return holes
	var raw: Variant = _holes_provider.call()
	if not (raw is Array):
		return holes
	for item: Variant in raw:
		if not (item is Rect2):
			continue
		var hole: Rect2 = item
		hole.position -= position
		hole = hole.intersection(rect)
		if hole.size.x <= 0.0 or hole.size.y <= 0.0:
			continue
		holes.append(hole)
	return holes


## 原版 `FillRect(-1000, -1000, 2800, 2600)`：铺得比视口大一圈（本节点已 `clip_contents`）
func _full_rect() -> Rect2:
	return Rect2(Vector2(-1000.0, -1000.0), size + Vector2(2000.0, 2000.0))
#endregion


#region 状态机 / 音效
## counter 归零：挑下一段的长度与状态（原版 `Rand(2) ? 400 : 750` 作随机上限）
func _next_cycle() -> void:
	var upper := 400 if _rng.randi_range(0, 1) == 1 else 750
	_counter = STORM_FLASH_TIME + float(_rng.randi_range(300, upper))
	_state = _rng.randi_range(int(StormState.FLASH_1), int(StormState.FLASH_3))


## 这一帧是否跨过某个 tick 阈值（按帧递减会一次跳 1~2 tick，不能用 ==）
func _crossed(prev: float, value: float) -> bool:
	return prev > value and _counter <= value


## 起雨声：原版 `FOLEY_RAIN` 是循环音效，且带 `MUTE_ON_PAUSE`（暂停时静音）
func _start_rain_audio() -> void:
	var stream := AssetRegistry.get_audio(RAIN_FOLEY)
	if stream == null:
		Log.error("StormWeather：取不到雨声 %s" % RAIN_FOLEY)
		return
	var looped := stream.duplicate() as AudioStream
	if looped is AudioStreamOggVorbis:
		(looped as AudioStreamOggVorbis).loop = true
	_rain_player = SoundManager.play_sfx_looped(looped)
	if _rain_player != null:
		_rain_player.process_mode = Node.PROCESS_MODE_PAUSABLE


## 雷声：原版 `FOLEY_THUNDER`（同时至多一条 / 走音乐音量）。
##
## 原版表里给的音量是 +10 dB，这里按音源原音量播（`volume_db = 0`），免得外放炸耳朵。
func _play_thunder() -> void:
	var stream := AssetRegistry.get_audio(THUNDER_FOLEY)
	if stream == null:
		Log.error("StormWeather：取不到雷声 %s" % THUNDER_FOLEY)
		return
	SoundManager.play_foley(stream)
#endregion


#region 工具
## 原版 `aBoardOffsetX`：棋盘 x > 0 时先 +100 再取整（`(mX + 100) / 100 * -100`）
func _resolve_board_offset(board_x: float) -> float:
	if board_x > 0.0:
		return float(int((board_x + 100.0) / 100.0) * -100)
	return float(int(board_x / 100.0) * -100)


## 原版 `TodAnimateCurve(start, end, age, posStart, posEnd, CURVE_LINEAR)`
func _curve(a_start: float, a_end: float, a_age: float,
		a_pos_start: float, a_pos_end: float) -> float:
	var span := a_end - a_start
	if is_zero_approx(span):
		return a_pos_start
	return lerpf(a_pos_start, a_pos_end, clampf((a_age - a_start) / span, 0.0, 1.0))
#endregion
