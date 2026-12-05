class_name BattleFlow
extends RefCounted
## 一关的**战斗段**：开打 → 按原版节奏发波 → 胜利 / 失败。
##
## **只管战斗段**：入场 / 选卡 / 演出由关卡脚本的 `run_flow()` 编排（见 `BattleLevel` 与
## `timeline/`），本类只被 `BattleEventStartBattle` 当一段执行器用。Dream 里这一段由
## `LevelTimelineEventStartBattle` 轮询出怪管理器，本作把「什么时候发波」收在同一个类里，
## 好处是节奏可以按 id 整体替换（`BattleFlows` 表）。
##
## **流程写在代码里，不是配置文件**：这是《植物大战僵尸》一关的时序本身
## （原版 `Board::UpdateZombieSpawning()`），所以它是一份可继承的 `.gd`：
## 模组要改节奏就注册自己的流程实现（见 `BattleFlows`）。
##
## 本类只回答「什么时候发生什么」，**不碰任何节点 / 贴图 / 实体**：
##   · 表现层订阅信号自己播（阶段提示、旗帜、胜负画面、音效）；
##   · 出怪系统订阅 `wave_started` 生成僵尸，清完一波后调 `notify_battle_cleared()`；
##   · 开打由流程事件调 `start_battle()`；
##   · 阳光、卡片、植物、僵尸的状态各自归自己的系统，这里一概不存。
##
## **波长的推进方式照原版逐 tick 走**（100 tick = 1 秒，`advance()` 把帧间隔折算成 tick），
## 因为原版的提前发波判据全是 tick 级的整数比较（`== 5` / `> 200` / 已过 400 tick）：
##   · 首波 `ZOMBIE_COUNTDOWN_FIRST_WAVE` = 1800 tick = 18 秒（关卡可覆盖，1-2 首周目 50 秒）；
##   · 普通波 `ZOMBIE_COUNTDOWN` = 2500 + rand(0, 600) tick = 25~31 秒；
##   · **提前发波**：本波剩余总血量 ≤ 上一波开波时掷出的 0.5~0.65 倍（且间隔已过 400 tick）
##     → 倒计时直接压到 200 tick = 2 秒；本波清光（血量 0）同样算；
##   · **旗帜波**：倒计时剩 5 tick 时进 `HUGE_WAVE_COUNTDOWN` = 750 tick = 7.5 秒的
##     「一大群僵尸即将来袭」倒计时，走完才发波；
##   · 倒计时剩 5 tick 时预告（原版 `Board::NextWaveComing()`：首波 AWOOGA / 旗帜波 SIREN），
##     最后一波插 `REANIM_FINAL_WAVE` 并在 60 tick 后播 `finalwave`。
##
## 「本波还剩多少血」不在本类里算：原版问 `Board::TotalZombiesHealthInWave()`，
## 本作由 `BattleManager` 注入 `set_wave_health_provider()`（没注入就只按固定倒计时走）。
##
## 每 10 波一个旗帜波（原版 `mCurrentWave % 10 == 0`）。

## 战斗段阶段
enum Phase {
	IDLE,		## 还没开打
	BATTLE,		## 战斗中：首波倒计时 + 逐波刷新
	WIN,		## 最后一波清完
	LOSE,		## 僵尸进屋
}

## 阶段变化（表现层据此切提示 / 相机 / 卡片栏）
signal phase_changed(phase: int, previous: int)
## 发一波僵尸：wave 从 1 起，is_flag 表示这一波插旗
signal wave_started(wave: int, total: int, is_flag: bool)
## 最后一波已经发完（之后只等清场）
signal all_waves_spawned()
## 旗帜波前 7.5 秒（原版 `mHugeWaveCountDown = 750`）：表现层此时出「一大群僵尸即将来袭」
signal huge_wave_incoming(wave: int)
## 大波警报音（原版大波倒计时走到 725 tick 时播 `SOUND_HUGE_WAVE`）
signal huge_wave_sound()
## 一波即将到来（原版 `Board::NextWaveComing()`）：首波放 AWOOGA、旗帜波放 SIREN
signal next_wave_coming(wave: int, is_flag: bool)
## 最后一波的大字（原版 `REANIM_FINAL_WAVE`，在发波前 5 tick 就出）
signal final_wave_incoming()
## 最后一波的音效（原版 `mFinalWaveSoundCounter`：大字出现后 60 tick）
signal final_wave_sound()
## 关卡结束
signal finished(won: bool)

