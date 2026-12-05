class_name ZombieVaultComponent
extends Node
## 撑杆跳僵尸的「跑 → 撑杆跳过一株植物 → 掉杆走路」：`Zombie::UpdateZombiePolevaulter()`。
##
## 三段口径（状态只有 `Zombie.State` 一份，本组件不另开布尔状态机）：
##   · PRE_VAULT：播 `run`，速度 0.66~0.68（数据表），攻击框 `Rect(-29, 0, 70, 115)`；
##     每帧找同行植物，重叠 ≥ 20 就起跳（原版 `FindPlantTarget(ATTACKTYPE_VAULT)`）。
##   · IN_VAULT：播一次 `jump`（24 fps，原版 `PlayZombieReanim(..., 24.0f)`），
##     按动画时长线性推进 x，落地目标 = 植物 x + 80（原版 `mX - plantX - 80` 的终点）；
##     0.2 / 0.4 处播 `grassstep` / `polevault`。
##   · POST_VAULT：杆不再显示（`DropZombiePole()` 的粒子），攻击框收回普通值，改播 `walk`。
##
## 不在这里做：啃食（落地后由 `ZombieEatComponent` 接）、朝向、动画倍率（`Zombie` 统一）。
## 高坚果阻挡按原版 `FoleyType::FOLEY_BONK` 那一支简化：撞上就落在植物处、不再越过去。

## 草坪格子宽（原版 `mX - plantX - 80` 里的 80）
const CELL_WIDTH := 80.0
## 同行植物判定：与 `ZombieEatComponent` 同一个矩形重叠口径
const PLANT_RECT_SIZE := Vector2(80.0, 80.0)
const MIN_OVERLAP := 20.0
## 音效（原版 `UpdateZombiePolevaulter()` 的定时事件）
const GRASSSTEP_FOLEY := "res://pak/sounds/grassstep.ogg"
const POLEVAULT_FOLEY := "res://pak/sounds/polevault.ogg"
const BONK_FOLEY := "res://pak/sounds/bonk.ogg"
## 撑杆跳动画场景里拿不到时长时的兜底（秒）
const JUMP_DURATION_FALLBACK := 1.0
## 原版高坚果（阻挡撑杆跳）
const TALL_NUT_ID := &"pvz:tall_nut"

var _zombie: Zombie = null
## 是否正在腾空（只记这一段插值，状态在 `Zombie.State.VAULT`）
var _jumping := false
var _start_x := 0.0
var _target_x := 0.0
var _duration := JUMP_DURATION_FALLBACK
var _elapsed := 0.0
var _played_grassstep := false
var _played_polevault := false


func setup(host: Zombie) -> void:
	_zombie = host


func _process(delta: float) -> void:
	if _zombie == null or not _zombie.is_alive() or _zombie.has_vaulted():
		return
	if _jumping:
		_advance_jump(delta)
		return
	if not _zombie.can_walk():
		return
	var plant := _find_target()
	if plant != null:
		_start_jump(plant)


#region 起跳 / 落地
func _start_jump(plant: Plant) -> void:
	_start_x = _zombie.position.x
	_elapsed = 0.0
	_played_grassstep = false
	_played_polevault = false
	## 高坚果挡住：原版在动画 0.6~0.7 处判 `TALL_NUT`，落回植物位置并播 bonk
	var blocked := plant.id == TALL_NUT_ID
	_target_x = plant.position.x if blocked else plant.position.x + CELL_WIDTH
	_zombie.start_vault()
	if blocked:
		_play_foley(BONK_FOLEY)
	_duration = _jump_duration()
	_jumping = true


func _advance_jump(delta: float) -> void:
	_elapsed += delta
	var progress := clampf(_elapsed / _duration, 0.0, 1.0)
	_zombie.position.x = lerpf(_start_x, _target_x, progress)
	if not _played_grassstep and progress >= 0.2:
		_played_grassstep = true
		_play_foley(GRASSSTEP_FOLEY)
	if not _played_polevault and progress >= 0.4:
		_played_polevault = true
		_play_foley(POLEVAULT_FOLEY)
	if progress >= 1.0:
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
## 找同行、与起跳框重叠 ≥ 20 的植物（与 `ZombieEatComponent._find_prey()` 同一口径）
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
		if _rect_overlap(rect, Rect2(plant.position, PLANT_RECT_SIZE)) >= MIN_OVERLAP:
			return plant
	return null


func _rect_overlap(a: Rect2, b: Rect2) -> float:
	var overlap_x := minf(a.position.x + a.size.x, b.position.x + b.size.x) \
			- maxf(a.position.x, b.position.x)
	var overlap_y := minf(a.position.y + a.size.y, b.position.y + b.size.y) \
			- maxf(a.position.y, b.position.y)
	return minf(overlap_x, overlap_y)


func _play_foley(path: String) -> void:
	SoundManager.play_sfx_with_pool(AssetRegistry.get_audio(path))
#endregion
