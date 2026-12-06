class_name ZombieNewspaperComponent
extends Node
## 读报僵尸的报纸：照原版 `Zombie::TakeDamage()` 的 `SHIELDTYPE_NEWSPAPER` 分支
## 与 `UpdateZombieNewspaper()`。
##
## 报纸 150 点（数据表 `shield` / `shield_health`）在 `Zombie._take_shield_damage()` 里扣，
## 破了以后这里只负责演出与换挡：
##
##   1. 停啃、播 `anim_gasp`（`REANIM_PLAY_ONCE_AND_HOLD`, 8 fps）并停住 —— 原版
##      `PHASE_NEWSPAPER_MADDENING`；同时播 `newspaper_rip.ogg`；
##   2. `gasp` 播完（原版 `mLoopCount > 0`）→ `PHASE_NEWSPAPER_MAD`：换 `walk_nopaper` /
##      `eat_nopaper`、头部覆盖成疯脸、速度重抽 0.89~0.91；
##   3. 场上僵尸 ≤ 10 且有头才播 `newspaper_rarrgh`（原版 `CountZombiesOnScreen() <= 10`）。
##
## 掉报纸的粒子在 `Zombie._drop_shield()` 里喷（按破盾前的破损档取 paper1/2/3），
## 这里不重复。

## 原版 `FOLEY_NEWSPAPER_RIP`（破纸）与 `FOLEY_NEWSPAPER_RARRGH`（暴走吼）
const RIP_FOLEY := "res://pak/sounds/newspaper_rip.ogg"
const RARRGH_FOLEY := "res://pak/sounds/newspaper_rarrgh.ogg"
## 原版 `PHASE_NEWSPAPER_MAD` 的 `PickRandomSpeed()`：0.89~0.91（普通僵尸的 3 倍）
const MAD_SPEED_MIN := 0.89
const MAD_SPEED_MAX := 0.91
## 原版只有场上僵尸不超过这个数才播 rarrgh，免得一群读报同时吼
const RARRGH_MAX_ZOMBIES := 10

var _zombie: Zombie = null
## 正在等 `gasp` 播完（防止别的 `state_finished` 误触发）
var _waiting_gasp := false


func setup(host: Zombie) -> void:
	_zombie = host
	_zombie.shield_depleted.connect(_on_shield_depleted)
	if _zombie.anim_state != null:
		_zombie.anim_state.state_finished.connect(_on_state_finished)


func _on_shield_depleted(kind: StringName, _damage_index: int) -> void:
	if kind != &"newspaper" or _zombie == null:
		return
	if not _zombie.is_alive() or _zombie.state == Zombie.State.MOWERED:
		return
	if not _zombie.has_head():
		## 原版没头就不进 MADDENING：报纸照掉，人还是慢悠悠地走
		return
	_zombie.stop_eating()
	_waiting_gasp = true
	if _zombie.play_gasp():
		SoundManager.play_foley(AssetRegistry.get_audio(RIP_FOLEY))
	else:
		## 动画缺失时别卡在 STUN
		_become_mad()


func _on_state_finished(finished_state: StringName) -> void:
	if not _waiting_gasp or finished_state != Zombie.ANIM_GASP:
		return
	_waiting_gasp = false
	if _zombie == null or not _zombie.is_alive():
		return
	_become_mad()


## 原版 `PHASE_NEWSPAPER_MAD`：换动作、疯脸、0.89~0.91，场上人不多时吼一声
func _become_mad() -> void:
	if _zombie.walk != null:
		_zombie.walk.speed = randf_range(MAD_SPEED_MIN, MAD_SPEED_MAX)
	_zombie.set_motion_hold(false)
	_zombie.set_newspaper_mad()
	_zombie.play_walk()
	if _zombie.has_head() and _count_zombies_on_screen() <= RARRGH_MAX_ZOMBIES:
		SoundManager.play_foley(AssetRegistry.get_audio(RARRGH_FOLEY))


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