## 原版 `ZOMBIE_COUNTDOWN_FIRST_WAVE`（tick）
const ZOMBIE_COUNTDOWN_FIRST_WAVE := 1800
## 原版 `ZOMBIE_COUNTDOWN`（tick）
const ZOMBIE_COUNTDOWN := 2500
## 原版 `ZOMBIE_COUNTDOWN_RANGE`（tick）
const ZOMBIE_COUNTDOWN_RANGE := 600
## 原版 `ZOMBIE_COUNTDOWN_BEFORE_FLAG`（tick）= 45 秒
##
## 冒险模式**不用**它：原版只在坚果保龄球 / Last Stand 发完旗帜波后拿它当间隔；
## 冒险里旗帜波前的大波预告走 `HUGE_WAVE_COUNTDOWN`，前后间隔仍是 25~31 秒。
const ZOMBIE_COUNTDOWN_BEFORE_FLAG := 4500
## 原版 `mHugeWaveCountDown = 750`：旗帜波前的「一大群僵尸即将来袭」倒计时（tick）
const HUGE_WAVE_COUNTDOWN := 750
## 原版大波倒计时走到这里播 `SOUND_HUGE_WAVE`
const HUGE_WAVE_SOUND_TICK := 725
## 原版倒计时剩这么多 tick 时预告下一波（`Board::NextWaveComing()`）
const NEXT_WAVE_COMING_TICK := 5
## 提前发波后倒计时压到的下限（原版 `mZombieCountDown = 200`）
const SKIP_WAVE_FLOOR_TICKS := 200
## 提前发波至少要走过多少 tick（原版 `mZombieCountDownStart - mZombieCountDown > 400`）
const SKIP_WAVE_AFTER_TICKS := 400
## 最后一波大字出现后多久播音效（原版 `mFinalWaveSoundCounter = 60`）
const FINAL_WAVE_SOUND_DELAY_TICKS := 60
## 下一波血量门槛的掷骰区间（原版 `RandRangeFloat(0.5f, 0.65f)`）
const HEALTH_TO_NEXT_WAVE_MIN := 0.5
const HEALTH_TO_NEXT_WAVE_MAX := 0.65
## 原版逻辑时钟：100 tick = 1 秒
const TICKS_PER_SECOND := 100.0
## 每几波插一面旗（原版 `GetNumWavesPerFlag()` 的默认值）
const FLAG_WAVE_EVERY := 10
## 单次 `advance()` 最多推进多少 tick（掉帧 / 断点续跑时别一口气冲掉好几波）
const MAX_TICKS_PER_ADVANCE := 100
## 存档阶段版本：`to_dict` 写、`restore` 读。
## v1 = 流程化前的 6 阶段（IDLE/INTRO/CHOOSE_CARDS/BATTLE/WIN/LOSE），
## v2 = 只保留战斗段的 4 阶段（IDLE/BATTLE/WIN/LOSE）—— 入场与选卡已归流程事件。
const PHASE_VERSION := 2

## 当前阶段
var phase: Phase = Phase.IDLE
## 本关所属场景（只读；流程不依赖它，留着给表现层与日志）
var scene: BattleSceneSetting = null
## 冒险关卡序号（1-1 = 1 …… 5-10 = 50）；其它模式可为 0
var level: int = 0
## 周目（1 = 首周目）
var round: int = 1
## 总波数
var wave_count: int = 10
## 已发波数（0 = 还没发第一波；也是下一波的 1 起波号）
var wave: int = 0
## 首波延迟（秒）
var first_wave_delay: float = float(ZOMBIE_COUNTDOWN_FIRST_WAVE) / TICKS_PER_SECOND
## 战斗已进行时长（秒，只在 BATTLE 阶段累加）
var elapsed: float = 0.0
## 最后一波是否已经发完
var all_waves_are_spawned: bool = false

## 距下一波还有多少 tick（原版 `mZombieCountDown`）；IDLE / 胜负阶段不用
var _countdown_ticks: int = 0
## 本次间隔开始时是多少 tick（原版 `mZombieCountDownStart`，提前发波判据用）
var _countdown_start_ticks: int = 0
## 大波倒计时（原版 `mHugeWaveCountDown`；> 0 期间正常倒计时冻结）
var _huge_wave_ticks: int = 0
## 最后一波音效倒计时（原版 `mFinalWaveSoundCounter`）
var _final_wave_sound_ticks: int = 0
## 本波开波时的总血量（原版 `mZombieHealthWaveStart`）
var _wave_health_start: int = 0
## 提前发波的血量门槛（原版 `mZombieHealthToNextWave`；-1 = 还没掷过）
var _health_to_next_wave: int = -1
## 帧间隔攒下来的零头 tick
var _tick_accum: float = 0.0
## 血量门槛随机（原版 `RandRangeFloat`）
var _rng := RandomNumberGenerator.new()
## 「某一波现在还剩多少血」的查询口（原版 `Board::TotalZombiesHealthInWave()`）
var _wave_health_provider := Callable()


