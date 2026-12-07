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
## 原版判定：僵尸攻击矩形（普通系在数据表里是 `Rect(20, 0, 50, 115)`，见
## `ZombieData` / 原版 `LoadPlainZombieReanim()`）与植物矩形（原版 `GetPlantRect()` =
## `Rect(mX+10, mY, 60, 80)`，格子左上为原点）**横向**重叠 ≥ 20 即咬；
## 重叠只看 X（原版 `GetRectOverlap()` 不看 Y），所以这里比的是横轴交集。
##
## 冰冻已接：`Zombie.get_chill_speed_factor()` 把两口间隔拉长一倍。
## 咬合演出（音效 / 坚果碎屑 / 被啃闪白）照原版跟着**啃食动画**走，见 `ZombieChewEffect`。
## 魅惑僵尸啃同类已接（`_find_zombie_prey()`）。

## 原版逻辑帧率（100 tick/s）
const TICKS_PER_SECOND := 100.0
## 原版 `TICKS_BETWEEN_EATS`：每 4 tick 咬一口
const TICKS_BETWEEN_EATS := 4
## 原版 `DAMAGE_PER_EAT`（数值恰好等于 `TICKS_BETWEEN_EATS`）
const DAMAGE_PER_EAT := TICKS_BETWEEN_EATS
## 两口之间的秒数
const EAT_INTERVAL := float(TICKS_BETWEEN_EATS) / TICKS_PER_SECOND
## 原版初始化器的 `mZombieAttackRect`（相对僵尸原点）；
## 普通系僵尸在 `LoadPlainZombieReanim()` 里改成 `(20,0,50,115)`，走数据表 `attack_rect`
const ATTACK_RECT := Rect2(50.0, 0.0, 20.0, 115.0)
## 原版 `GetRectOverlap(...) >= 20` 才算咬到
const MIN_OVERLAP := 20.0
## 一帧最多补结算几口：卡顿（delta 变大）时不至于一口气咬穿整株
const MAX_BITES_PER_FRAME := 4

## 原版 `Zombie::Animate()` 的咬合时间点：啃食动画（`Zombie_eat`）一圈里
## `ShouldTriggerTimedEvent(0.14f / 0.68f)` 各触发一次 `AnimateChewSound()` + `AnimateChewEffect()`。
## 伤害仍每 4 tick 结一次 —— 音效 / 碎屑跟动画相位走，别挂到 `_bite()` 上。
##
## 这是**普通僵尸**的两个点；撑杆跳的手臂长、动作慢，原版给它的是 0.38 / 0.80，
## 走数据表 `chew_phases`（见 `Zombie.get_chew_phases()`）。
const CHEW_EVENT_PHASES: Array[float] = [0.14, 0.68]
## 相位一次跨过半圈 = 重播 / 卡顿，这一圈不补音（免得连响好几声）
const CHEW_PHASE_MAX_STEP := 0.5

## 当前正在啃的植物（可能已被吃掉，下一次判定会刷掉）
var target: Plant = null
## 被策反后正在啃的同类
var _mind_target: Zombie = null

var _zombie: Zombie = null
## 距离下一次判定还差多少秒
var _countdown := 0.0
## 上一帧在啃食动画里的归一化进度（< 0 = 还没接到这一圈）
var _last_chew_phase := -1.0


## 绑定宿主。首帧就会判定一次（原版 `mZombieAge % 4 == 0` 在 age 0 即成立）
func setup(host: Zombie) -> void:
	_zombie = host
	## 预存一个间隔：第一帧就落到一次判定，对齐原版「age 0 先咬一口」
	_countdown = EAT_INTERVAL


