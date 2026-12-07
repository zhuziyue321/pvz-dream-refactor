class_name BattleFlowSurvival
extends BattleFlow
## 生存模式的战斗段：**一关多阶（多面旗），旗间不结算**。
##
## 原版 `Board::PickZombieWaves()` 的生存分支：
##   · `mNumWaves = GetNumWavesPerSurvivalStage()`（普通 10 / 困难、无限 20），
##     旗号每阶从 1 重新数，所以进度条每阶只画 1 / 2 面旗；
##   · 每阶最后一波清完**不判胜**：先走 5 秒「更多僵尸即将到来」，
##     再重选卡、换下一阶的出怪表，草坪 / 阳光 / 小推车原样留着；
##   · 守满普通 5 面 / 困难 10 面旗才判胜；无限不封顶（`IsFinalSurvivalStage()` 永假）。
##
## 本类只负责「什么时候进下一阶」与「这一阶清完了」两条；5 秒过场 + 重选卡由宿主
## `BattleScreen.run_survival_stage_interlude()` 演，`BattleEventStartBattle` 在本类
## `is_waiting_next_stage()` 时 await 它，演完再 `start_next_stage()`。

## 一阶清完（非最终阶）：宿主据此播「更多僵尸即将到来」+ 重选卡
signal stage_cleared(stage: int, flags_completed: int, is_final: bool)
## 下一阶已经开表：出怪系统据此重生成计划、HUD 把进度条归零
signal next_stage_started(stage: int, flags_completed: int)

## 普通 / 困难要守住的旗数（与 `SurvivalProgress` 同口径，避免跨层引用）
const NORMAL_FLAGS := 5
const HARD_FLAGS := 10

## 当前阶（0 起；普通 5 阶、困难 5 阶、无限不封顶）
var survival_stage: int = 0
## 每阶波数（普通 10 / 困难、无限 20）
var waves_per_stage: int = 10
## 每阶几面旗（10 波 1 面、20 波 2 面）
var flags_per_stage: int = 1
## 要守住的旗数（0 = 无限）
var flags_required: int = 0
## 是否无限关
var endless: bool = false

## 是否正卡在「这一阶清完、等宿主演过场」的窗口里
var _waiting_next_stage := false


## 关卡参数灌进来（`BattleLevel.configure_flow()` 在 `setup()` 之后调）
func configure_survival(level_def: BattleLevel) -> void:
	waves_per_stage = maxi(level_def.survival_waves_per_stage, 1)
	wave_count = waves_per_stage
	flags_per_stage = maxi(floori(float(waves_per_stage) / float(FLAG_WAVE_EVERY)), 1)
	flags_required = maxi(level_def.survival_flags, 0)
	endless = flags_required <= 0
	survival_stage = 0
	_waiting_next_stage = false
	## 原版生存每面旗都只是「大波」，不出 `REANIM_FINAL_WAVE` 大字
	use_final_wave_banner = false
	Log.info("生存流程：%s 阶 × %d 波（每阶 %d 面旗，共需 %d 面）"
		% ["无限" if endless else "有限", waves_per_stage, flags_per_stage, flags_required])


## 这一阶清完后是否整关结束（原版 `IsFinalSurvivalStage()`）
func is_final_stage() -> bool:
	if endless:
		return false
	return (survival_stage + 1) * flags_per_stage >= flags_required


## 当前「已守住」的旗数（原版 `Board::GetSurvivalFlagsCompleted()`）
##
## 原版 = `阶数 × 每阶波数 ÷ 10 + 本阶已发波数 ÷ 10`，并且在本阶刚刷出旗帜波、
## 还没打完时先扣掉那一面（`IsFlagWave(mCurrentWave - 1)` 的边界）——
## 所以打输在半阶里只记到「整面」的旗，不会把正在打的那阶整段算进去。
func get_flags_completed() -> int:
	var base := int(float(survival_stage * waves_per_stage) / float(FLAG_WAVE_EVERY))
	var current := wave
	if not _waiting_next_stage and phase != Phase.WIN and is_flag_wave(current):
		current = maxi(current - 1, 0)
	return base + int(float(current) / float(FLAG_WAVE_EVERY))


## 是否卡在阶间过场里（宿主演完 → `start_next_stage()`）
func is_waiting_next_stage() -> bool:
	return _waiting_next_stage


## 清场判定：非最终阶只发 `stage_cleared`，最终阶才真正 WIN
func notify_battle_cleared() -> void:
	if phase != Phase.BATTLE or not all_waves_are_spawned or _waiting_next_stage:
		return
	if is_final_stage():
		super.notify_battle_cleared()
		return
	_waiting_next_stage = true
	Log.info("生存流程：第 %d 阶守住（共 %d 面旗）" % [survival_stage + 1, get_flags_completed()])
	stage_cleared.emit(survival_stage, get_flags_completed(), false)


## 阶间过场结束：进下一阶，重置波号与倒计时（首波仍 18 秒，与原版一致）
##
## 出怪计划在 `next_stage_started` 里重生成（宿主接），所以这里先发信号再继续计时。
func start_next_stage() -> void:
	if not _waiting_next_stage:
		return
	_waiting_next_stage = false
	survival_stage += 1
	wave = 0
	all_waves_are_spawned = false
	_huge_wave_left = 0.0
	_final_wave_sound_left = 0.0
	_health_to_next_wave = -1
	_wave_health_start = 0
	_countdown = FIRST_WAVE_DELAY_SECONDS
	_countdown_start = _countdown
	Log.info("生存流程：进入第 %d 阶（已守 %d 面旗）"
		% [survival_stage + 1, get_flags_completed()])
	next_stage_started.emit(survival_stage, get_flags_completed())


## 阶间过场期间不数波（场上没有僵尸，等宿主演完再继续）
func advance(delta: float) -> void:
	if _waiting_next_stage:
		return
	super.advance(delta)