## 配好一关（不开始）：场景 / 关卡序号 / 周目 / 波数 / 首波延迟
func setup(scene_setting: BattleSceneSetting, level_number: int, round_number: int,
		waves: int, first_delay: float) -> void:
	scene = scene_setting
	level = level_number
	round = round_number
	wave_count = maxi(waves, 1)
	first_wave_delay = maxf(first_delay, 0.0)
	_rng.randomize()
	wave = 0
	elapsed = 0.0
	_countdown_ticks = 0
	_countdown_start_ticks = 0
	_huge_wave_ticks = 0
	_final_wave_sound_ticks = 0
	_wave_health_start = 0
	_health_to_next_wave = -1
	_tick_accum = 0.0
	all_waves_are_spawned = false
	_set_phase(Phase.IDLE)


## 注入「某一波还剩多少血」的查询口（原版 `Board::TotalZombiesHealthInWave()`）
##
## 参数是 1 起的波号（与 `wave_started` 同口径）；由 `BattleManager` 在 `setup()` 时接上。
## 不注入也能跑，只是没有「清得快就提前发下一波」这一条（全程按固定倒计时）。
func set_wave_health_provider(provider: Callable) -> void:
	_wave_health_provider = provider


## 开打：从 IDLE 切到 BATTLE，开始首波倒计时。
##
## 入场 / 选卡不在这里 —— 它们由关卡流程的事件表达（`BattleEventShowZombie` /
## `BattleEventChooseCard`），本类只接「战斗段」。
func start_battle() -> void:
	if phase != Phase.IDLE:
		Log.warn("BattleFlow：流程已在 %d 阶段，重复 start_battle 被忽略" % int(phase))
		return
	_countdown_ticks = maxi(roundi(first_wave_delay * TICKS_PER_SECOND), 0)
	_countdown_start_ticks = _countdown_ticks
	_tick_accum = 0.0
	_set_phase(Phase.BATTLE)


## 每帧推进（由 `BattleEventStartBattle` 在循环里调；暂停时不要调）
##
## 帧间隔折成 tick 再逐个走：原版的提前发波 / 大波预告都是 tick 级整数判据，
## 换成浮点秒会在 `== 5` 这一步上漏触发。
func advance(delta: float) -> void:
	if delta <= 0.0 or phase != Phase.BATTLE:
		return
	elapsed += delta
	_tick_accum += delta * TICKS_PER_SECOND
	var ticks := floori(_tick_accum)
	if ticks <= 0:
		return
	_tick_accum -= float(ticks)
	for _i in range(mini(ticks, MAX_TICKS_PER_ADVANCE)):
		_step_tick()


## 最后一波已清场（出怪 / 僵尸系统确认场上没有存活僵尸后调）
func notify_battle_cleared() -> void:
	if phase != Phase.BATTLE:
		return
	if not all_waves_are_spawned:
		return
	_set_phase(Phase.WIN)
	finished.emit(true)


## 有僵尸进屋（原版 `mBoard->ZombiesWon()`）：立即失败
func notify_house_reached() -> void:
	if phase != Phase.BATTLE:
		return
	_set_phase(Phase.LOSE)
	finished.emit(false)


## 流程是否还在进行（只有战斗段算「进行中」，存档快照只在这一段有效）
func is_running() -> bool:
	return phase == Phase.BATTLE


## 是否已经分出胜负
func is_finished() -> bool:
	return phase == Phase.WIN or phase == Phase.LOSE


## 本关几波一面旗（原版 `Board::GetNumWavesPerFlag()`）
##
## 首周目且整关不足 10 波时，整关只算一面旗（1-2 的 6 波、1-3 的 8 波都是第 6 / 8 波插旗）；
## 其余每 10 波一面旗。二周目加过波后一律走 10。
func get_waves_per_flag() -> int:
	if round <= 1 and wave_count < FLAG_WAVE_EVERY:
		return maxi(wave_count, 1)
	return FLAG_WAVE_EVERY


## 这一波（1 起）是否是旗帜波（原版 `Board::IsFlagWave()`）
##
## 原版首周目 1-1 永远没有旗帜波；其余按 `get_waves_per_flag()` 取余。
func is_flag_wave(wave_index: int) -> bool:
	if wave_index <= 0:
		return false
	if round <= 1 and level == 1:
		return false
	var waves_per_flag := get_waves_per_flag()
	if waves_per_flag <= 0:
		return false
	return wave_index % waves_per_flag == 0