## 冰封时完全不动（`get_chill_speed_factor()` 为 0）；被策反后改啃僵尸
func _process(delta: float) -> void:
	if _zombie == null or not _zombie.is_alive():
		return
	if _zombie.is_frozen():
		return
	## 刚从墓碑里往上爬：这一整段不找目标、不咬（原版 `ZombieNotWalking()` 的 RISING 分支）
	if _zombie.is_rising():
		_reset_chew_phase()
		return
	if _zombie.is_mind_controlled():
		_process_mind_control(delta)
		return
	## 原版 `CheckIfPreyCaught()` 的 `!mHasHead` 分支：掉头后不再找目标 / 咬植物。
	## 原版这时 `mIsEating` 不会复位（会卡在啃食动画直到残血流失死亡），本作让它回走路，
	## 差异记在 `docs/模块/僵尸.md` §6。
	if not _zombie.has_head():
		_zombie.stop_eating()
		_reset_chew_phase()
		return
	## 定格（读报看傻 / 舞王指天 / 伴舞升起）：这一拍不找目标也不咬
	if not _zombie.can_eat():
		_reset_chew_phase()
		return
	## 撑杆跳起跳前不啃植物：那一整段由 `ZombieVaultComponent` 接管
	if _zombie.definition != null and _zombie.definition.is_pole_vaulter() \
			and not _zombie.has_vaulted():
		_reset_chew_phase()
		return
	## 冰冻：两口之间拉长一倍（原版 `mChilledCounter` 让啃食节拍变慢）
	var interval := EAT_INTERVAL / _zombie.get_chill_speed_factor()
	_countdown += delta
	var bites := 0
	while _countdown >= interval and bites < MAX_BITES_PER_FRAME:
		_countdown -= interval
		bites += 1
		## 这一口改成了爬梯：同帧剩下的补结算全部作废，不能再咬
		if _bite():
			break
	## 咬合演出跟动画相位走（伤害与音效是两套时钟，见 `ZombieChewEffect`）
	_advance_chew_events()


#region 内部
## 咬一口：找目标 → 有就切啃食动画并结算伤害，没有就恢复走路
##
## 返回 true = 这一口没咬，改成了爬梯（调用方要停止本帧后续补咬）
func _bite() -> bool:
	if _zombie.is_climbing():
		return true
	## 我是僵尸：攻击框压到脑子上就改啃脑子（原版 `CheckIfPreyCaught()` 的
	## `IZombieGetBrainTarget()` 分支），没压到才继续找植物
	if _zombie.is_izombie_mode and _zombie.is_brain_in_attack_range():
		return _bite_brain()
	target = _find_prey()
	if target == null:
		_zombie.stop_eating()
		return false
	## 这一格架了梯子：不啃，改从梯子上翻过去（原版 `CanTargetPlant()` 的 `HEIGHT_UP_LADDER`）
	if _zombie.try_climb_ladder(target):
		target = null
		return true
	## 原版 `EatPlant()` 的白名单：醒着的樱桃 / 辣椒、已起身的土豆雷、起跳中的窝瓜都咬不动，
	## 这一口直接 return（不扣血），植物自己的引信 / 起跳照走
	if not target.accepts_zombie_bite(_zombie):
		_zombie.start_eating()
		return false
	_zombie.start_eating()
	## 迷糊菇：第一口咬下去先把这只僵尸策反（原版 `AnimateChewSound()`），植物直接没
	if target.try_hypnotize(_zombie):
		target = null
		return false
	target.take_damage(DamageKeys.create(DAMAGE_PER_EAT, _zombie, 0, DamageKeys.TYPE_EAT))
	## 大蒜：咬到的第一口就恶心（原版 `AnimateChewSound()` 的 `SEED_GARLIC` 分支），
	## 0.7 秒定格、1.7 秒换行；期间不再继续咬
	if target.is_alive() and target.is_garlic():
		_zombie.start_garlic_yuck()
		return false
	if not target.is_alive():
		## 这一口咬死了：原版 `EatPlant()` 会 `PlaySample(SOUND_GULP)`，之后再切回走路
		ZombieChewEffect.gulp()
		target = null
		return false
	## 原版 `EatPlant()` 每口都把 `mRecentlyEatenCountdown` 顶回 50：被啃期间植物**全程**定住，
	## 不能只在咬合音效那两拍续（中间会漏出晃动）。白闪仍归 `ZombieChewEffect`。
	target.keep_eaten_freeze()
	return false


## 啃脑子的那一口：切啃食动画、扣 4 点；吃完播 gulp、断开目标
##
## 返回 false = 正常结算（和啃植物同一个含义：调用方可以继续补咬）。
func _bite_brain() -> bool:
	var brain := _zombie.get_brain_target()
	if brain == null:
		_zombie.stop_eating()
		return false
	_zombie.start_eating()
	## `take_bite()` 返回 true = 这一口把脑子吃完了
	if brain.take_bite(DAMAGE_PER_EAT):
		ZombieChewEffect.gulp()
		_zombie.brain_target = null
		_zombie.stop_eating()
	return false


