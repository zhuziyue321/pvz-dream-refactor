class_name ZombieHitFlashComponent
extends Node
## 僵尸受击闪白 / 护甲回弹：原版 `mJustGotShotCounter` / `mHelmetJustGotShotCounter` /
## `mShieldJustGotShotCounter` 与两个 recoil counter 的计时宿主。
##
## 状态只存这里（红线 6）：`Zombie.take_damage()` 只告诉本组件「哪一层挨打」，
## 本组件按 100 tick/s 递减，再把闪白强度（0~1）与回弹像素（0~3）推给
## `ZombieAnimator`。闪白用 shader 做单遍 additive 近似，避免复制一份 Sprite 叠加。
##
## 与原版口径：
##   · 计数器 25 tick = 0.25 秒，亮度 `counter * 10 / 255`（满值 250/255）；
##   · 回弹 12 tick = 0.12 秒，从 3 px 线性回 0；
##   · 本体挨打只亮本体；头盔挨打同时亮头盔和本体（原版非抛射分支）；
##   · 盾牌挨打只亮盾牌并回弹，不亮本体；冰冻首次命中三层一起亮。
## 差异：原版计数器允许走到负数用于分支判断，这里夹在 0，不影响表现。

## 原版逻辑帧率（100 tick/s）
const TICKS_PER_SECOND := 100.0
## `TakeBodyDamage()` / `TakeHelmDamage()` / `TakeShieldDamage()` 里统一写 25
const FLASH_TICKS := 25
## `mHelmetRecoilCounter` / `mShieldRecoilCounter` 里统一写 12
const RECOIL_TICKS := 12
## `Zombie::DrawReanim()` 里 `aGrayness = counter * 10`
const FLASH_GRAYNESS_PER_TICK := 10.0
## `TodAnimateCurveFloat(12, 0, counter, 3.0, 0.0)` 的起点
const RECOIL_PIXELS := 3.0

var _zombie: Zombie = null
var _body_flash := 0
var _helmet_flash := 0
var _shield_flash := 0
var _helmet_recoil := 0
var _shield_recoil := 0
var _accum := 0.0


func setup(zombie: Zombie) -> void:
	_zombie = zombie


## 本体挨打：只亮身体（原版 `TakeBodyDamage()`）
func flash_body() -> void:
	_body_flash = FLASH_TICKS
	_apply()


## 头盔挨打：头盔 + 本体都亮（原版 `TakeHelmDamage()` 的非抛射分支）
func flash_helmet(recoil: bool = false) -> void:
	_helmet_flash = FLASH_TICKS
	_body_flash = FLASH_TICKS
	if recoil:
		_helmet_recoil = RECOIL_TICKS
	_apply()


## 盾牌挨打：只亮盾牌并回弹（原版 `TakeShieldDamage()`）
func flash_shield(recoil: bool = true) -> void:
	_shield_flash = FLASH_TICKS
	if recoil:
		_shield_recoil = RECOIL_TICKS
	_apply()


## 首次冰冻：三层一起亮（原版 `ApplyChill(true)`）
func flash_all() -> void:
	_body_flash = FLASH_TICKS
	_helmet_flash = FLASH_TICKS
	_shield_flash = FLASH_TICKS
	_apply()


func _process(delta: float) -> void:
	_accum += delta * TICKS_PER_SECOND
	var steps := floori(_accum)
	if steps <= 0:
		return
	_accum -= float(steps)
	for _i in steps:
		_body_flash = maxi(_body_flash - 1, 0)
		_helmet_flash = maxi(_helmet_flash - 1, 0)
		_shield_flash = maxi(_shield_flash - 1, 0)
		_helmet_recoil = maxi(_helmet_recoil - 1, 0)
		_shield_recoil = maxi(_shield_recoil - 1, 0)
	_apply()


func _apply() -> void:
	if _zombie == null or _zombie.animator == null:
		return
	var animator := _zombie.animator as ZombieAnimator
	if animator == null:
		return
	animator.set_hit_flash(_flash_amount(_body_flash), _flash_amount(_helmet_flash),
			_flash_amount(_shield_flash))
	animator.set_hit_recoil(_recoil_amount(_helmet_recoil), _recoil_amount(_shield_recoil))


func _flash_amount(ticks: int) -> float:
	return clampf(float(ticks) * FLASH_GRAYNESS_PER_TICK / 255.0, 0.0, 1.0)


func _recoil_amount(ticks: int) -> float:
	return RECOIL_PIXELS * float(ticks) / float(RECOIL_TICKS)
