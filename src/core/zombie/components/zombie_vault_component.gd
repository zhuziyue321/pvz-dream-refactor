class_name ZombieVaultComponent
extends Node
## 撑杆跳僵尸的「跑 → 撑杆跳过一株植物 → 掉杆走路」：`Zombie::UpdateZombiePolevaulter()`。
##
## 三段口径（状态只有 `Zombie.State` 一份，本组件不另开布尔状态机）：
##   · PRE_VAULT：播 `run`，速度 0.66~0.68（数据表），攻击框 `Rect(-29, 0, 70, 115)`；
##     每帧找同行植物，重叠 ≥ 20 就起跳（原版 `FindPlantTarget(ATTACKTYPE_VAULT)`）；
##     掉头之后不跳（原版 `!mHasHead` 直接跳过整支）；每圈 0.16 / 0.67 脚下扬尘。
##   · IN_VAULT：播一次 `jump`（24 fps，原版 `PlayZombieReanim(..., 24.0f)`）。
##     **腾空期间 x 几乎不动**：原版 `aJumpDistance = mX - plantX - 80` 通常只有几个像素，
##     往前那 ~150px 是**动画自己**把身体带过去的（`body1` 从 +42 走到 -109），
##     所以逻辑坐标要等动画放完才补 `mPosX -= 150`（`LANDING_SNAP`）——
##     补完落点恒为「植物 x - 70」，正好越过那株植物、站在它左边。
##     0.2 / 0.4 处播 `grassstep` / `polevault`。
##     0.6~0.7 之间再找一次植物：高坚果 / 巨型坚果 → `bonk` + 撞墙星星 + 落回植物处、
##     下沉 30px 再落回行高（原版 `mPosY -= 30` + `HEIGHT_FALLING`），不再越过去。
##   · POST_VAULT：杆不再显示（`DropZombiePole()` 的粒子），攻击框收回普通值，改播 `walk`，
##     并按原版 `StartWalkAnim()` → `PickRandomSpeed()` 的默认分支重抽走速（0.23~0.37）。
##
## 不在这里做：啃食（落地后由 `ZombieEatComponent` 接）、朝向、动画倍率（`Zombie` 统一）。
## 未接：梯子（原版 PRE_VAULT 撞到梯子时改爬梯）、坚果保龄球关的超宽攻击框与「跳跃距离 0」
## （该关场上没有植物，起跳判定永远不成立，差异记在 `docs/模块/僵尸.md`）。

## 草坪格子宽（原版 `mX - plantX - 80` 里的 80）
const CELL_WIDTH := 80.0
## 原版 `UpdateZombiePolevaulter()` 里跳跃动画放完时的 `mPosX -= 150`：
## 动画把身体往前送了 ~150px，逻辑坐标补同一量才不「跳完弹回去」。
## 起跳点在植物 x + 79 附近，所以落点 = 79 - 80 + 80 - 150 = 植物 x - 70。
const LANDING_SNAP := 150.0
## 同行植物判定：与 `ZombieEatComponent` 同一个矩形重叠口径（植物占格问 `Plant.get_collision_rect()`）
const MIN_OVERLAP := 20.0
## 音效（原版 `UpdateZombiePolevaulter()` 的定时事件）
const GRASSSTEP_FOLEY := "res://pak/sounds/grassstep.ogg"
const POLEVAULT_FOLEY := "res://pak/sounds/polevault.ogg"
const BONK_FOLEY := "res://pak/sounds/bonk.ogg"
## 撑杆跳动画场景里拿不到时长时的兜底（秒）
const JUMP_DURATION_FALLBACK := 1.0
## 原版高坚果 / 巨型坚果（阻挡撑杆跳：`aPlant->mSeedType == SEED_TALLNUT || SEED_GIANT_WALLNUT`）
const BLOCKER_IDS: Array[StringName] = [&"pvz:tall_nut", &"pvz:giant_wall_nut"]
## 原版判阻挡的动画窗口 `mAnimTime > 0.6 && < 0.7`（归一化进度）
const BLOCK_WINDOW_MIN := 0.6
## 撞击后整只往下沉多少像素（原版 `mPosY -= 30`，之后 `HEIGHT_FALLING` 每 tick 落 1px）
const BLOCK_DROP_Y := 30.0
## 撞墙星星的出生点（原版 `AddTodParticle(aPlant->mX + 60, aPlant->mY - 20, ...)`）
const BLOCK_PARTICLE_OFFSET := Vector2(60.0, -20.0)
## 跑步扬尘的两个时间点（原版 `ShouldTriggerTimedEvent(0.16f / 0.67f)`）
const DUST_PHASES: Array[float] = [0.16, 0.67]
## 相位一次跨过半圈 = 重播 / 卡顿，这一圈不补（免得一次撒两把）
const PHASE_MAX_STEP := 0.5

