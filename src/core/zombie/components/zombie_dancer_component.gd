class_name ZombieDancerComponent
extends Node
## 舞王僵尸：照原版 `Zombie::UpdateZombieDancer()` / `SummonBackupDancers()`。
##
## 时间轴（100 tick/s）：
##
##   · 入场 `DANCING_IN`：太空步 3.0~3.12 秒，速度 0.5（原版 `mVelX = 0.5`），
##     期间一直往左走；
##   · 指天 `SNAPPING_FINGERS[_WITH_LIGHT]`：播 `anim_point`（一次停住），播完召唤 4 只伴舞，
##     再定格 2 秒（原版 `mPhaseCounter = 200`）；
##   · 舞蹈循环 `DANCING_LEFT`：4.6 秒一圈（23 帧 × 20 tick）。第 0~11、22 帧走 `anim_walk`
##     （这 2.6 秒全组前进），第 12~21 帧举 `anim_armraise`（这 2 秒全组站住）；
##   · 伴舞缺员时每 1 秒检查一次，正好走到第 12 帧、且 x < 700 才再指天补人
##     （原版 `mSummonCounter = 100` + `GetDancerFrame() == 12`）。
##
## 走路仍由 `_ground` 轨道推进：`play_dance_walk()` 播 `walk`，`can_walk()` 因 `_motion_hold`
## 在举手段为 false；伴舞的停 / 走由本组件统一发 `set_motion_hold()`，与原版
## 「任意一只伴舞不在走，全组都停」一致。

enum Phase {
	ENTERING,
	POINTING,
	HOLDING,
	DANCING,
}

## 原版 `mPhaseCounter = 300 + Rand(12)` tick
const ENTER_SECONDS := 3.0
const ENTER_RANDOM_SECONDS := 0.12
## 入场时的固定速度（原版 `ZombieInitialize()` 的 `mVelX = 0.5`；指天后才 `PickRandomSpeed()` 到 0.45）
const ENTER_SPEED := 0.5
## 原版召唤后的 `mPhaseCounter = 200`
const HOLD_SECONDS := 2.0
## 原版 `GetDancerFrame()`：23 帧、每帧 20 tick
const DANCE_FRAME_SECONDS := 0.2
const DANCE_FRAMES := 23
const DANCE_CYCLE_SECONDS := DANCE_FRAME_SECONDS * DANCE_FRAMES
## `GetDancerPhase()`：`aFrame <= 11` 或 `> 21` 是走，12~21 是举手
const WALK_LAST_FRAME := 11
const RAISE_LAST_FRAME := 21
## 原版 `mSummonCounter = 100`：缺人后 1 秒再找第 12 帧
const SUMMON_RETRY_SECONDS := 1.0
## 没踩到第 12 帧时下一 tick 再看（原版 `mSummonCounter = 1`）
const SUMMON_TICK_SECONDS := 0.01
## 原版 `mPosX < 700` 才补人
const SUMMON_MAX_X := 700.0
## 伴舞编号 → 相对舞王的行 / x（原版 `SummonBackupDancers()`）
const BACKUP_ROW_OFFSETS: Array[int] = [-1, 1, 0, 0]
const BACKUP_X_OFFSETS: Array[float] = [0.0, 0.0, -100.0, 100.0]
## 原版 `FOLEY_DANCER`：首次指天时场上 ≤ 15 只才放歌
const DANCER_FOLEY := "res://pak/sounds/dancer.ogg"
const DANCER_MUSIC_MAX_ZOMBIES := 15

var _zombie: Zombie = null
var _phase: Phase = Phase.ENTERING
var _timer := 0.0
var _dance_time := 0.0
## 出舞蹈走步段还是举手段（画面 + 全组停走）
var _walking := false
## 补人倒计时；< 0 = 不需要补
var _summon_timer := -1.0
var _point_with_light := false
## 4 个伴舞槽（原版 `mFollowerZombieID[NUM_BACKUP_DANCERS]`）
var _backups: Array[Zombie] = [null, null, null, null]


func setup(host: Zombie) -> void:
	_zombie = host
	if _zombie.anim_state != null:
		_zombie.anim_state.state_finished.connect(_on_state_finished)


## 入场（`Zombie._ready()` 里调）：换成太空步、3 秒计时
func begin() -> void:
	if _zombie == null:
		return
	_phase = Phase.ENTERING
	_timer = ENTER_SECONDS + randf() * ENTER_RANDOM_SECONDS
	if _zombie.walk != null:
		_zombie.walk.speed = ENTER_SPEED
	_zombie.set_motion_hold(false)
	_walking = true
	_zombie.play_moonwalk()


func _process(delta: float) -> void:
	if _zombie == null or not _zombie.is_alive():
		return
	if _zombie.state == Zombie.State.MOWERED or _zombie.state == Zombie.State.DIE:
		return
	## 原版 `UpdateZombieDancer()` 开头：正在啃植物就整段暂停（吃完接着跳）
	if _zombie.is_eating():
		return
	match _phase:
		Phase.ENTERING:
			_timer -= delta
			if _timer <= 0.0:
				if _zombie.has_head():
					_enter_point(false)
				else:
					_start_dance()
		Phase.HOLDING:
			_timer -= delta
			if _timer <= 0.0:
				_start_dance()
		Phase.DANCING:
			_advance_dance(delta)
		Phase.POINTING:
			pass


## 舞王现在是不是在「舞蹈走步段」（伴舞据此同步动作；补人 / 定格时是 false）
func get_is_walking() -> bool:
	return _phase == Phase.DANCING and _walking


