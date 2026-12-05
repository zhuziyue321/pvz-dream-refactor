class_name BattleFlow
extends RefCounted
## 一关的战斗流程：入场 → 选卡 → 战斗（按原版节奏发波） → 胜利 / 失败。
##
## **流程写在代码里，不是配置文件**：这是《植物大战僵尸》一关的时序本身
## （原版 `Board::Update` 的僵尸倒计时 + `LawnApp::UpdatePlayerProfileForFinishingLevel` 的结算），
## 所以它是一份可继承的 `.gd`：模组要改节奏就注册自己的流程实现（见 `BattleFlows`）。
##
## 本类只回答「什么时候发生什么」，**不碰任何节点 / 贴图 / 实体**：
##   · 表现层订阅信号自己播（阶段提示、旗帜、胜负画面）；
##   · 出怪系统订阅 `wave_started` 生成僵尸，清完一波后调 `notify_battle_cleared()`；
##   · 进场 / 选卡完成由宿主调 `begin()` / `choose_cards_done()`；
##   · 阳光、卡片、植物、僵尸的状态各自归自己的系统，这里一概不存。
##
## 时序常量逐项对齐 `stabledecompile-master/GameConstants.h`（原版 100 tick = 1 秒）：
##   ZOMBIE_COUNTDOWN_FIRST_WAVE = 1800 tick = 18 秒（关卡可覆盖，1-2 原版是 5000 tick = 50 秒）
##   ZOMBIE_COUNTDOWN = 2500 tick = 25 秒，加 rand(0, 600) tick = 0~6 秒
##   ZOMBIE_COUNTDOWN_BEFORE_FLAG = 4500 tick = 45 秒（下一波是旗帜波时）
## 每 10 波一个旗帜波（原版 `mCurrentWave % 10 == 0`）。

## 关卡阶段
enum Phase {
	IDLE,			## 还没开始
	INTRO,			## 入场：相机看僵尸 / 关卡开场白
	CHOOSE_CARDS,	## 选卡（不能选卡的关卡由宿主直接跳过）
	BATTLE,			## 战斗中：首波倒计时 + 逐波刷新
	WIN,			## 最后一波清完
	LOSE,			## 僵尸进屋
}

## 阶段变化（表现层据此切提示 / 相机 / 卡片栏）
signal phase_changed(phase: int, previous: int)
## 发一波僵尸：wave 从 1 起，is_flag 表示这一波插旗
signal wave_started(wave: int, total: int, is_flag: bool)
## 最后一波已经发完（之后只等清场）
signal all_waves_spawned
## 关卡结束
signal finished(won: bool)

## 入场最长时长（秒）。原版由关卡流程的相机事件决定，这里只给「不卡死」的兜底
const INTRO_DURATION := 1.0
## 原版 `ZOMBIE_COUNTDOWN_FIRST_WAVE`（tick）
const ZOMBIE_COUNTDOWN_FIRST_WAVE := 1800
## 原版 `ZOMBIE_COUNTDOWN`（tick）
const ZOMBIE_COUNTDOWN := 2500
## 原版 `ZOMBIE_COUNTDOWN_RANGE`（tick）
const ZOMBIE_COUNTDOWN_RANGE := 600
## 原版 `ZOMBIE_COUNTDOWN_BEFORE_FLAG`（tick）
const ZOMBIE_COUNTDOWN_BEFORE_FLAG := 4500
## 原版逻辑时钟：100 tick = 1 秒
const TICKS_PER_SECOND := 100.0
## 每几波插一面旗（原版 `mCurrentWave % 10 == 0`）
const FLAG_WAVE_EVERY := 10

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
## 已发波数（0 = 还没发第一波）
var wave: int = 0
## 首波延迟（秒）
var first_wave_delay: float = float(ZOMBIE_COUNTDOWN_FIRST_WAVE) / TICKS_PER_SECOND
## 战斗已进行时长（秒，只在 BATTLE 阶段累加）
var elapsed: float = 0.0
## 最后一波是否已经发完
var all_waves_are_spawned: bool = false

## 下一波的倒计时（秒）；INTRO / CHOOSE 阶段不用
var _countdown: float = 0.0
## 入场剩余时长
var _intro_left: float = 0.0
## 波间隔随机（原版 `Rand(ZOMBIE_COUNTDOWN_RANGE)`；0.01 秒取整见 `_next_wave_interval()`）
var _rng := RandomNumberGenerator.new()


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
	_countdown = 0.0
	_intro_left = 0.0
	all_waves_are_spawned = false
	_set_phase(Phase.IDLE)


## 开始：进入入场阶段（原生 `begin()` 只切状态，真正的推进靠宿主每帧调 `advance()`）
func begin() -> void:
	if phase != Phase.IDLE:
		Log.warn("BattleFlow：流程已在 %d 阶段，重复 begin 被忽略" % int(phase))
		return
	_intro_left = INTRO_DURATION
	_set_phase(Phase.INTRO)