## 啃食动画里的两个咬合点：跨过 0.14 / 0.68 就响一声（原版 `ShouldTriggerTimedEvent`）
##
## 相位取「当前啃食动画的播放位置 / 动画长度」：冰冻改的是播放倍率，行进速度变了、
## 时间点不变，所以这里不用再乘冰冻系数。
func _advance_chew_events() -> void:
	if not _zombie.is_eating():
		_reset_chew_phase()
		return
	## 行为上已经在啃、画面还在过渡（潜水僵尸 `uptoeat` 上浮）：这一段不响咬合音
	var state_machine := _zombie.anim_state
	if state_machine != null and not state_machine.is_in_state(Zombie.ANIM_EAT):
		_reset_chew_phase()
		return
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
	var previous := _last_chew_phase
	_last_chew_phase = phase
	if previous < 0.0:
		return
	var advance := phase - previous
	if advance < 0.0:
		advance += 1.0
	if advance <= 0.0 or advance > CHEW_PHASE_MAX_STEP:
		return
	for threshold: float in _zombie.get_chew_phases():
		var distance := threshold - previous
		if distance < 0.0:
			distance += 1.0
		if distance < advance:
			ZombieChewEffect.play(_zombie, _find_prey())


## 换动作 / 停啃：下一圈从头记相位
func _reset_chew_phase() -> void:
	_last_chew_phase = -1.0


## 找同行、与攻击框重叠 ≥ 20 的植物（原版 `FindPlantTarget(ATTACKTYPE_CHEW)`）
##
## 叠种（莲叶 / 咖啡豆）时先咬最上面那株（`stack_level` 最大）。
func _find_prey() -> Plant:
	var parent := _zombie.get_parent()
	if parent == null:
		return null
	var zombie_rect := _zombie.get_attack_rect()
	var attack := Rect2(_zombie.position + zombie_rect.position, zombie_rect.size)
	var best: Plant = null
	for child: Node in parent.get_children():
		var plant := child as Plant
		if plant == null or not plant.is_alive():
			continue
		## 地刺 / 缠绕水草不在原版 `FindPlantTarget()` 的目标里（僵尸直接踩过去 / 踩进来）
		if not plant.can_be_eaten():
			continue
		if plant.lane != _zombie.lane:
			continue
		if _rect_overlap(attack, plant.get_collision_rect()) < MIN_OVERLAP:
			continue
		if best == null or plant.stack_level > best.stack_level:
			best = plant
	return best


## 被策反后啃僵尸（原版 `Zombie::EatZombie()`）：每 4 tick 一口、每口 4 点
func _process_mind_control(delta: float) -> void:
	var interval := EAT_INTERVAL
	_countdown += delta
	var bites := 0
	while _countdown >= interval and bites < MAX_BITES_PER_FRAME:
		_countdown -= interval
		bites += 1
		_bite_zombie()
	_advance_chew_events()


## 咬一口同类：有目标就切啃食动画，没目标回走路
func _bite_zombie() -> void:
	var prey := _find_zombie_prey()
	if prey == null:
		_zombie.stop_eating()
		_mind_target = null
		return
	_zombie.start_eating()
	_mind_target = prey
	prey.take_damage(DamageKeys.create(DAMAGE_PER_EAT, _zombie, 0, DamageKeys.TYPE_EAT))
	if not prey.is_alive():
		ZombieChewEffect.gulp()
		_mind_target = null


## 前方（朝右）最近的敌对僵尸
func _find_zombie_prey() -> Zombie:
	var parent := _zombie.get_parent()
	if parent == null:
		return null
	var zombie_rect := _zombie.get_attack_rect()
	var attack := Rect2(_zombie.position + zombie_rect.position, zombie_rect.size)
	var best: Zombie = null
	var best_distance := INF
	for child: Node in parent.get_children():
		var other := child as Zombie
		if other == null or other == _zombie or not other.is_alive():
			continue
		if not other.is_zombie_side() or other.lane != _zombie.lane:
			continue
		if _rect_overlap(attack, other.get_zombie_rect()) < MIN_OVERLAP:
			continue
		var distance := absf(other.position.x - _zombie.position.x)
		if distance < best_distance:
			best_distance = distance
			best = other
	return best


## 忘掉当前目标（被策反时清一次）
func forget_target() -> void:
	target = null
	_mind_target = null
	_reset_chew_phase()


## 原版 `Board::GetRectOverlap()`：只算横轴的交集（可为负，Y 不参与）
func _rect_overlap(a: Rect2, b: Rect2) -> float:
	return minf(a.position.x + a.size.x, b.position.x + b.size.x) \
			- maxf(a.position.x, b.position.x)
#endregion