var _zombie: Zombie = null
## 是否正在腾空（只记这一段插值，状态在 `Zombie.State.VAULT`）
var _jumping := false
var _start_x := 0.0
## 原版 `aJumpDistance`：腾空期间匀速走多少（通常只有几个像素，剩下的交给动画）
var _jump_distance := 0.0
var _duration := JUMP_DURATION_FALLBACK
var _elapsed := 0.0
var _played_grassstep := false
var _played_polevault := false
## 0.6~0.7 的阻挡判定这一跳是否已经判过
var _block_checked := false
## 上一帧 `run` 动画的归一化进度（< 0 = 还没接上这一圈）
var _last_run_phase := -1.0


func setup(host: Zombie) -> void:
	_zombie = host


func _process(delta: float) -> void:
	if _zombie == null or not _zombie.is_alive() or _zombie.has_vaulted():
		return
	if _jumping:
		_advance_jump(delta)
		return
	if not _zombie.can_walk():
		_last_run_phase = -1.0
		return
	## 我是僵尸：脑子就在正前方时把杆一扔（原版 `IZombieGetBrainTarget()` 命中就跳 POST_VAULT），
	## 不然撑杆会越过脑子直接走出场
	if _zombie.is_izombie_mode and _zombie.is_brain_in_attack_range():
		_zombie.finish_vault()
		return
	## 原版 `UpdateZombiePolevaulter()` 的 PRE_VAULT 要求 `mHasHead`：掉头的撑杆跳既不跳也不啃，
	## 只是一路以 0.66~0.68 走进屋
	if not _zombie.has_head():
		return
	_advance_run_dust()
	var plant := _find_target()
	if plant != null:
		_start_jump(plant)


#region 起跳 / 落地
func _start_jump(plant: Plant) -> void:
	_start_x = _zombie.position.x
	_elapsed = 0.0
	_played_grassstep = false
	_played_polevault = false
	_block_checked = false
	_last_run_phase = -1.0
	## 原版 `aJumpDistance = mX - aPlant->mX - 80`：腾空期间按这个量匀速挪（通常几像素）
	_jump_distance = _start_x - (plant.position.x + CELL_WIDTH)
	_zombie.start_vault()
	_duration = _jump_duration()
	_jumping = true


func _advance_jump(delta: float) -> void:
	_elapsed += delta
	var progress := clampf(_elapsed / _duration, 0.0, 1.0)
	_zombie.position.x = _start_x - _jump_distance * progress
	if not _played_grassstep and progress >= 0.2:
		_played_grassstep = true
		_play_foley(GRASSSTEP_FOLEY)
	if not _played_polevault and progress >= 0.4:
		_played_polevault = true
		_play_foley(POLEVAULT_FOLEY)
	if not _block_checked and progress >= BLOCK_WINDOW_MIN:
		_block_checked = true
		var blocker := _find_target()
		if blocker != null and BLOCKER_IDS.has(blocker.id):
			_land_on_blocker(blocker)
			return
	if progress >= 1.0:
		## 原版动画放完的那一记 `mPosX -= 150`：不补它，切回 walk 时整只会往后弹 150px，
		## 而且逻辑上还站在植物右边，落地就会把刚跳过去的那株啃掉
		_zombie.position.x = _start_x - _jump_distance - LANDING_SNAP
		_jumping = false
		_zombie.finish_vault()