## 每帧推进（宿主在 `_process` / 定时器里调；暂停时不要调）
func advance(delta: float) -> void:
	if delta <= 0.0:
		return
	match phase:
		Phase.INTRO:
			_intro_left -= delta
			if _intro_left <= 0.0:
				_enter_choose_cards()
		Phase.BATTLE:
			elapsed += delta
			if all_waves_are_spawned:
				return
			_countdown -= delta
			if _countdown <= 0.0:
				_spawn_next_wave()


## 选卡完成（宿主在玩家点「一起摇滚吧」之后调）；不能选卡的关卡调 `skip_choose_cards()`
func choose_cards_done() -> void:
	if phase != Phase.CHOOSE_CARDS:
		Log.warn("BattleFlow：不在选卡阶段（当前 %d），选卡完成被忽略" % int(phase))
		return
	_enter_battle()


## 跳过选卡（传送带 / 全锁卡槽的关卡）
func skip_choose_cards() -> void:
	if phase == Phase.INTRO:
		_enter_battle()
		return
	choose_cards_done()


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


## 流程是否还在进行（含入场 / 选卡）
func is_running() -> bool:
	return phase == Phase.INTRO or phase == Phase.CHOOSE_CARDS or phase == Phase.BATTLE


## 是否已经分出胜负
func is_finished() -> bool:
	return phase == Phase.WIN or phase == Phase.LOSE


## 这一波是否是旗帜波（每 10 波；原版 `mCurrentWave % 10 == 0` 且从 1 起）
func is_flag_wave(wave_index: int) -> bool:
	return wave_index > 0 and wave_index % FLAG_WAVE_EVERY == 0


## 已发波数 / 总波数（0~1，进度条用）
func get_progress() -> float:
	return clampf(float(wave) / float(maxi(wave_count, 1)), 0.0, 1.0)


## 下一波还要等多少秒（UI 的「僵尸即将到来」提示用）
func get_countdown() -> float:
	return maxf(_countdown, 0.0)


#region 存档（冒险模式的关卡内续玩）
## 序列化为可直接进 JSON 的字典；只存流程自己的状态，实体状态归各自的系统
func to_dict() -> Dictionary:
	return {
		"level": level,
		"round": round,
		"phase": int(phase),
		"wave": wave,
		"wave_count": wave_count,
		"first_wave_delay": first_wave_delay,
		"countdown": _countdown,
		"elapsed": elapsed,
		"all_waves_spawned": all_waves_are_spawned,
	}


## 从存档恢复（读档后由宿主接着 `advance()`）；数据不合法返回 false 并保持原状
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
	var restored_phase := clampi(int(state.get("phase", Phase.BATTLE)),
		int(Phase.INTRO), int(Phase.LOSE))
	wave_count = restored_waves
	wave = clampi(int(state.get("wave", 0)), 0, wave_count)
	first_wave_delay = maxf(float(state.get("first_wave_delay", first_wave_delay)), 0.0)
	_countdown = maxf(float(state.get("countdown", 0.0)), 0.0)
	elapsed = maxf(float(state.get("elapsed", 0.0)), 0.0)
	all_waves_are_spawned = bool(state.get("all_waves_spawned", wave >= wave_count))
	_set_phase(restored_phase)
	return true
#endregion


#region 内部
func _set_phase(next: Phase) -> void:
	if phase == next:
		return
	var previous := phase
	phase = next
	phase_changed.emit(int(phase), int(previous))


## 入场结束：能选卡就进选卡，不能选卡直接开战（`can_choose` 由宿主判断后调 skip）
func _enter_choose_cards() -> void:
	_set_phase(Phase.CHOOSE_CARDS)


func _enter_battle() -> void:
	_countdown = first_wave_delay
	_set_phase(Phase.BATTLE)


## 发下一波；发完最后一波后只等清场
func _spawn_next_wave() -> void:
	wave += 1
	wave_started.emit(wave, wave_count, is_flag_wave(wave))
	if wave >= wave_count:
		all_waves_are_spawned = true
		all_waves_spawned.emit()
		return
	_countdown = _next_wave_interval()


## 下一波前的等待：旗帜波前 45 秒，普通波 25.00~31.00 秒（按 0.01 秒取整）
func _next_wave_interval() -> float:
	if is_flag_wave(wave + 1):
		return float(ZOMBIE_COUNTDOWN_BEFORE_FLAG) / TICKS_PER_SECOND
	var ticks := ZOMBIE_COUNTDOWN + _rng.randi_range(0, ZOMBIE_COUNTDOWN_RANGE)
	return roundf(float(ticks) / TICKS_PER_SECOND * 100.0) / 100.0
#endregion
