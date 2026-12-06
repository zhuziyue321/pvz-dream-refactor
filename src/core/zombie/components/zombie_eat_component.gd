class_name ZombieEatComponent
extends Node
## 僵尸啃食组件：照原版 `Zombie::CheckIfPreyCaught()` / `EatPlant()` 每 4 tick 找一次
## 同行植物，命中就咬 `DAMAGE_PER_EAT` 点（4 点 / 4 tick = 100 点/秒，300 血植物 3 秒吃完），
## 并让宿主切到啃食动画（此时行走组件自动停住，见 `Zombie.can_walk()`）。
##
## 目标从哪来：僵尸与植物都挂在战场层（`BattleMap.get_lawn()`）下，这里只在**自己的父节点**
## 里找同行 `Plant`，不扫全场景、也不认识 `BattleManager`（业务层不反向依赖战斗管理器）。
## 将来出怪 / 种植换了挂载结构，只需改 `_find_prey()` 一处。
##
## 原版判定：僵尸攻击矩形 `mZombieAttackRect = Rect(50, 0, 20, 115)`（相对僵尸原点）
## 与植物矩形（`mWidth/mHeight = 80x80`，格子左上为原点）重叠 ≥ 20 即咬；
## 攻击框只有 20 宽，等价于「攻击框整块落在植物水平范围内」。
##
## 冰冻已接：`Zombie.get_chill_speed_factor()` 把两口间隔拉长一倍。
## 未接：坚果的软啃音效、魅惑僵尸啃同类。

## 原版逻辑帧率（100 tick/s）
const TICKS_PER_SECOND := 100.0
## 原版 `TICKS_BETWEEN_EATS`：每 4 tick 咬一口
const TICKS_BETWEEN_EATS := 4
## 原版 `DAMAGE_PER_EAT`（数值恰好等于 `TICKS_BETWEEN_EATS`）
const DAMAGE_PER_EAT := TICKS_BETWEEN_EATS
## 两口之间的秒数
const EAT_INTERVAL := float(TICKS_BETWEEN_EATS) / TICKS_PER_SECOND
## 原版普通僵尸的 `mZombieAttackRect`（相对僵尸原点；其它类型等各自行为移植时再进数据表）
const ATTACK_RECT := Rect2(50.0, 0.0, 20.0, 115.0)
## 原版 `GetRectOverlap(...) >= 20` 才算咬到
const MIN_OVERLAP := 20.0
## 一帧最多补结算几口：卡顿（delta 变大）时不至于一口气咬穿整株
const MAX_BITES_PER_FRAME := 4

## 当前正在啃的植物（可能已被吃掉，下一次判定会刷掉）
var target: Plant = null

var _zombie: Zombie = null
## 距离下一次判定还差多少秒
var _countdown := 0.0


## 绑定宿主。首帧就会判定一次（原版 `mZombieAge % 4 == 0` 在 age 0 即成立）
func setup(host: Zombie) -> void:
	_zombie = host
	_countdown = 0.0


func _process(delta: float) -> void:
	if _zombie == null or not _zombie.is_alive():
		return
	## 原版 `CheckIfPreyCaught()` 的 `!mHasHead` 分支：掉头后不再找目标 / 咬植物。
	## 原版这时 `mIsEating` 不会复位（会卡在啃食动画直到残血流失死亡），本作让它回走路，
	## 差异记在 `docs/模块/僵尸.md` §6。
	if not _zombie.has_head():
		_zombie.stop_eating()
		return
	## 撑杆跳起跳前不啃植物：那一整段由 `ZombieVaultComponent` 接管
	if _zombie.definition != null and _zombie.definition.is_pole_vaulter() \
			and not _zombie.has_vaulted():
		return
	## 冰冻：两口之间拉长一倍（原版 `mChilledCounter` 让啃食节拍变慢）
	var interval := EAT_INTERVAL / _zombie.get_chill_speed_factor()
	_countdown += delta
	var bites := 0
	while _countdown >= interval and bites < MAX_BITES_PER_FRAME:
		_countdown -= interval
		bites += 1
		_bite()


#region 内部
## 咬一口：找目标 → 有就切啃食动画并结算伤害，没有就恢复走路
func _bite() -> void:
	target = _find_prey()
	if target == null:
		_zombie.stop_eating()
		return
	_zombie.start_eating()
	target.take_damage(DamageKeys.create(DAMAGE_PER_EAT, _zombie, 0, DamageKeys.TYPE_EAT))
	if not target.is_alive():
		## 这一口咬死了：清掉引用，下一次判定（≤ 4 tick 后）自动恢复走路
		target = null


## 找同行、与攻击框重叠 ≥ 20 的植物（原版 `FindPlantTarget(ATTACKTYPE_CHEW)`）
func _find_prey() -> Plant:
	var parent := _zombie.get_parent()
	if parent == null:
		return null
	var zombie_rect := _zombie.get_attack_rect()
	var attack := Rect2(_zombie.position + zombie_rect.position, zombie_rect.size)
	for child: Node in parent.get_children():
		var plant := child as Plant
		if plant == null or not plant.is_alive():
			continue
		if plant.lane != _zombie.lane:
			continue
		if _rect_overlap(attack, plant.get_collision_rect()) >= MIN_OVERLAP:
			return plant
	return null


## 原版 `GetRectOverlap()`：两个矩形的重叠量（水平 / 垂直取小，越界按 0 处理）
func _rect_overlap(a: Rect2, b: Rect2) -> float:
	var overlap_x := minf(a.position.x + a.size.x, b.position.x + b.size.x) \
			- maxf(a.position.x, b.position.x)
	var overlap_y := minf(a.position.y + a.size.y, b.position.y + b.size.y) \
			- maxf(a.position.y, b.position.y)
	return minf(overlap_x, overlap_y)
#endregion