## 已发波数 / 总波数（0~1，进度条用）
func get_progress() -> float:
	return clampf(float(wave) / float(maxi(wave_count, 1)), 0.0, 1.0)


## 下一波还要等多少秒（UI 的「僵尸即将到来」提示用）
func get_countdown() -> float:
	return float(maxi(_countdown_ticks, 0)) / TICKS_PER_SECOND


## 大波倒计时还剩多少秒（0 = 没有大波预告在进行）
func get_huge_wave_countdown() -> float:
	return float(maxi(_huge_wave_ticks, 0)) / TICKS_PER_SECOND


#region 存档（冒险模式的关卡内续玩）
## 序列化为可直接进 JSON 的字典；只存流程自己的状态，实体状态归各自的系统
func to_dict() -> Dictionary:
	return {
		"phase_version": PHASE_VERSION,
		"level": level,
		"round": round,
		"phase": int(phase),
		"wave": wave,
		"wave_count": wave_count,
		"first_wave_delay": first_wave_delay,
		"countdown_ticks": _countdown_ticks,
		"countdown_start_ticks": _countdown_start_ticks,
		"huge_wave_ticks": _huge_wave_ticks,
		"final_wave_sound_ticks": _final_wave_sound_ticks,
		"wave_health_start": _wave_health_start,
		"health_to_next_wave": _health_to_next_wave,
		"elapsed": elapsed,
		"all_waves_spawned": all_waves_are_spawned,
	}


## 从存档恢复（读档后由 `BattleEventStartBattle` 接着 `advance()`）；
## 数据不合法返回 false 并保持原状
func restore(state: Dictionary) -> bool:
	var restored_level := int(state.get("level", 0))
	var restored_waves := int(state.get("wave_count", 0))
	if restored_level <= 0 or restored_waves <= 0:
		Log.error("BattleFlow.restore：存档缺少 level / wave_count，恢复被拒绝")
		return false
	if restored_level != level:
		Log.error("BattleFlow.restore：存档关卡 %d 与当前关卡 %d 不符，恢复被拒绝"
			% [restored_level, level])
		return false
	var restored_round := int(state.get("round", round))
	if restored_round != round:
		Log.error("BattleFlow.restore：存档周目 %d 与当前周目 %d 不符，恢复被拒绝"
			% [restored_round, round])
		return false
	var restored_phase := _migrate_phase(int(state.get("phase", Phase.BATTLE)),
		int(state.get("phase_version", 1)))
	if restored_phase == Phase.IDLE:
		## 只会在「存档没写阶段」这类脏数据上出现；战斗段快照一律按进行中处理
		restored_phase = Phase.BATTLE
	if restored_phase == Phase.WIN or restored_phase == Phase.LOSE:
		Log.error("BattleFlow.restore：存档已是胜负状态（%d），恢复被拒绝" % int(restored_phase))
		return false
	wave_count = restored_waves
	wave = clampi(int(state.get("wave", 0)), 0, wave_count)
	first_wave_delay = maxf(float(state.get("first_wave_delay", first_wave_delay)), 0.0)
	_countdown_ticks = _restore_countdown_ticks(state)
	_countdown_start_ticks = maxi(
		int(state.get("countdown_start_ticks", _countdown_ticks)), _countdown_ticks)
	_huge_wave_ticks = clampi(int(state.get("huge_wave_ticks", 0)), 0, HUGE_WAVE_COUNTDOWN)
	_final_wave_sound_ticks = clampi(
		int(state.get("final_wave_sound_ticks", 0)), 0, FINAL_WAVE_SOUND_DELAY_TICKS)
	_wave_health_start = maxi(int(state.get("wave_health_start", 0)), 0)
	_health_to_next_wave = int(state.get("health_to_next_wave", -1))
	_tick_accum = 0.0
	elapsed = maxf(float(state.get("elapsed", 0.0)), 0.0)
	all_waves_are_spawned = bool(state.get("all_waves_spawned", wave >= wave_count))
	_set_phase(restored_phase)
	return true


## 倒计时读档：新档存 tick，旧档（只存秒）按 100 tick/秒 折算
func _restore_countdown_ticks(state: Dictionary) -> int:
	if state.has("countdown_ticks"):
		return maxi(int(state.get("countdown_ticks", 0)), 0)
	return maxi(roundi(float(state.get("countdown", 0.0)) * TICKS_PER_SECOND), 0)