## 伴舞组件问「老大死没死」用；返回 null 表示没有老大
func get_backup_slot(index: int) -> Zombie:
	if index < 0 or index >= _backups.size():
		return null
	return _backups[index]


func _enter_point(with_light: bool) -> void:
	_phase = Phase.POINTING
	_point_with_light = with_light
	_walking = false
	if not _zombie.play_point():
		_on_point_finished()
		return
	## 原版定格时整组都不走：伴舞也跟着站住等召唤
	_hold_group(false)


func _on_state_finished(finished_state: StringName) -> void:
	if finished_state == Zombie.ANIM_POINT and _phase == Phase.POINTING:
		_on_point_finished()


## `anim_point` 播完：召唤 → 2 秒定格 → 回舞蹈（原版 `SNAPPING_FINGERS → HOLD`）
func _on_point_finished() -> void:
	if _zombie == null or not _zombie.is_alive():
		return
	_summon_backups()
	if not _point_with_light and _count_zombies_on_screen() <= DANCER_MUSIC_MAX_ZOMBIES:
		SoundManager.play_foley(AssetRegistry.get_audio(DANCER_FOLEY))
	_zombie.state = Zombie.State.WALK
	_zombie.set_motion_hold(true)
	_walking = false
	_hold_group(false)
	_phase = Phase.HOLDING
	_timer = HOLD_SECONDS


## 舞蹈循环：按 4.6 秒一圈切 `walk` / `armraise`，并处理补人
func _advance_dance(delta: float) -> void:
	_dance_time += delta
	var frame := _dance_frame()
	var walking := frame <= WALK_LAST_FRAME or frame > RAISE_LAST_FRAME

	if _zombie.has_head() and _needs_backups():
		if _summon_timer < 0.0:
			_summon_timer = SUMMON_RETRY_SECONDS
		_summon_timer -= delta
		if _summon_timer <= 0.0:
			if frame == 12 and _zombie.position.x < SUMMON_MAX_X:
				_enter_point(true)
				return
			_summon_timer = SUMMON_TICK_SECONDS
	else:
		_summon_timer = -1.0

	if walking != _walking:
		_walking = walking
	_sync_animation(walking)
	_hold_group(not walking)


## 回到 `DANCING_LEFT`：从走步段开始，重播 walk
func _start_dance() -> void:
	_phase = Phase.DANCING
	_dance_time = 0.0
	_walking = true
	_summon_timer = -1.0 if not _needs_backups() else 0.0
	## 原版 `SNAPPING_FINGERS` 起手时 `PickRandomSpeed()`：从入场的 0.5 切回数据表 0.45
	if _zombie.walk != null and _zombie.definition != null:
		_zombie.walk.speed = randf_range(_zombie.definition.walk_speed_min,
				_zombie.definition.walk_speed_max)
	_zombie.state = Zombie.State.WALK
	_zombie.set_motion_hold(false)
	_zombie.play_dance_walk()
	_hold_group(true)


func _dance_frame() -> int:
	var t := fmod(_dance_time, DANCE_CYCLE_SECONDS)
	return int(floor(t / DANCE_FRAME_SECONDS))


## 画面动作跟这一拍对齐（啃完植物后动画会被 EAT / walk 覆盖，这里每帧校一次）
func _sync_animation(walking: bool) -> void:
	if _zombie.anim_state == null:
		return
	var wanted := Zombie.ANIM_WALK if walking else Zombie.ANIM_ARMRAISE
	if _zombie.anim_state.get_current_state() == wanted:
		return
	if walking:
		_zombie.play_dance_walk()
	else:
		_zombie.play_dance_raise()


## 场上任意一只伴舞在升起 / 啃植物，全组都得停（原版 `ZombieNotWalking()` 的组判定）
func _group_can_move() -> bool:
	for backup: Zombie in _backups:
		if backup == null or not is_instance_valid(backup) or not backup.is_alive():
			continue
		if backup.backup_dancer != null and backup.backup_dancer.is_rising():
			return false
		if backup.is_eating():
			return false
	return true


func _hold_group(walking: bool) -> void:
	var move := walking and _group_can_move()
	_zombie.set_motion_hold(not move)
	for backup: Zombie in _backups:
		if backup == null or not is_instance_valid(backup) or not backup.is_alive():
			continue
		if backup.backup_dancer != null and backup.backup_dancer.is_rising():
			continue
		backup.set_motion_hold(not move)


func _needs_backups() -> bool:
	for backup: Zombie in _backups:
		if backup == null or not is_instance_valid(backup) or not backup.is_alive():
			return true
	return false


## 原版 `SummonBackupDancers()`：上 / 下 / 左 / 右各一只，缺谁补谁
func _summon_backups() -> void:
	for i in range(_backups.size()):
		var existing := _backups[i]
		if existing != null and is_instance_valid(existing) and existing.is_alive():
			continue
		var row := _zombie.lane + BACKUP_ROW_OFFSETS[i]
		if row < 0:
			continue
		var x := _zombie.position.x + BACKUP_X_OFFSETS[i]
		if i == 2 and _zombie.position.x < 100.0:
			continue
		var summoned := _zombie.request_summon(&"pvz:backup_dancer", row,
				Vector2(x, _zombie.position.y))
		if summoned == null:
			continue
		_backups[i] = summoned
		if summoned.backup_dancer != null:
			summoned.backup_dancer.attach_leader(_zombie)
	_summon_timer = -1.0


func _count_zombies_on_screen() -> int:
	var parent := _zombie.get_parent()
	if parent == null:
		return 0
	var count := 0
	for child: Node in parent.get_children():
		var zombie := child as Zombie
		if zombie != null and zombie.is_alive():
			count += 1
	return count