## 撞上高坚果 / 巨型坚果：当场结束跳跃、落回植物位置（**不补 -150**）
##
## 原版在 0.6~0.7 窗口里 `aJumpEnds = true` → `mPosX = aPlant->mX`、`mPosY -= 30`、
## `HEIGHT_FALLING`（每 tick 落 1px，落地动画由行走组件的 `_follow_row_y()` 接着做）。
func _land_on_blocker(plant: Plant) -> void:
	_zombie.position.x = plant.position.x
	_zombie.position.y -= BLOCK_DROP_Y
	_play_foley(BONK_FOLEY)
	ZombieParticles.tall_nut_block(_zombie,
			plant.position + BLOCK_PARTICLE_OFFSET)
	_jumping = false
	_zombie.finish_vault()


## 动画时长 / 播放倍率 = 真实腾空秒数（原版 `mFrameCount / mAnimRate * 100` tick）
func _jump_duration() -> float:
	var animator := _zombie.animator as ZombieAnimator
	var length := animator.get_current_animation_length() if animator != null else 0.0
	if length <= 0.0:
		return JUMP_DURATION_FALLBACK
	return maxf(length / Zombie.JUMP_ANIM_SPEED, 0.1)
#endregion


#region 内部
## 起跳前跑动扬尘：原版每圈 0.16 / 0.67 两个时间点各撒一把（`PARTICLE_DUST_FOOT`）
##
## 相位取「当前动画的播放位置 / 动画长度」，与啃食的咬合音同一套算法。
func _advance_run_dust() -> void:
	var animator := _zombie.animator
	if animator == null:
		return
	var anim_name := animator.get_current_animation()
	if anim_name == &"":
		return
	var length := animator.get_animation_length(anim_name)
	var playback := animator.get_playback_position(anim_name)
	if length <= 0.0 or playback < 0.0:
		return
	var phase := fmod(playback, length) / length
	var previous := _last_run_phase
	_last_run_phase = phase
	if previous < 0.0:
		return
	var advance := phase - previous
	if advance < 0.0:
		advance += 1.0
	if advance <= 0.0 or advance > PHASE_MAX_STEP:
		return
	for threshold: float in DUST_PHASES:
		var distance := threshold - previous
		if distance < 0.0:
			distance += 1.0
		if distance < advance:
			ZombieParticles.dust_foot(_zombie)


## 找同行、与起跳框重叠 ≥ 20 的植物（与 `ZombieEatComponent._find_prey()` 同一口径）
##
## 原版走 `GetTopPlantAt(col, row, TOPPLANT_ONLY_NORMAL_POSITION)`：只认「正常位置」的最上层植物
## （花盆 / 睡莲 / 南瓜里的不算）。本作还没有植物叠放，等价于「第一个重叠的同行植物」。
func _find_target() -> Plant:
	var parent := _zombie.get_parent()
	if parent == null:
		return null
	var rect := Rect2(_zombie.position + _zombie.get_attack_rect().position,
			_zombie.get_attack_rect().size)
	for child: Node in parent.get_children():
		var plant := child as Plant
		if plant == null or not plant.is_alive() or plant.lane != _zombie.lane:
			continue
		## 地刺 / 缠绕水草不挡路（原版 `Zombie::CanTargetPlant()` 直接排除，撑杆跳直接跑过去）
		if not plant.can_be_eaten():
			continue
		if _rect_overlap(rect, plant.get_collision_rect()) >= MIN_OVERLAP:
			return plant
	return null


## 原版 `Board::GetRectOverlap()`：只算横轴的交集（可为负，Y 不参与）
func _rect_overlap(a: Rect2, b: Rect2) -> float:
	return minf(a.position.x + a.size.x, b.position.x + b.size.x) \
			- maxf(a.position.x, b.position.x)


func _play_foley(path: String) -> void:
	SoundManager.play_sfx_with_pool(AssetRegistry.get_audio(path))
#endregion