## 存档阶段 → 现枚举。旧档（v1）的入场 / 选卡一律落到 BATTLE ——
## 那两个阶段现在是流程事件，不该再出现在战斗段里。
func _migrate_phase(raw: int, version: int) -> Phase:
	if version < PHASE_VERSION:
		match raw:
			4:
				return Phase.WIN
			5:
				return Phase.LOSE
			_:
				return Phase.BATTLE
	match raw:
		0:
			return Phase.IDLE
		2:
			return Phase.WIN
		3:
			return Phase.LOSE
		_:
			return Phase.BATTLE
#endregion


#region 内部
func _set_phase(next: Phase) -> void:
	if phase == next:
		return
	var previous := phase
	phase = next
	phase_changed.emit(int(phase), int(previous))


## 推进一 tick（原版 `Board::UpdateZombieSpawning()` 的顺序）
func _step_tick() -> void:
	if _final_wave_sound_ticks > 0:
		_final_wave_sound_ticks -= 1
		if _final_wave_sound_ticks == 0:
			final_wave_sound.emit()
	## 大波倒计时期间正常倒计时冻结（原版在这里 return，一秒也不漏）
	if _huge_wave_ticks > 0:
		_huge_wave_ticks -= 1
		if _huge_wave_ticks == 0:
			_next_wave_coming()
			_countdown_ticks = 1
		elif _huge_wave_ticks == HUGE_WAVE_SOUND_TICK:
			huge_wave_sound.emit()
		return
	if all_waves_are_spawned:
		return
	_countdown_ticks -= 1
	_apply_wave_skip()
	if _countdown_ticks == NEXT_WAVE_COMING_TICK:
		if is_flag_wave(wave + 1):
			_huge_wave_ticks = HUGE_WAVE_COUNTDOWN
			huge_wave_incoming.emit(wave + 1)
			return
		_next_wave_coming()
	if _countdown_ticks <= 0:
		_spawn_next_wave()


## 提前发波（原版 `canSkipWave`）：本波已经打残 / 打光，倒计时压到 200 tick
##
## 原版判据：
##   `mZombieCountDown > 200 && mZombieCountDownStart - mZombieCountDown > 400 &&
##    (本波血量 <= 门槛 && 下一波不是旗帜波 || 本波血量 <= 0)`
## 其中「`mZombieHealthToNextWave == 0` 且是最后一波」那条在原版里恒为假（笔误），不抄。
func _apply_wave_skip() -> void:
	if not _wave_health_provider.is_valid() or wave <= 0:
		return
	if _countdown_ticks <= SKIP_WAVE_FLOOR_TICKS:
		return
	if _countdown_start_ticks - _countdown_ticks <= SKIP_WAVE_AFTER_TICKS:
		return
	if is_flag_wave(wave + 1):
		return
	var current_health := int(_wave_health_provider.call(wave))
	if current_health > maxi(_health_to_next_wave, 0):
		return
	_countdown_ticks = SKIP_WAVE_FLOOR_TICKS


## 原版 `Board::NextWaveComing()`：最后一波大字 + 首波 / 旗帜波预告
func _next_wave_coming() -> void:
	var next_wave := wave + 1
	if next_wave == wave_count:
		_final_wave_sound_ticks = FINAL_WAVE_SOUND_DELAY_TICKS
		final_wave_incoming.emit()
	next_wave_coming.emit(next_wave, is_flag_wave(next_wave))


## 发下一波；发完最后一波后倒计时冻结（原版 `mCurrentWave == mNumWaves` 早退）
##
## 血量门槛按**这一波开波后的总血量**掷：出怪系统在 `wave_started` 里同步把僵尸放进场，
## 所以 emit 返回时血量已经算得出来（原版也是先 `SpawnZombieWave()` 再统计）。
func _spawn_next_wave() -> void:
	wave += 1
	var is_flag := is_flag_wave(wave)
	wave_started.emit(wave, wave_count, is_flag)
	if wave >= wave_count:
		all_waves_are_spawned = true
		_countdown_ticks = 0
		all_waves_spawned.emit()
		return
	_wave_health_start = _query_wave_health(wave)
	var ratio := _rng.randf_range(HEALTH_TO_NEXT_WAVE_MIN, HEALTH_TO_NEXT_WAVE_MAX)
	_health_to_next_wave = roundi(ratio * float(_wave_health_start))
	_countdown_ticks = ZOMBIE_COUNTDOWN + _rng.randi_range(0, ZOMBIE_COUNTDOWN_RANGE)
	_countdown_start_ticks = _countdown_ticks


func _query_wave_health(wave_number: int) -> int:
	if not _wave_health_provider.is_valid():
		return 0
	return int(_wave_health_provider.call(wave_number))
#endregion
