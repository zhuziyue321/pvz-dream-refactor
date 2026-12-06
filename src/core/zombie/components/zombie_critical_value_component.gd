class_name ZombieCriticalValueComponent
extends Node
## 僵尸临界值：本体血量跌破 `mBodyMaxHealth / 3`（原版 `Zombie::UpdateDamageStates()` 掉头那一条）
## 之后进入「临界」状态，负责原版 `Zombie::UpdateZombie()` 的残血流失：
##
##   ```cpp
##   bool isDying = !mHasHead;
##   if (isDying && Rand(5) == 0) TakeDamage(aDamage, 9U);
##   ```
##
## 原版是每逻辑 tick 掷 1/5（100 tick/s → 平均 20 发/秒）；这里换算成时间：
## **每 0.05 秒掉一发**，DPS 与原版一致，不模拟 tick。
## 伤害值：默认 1；雪人（`ZOMBIE_YETI`）10；最后 `mBodyMaxHealth >= 500` 再覆盖成 3
## （原版赋值顺序如此，雪人 1350 → 实际每发 3）。
##
## `isDying` 不只看掉头：冰车 / 投石车（不能掉头）本体 < 200 时也按 dying 掉血。
## flags `9` = `DAMAGE_BYPASSES_SHIELD | DAMAGE_DOESNT_CAUSE_FLASH`：
## 直接打本体（不经护盾 / 头盔），也不触发受击闪白。
##
## 另外两条「无头」规则不在这里结算，但都问宿主的 `has_head()`：
##   · 待命小推车只认有头僵尸（`LawnMower::Update()`）；
##   · 无头僵尸不会 `ZombiesWon()`，走到 `aEdgeX + 70` 被一发 1800 打死
##     （`Zombie::CheckForBoardEdge()`）。
##
## 状态只有一份：`is_in_critical_value` 由本组件维护，宿主只转发 `is_below_critical()`；
## 掉头的贴图 / 粒子仍由 `Zombie._update_damage_states()` 做，阈值也问 `get_critical_value()`。

## 原版 `Rand(5) == 0` @ 100 tick/s = 平均 20 发/秒 → 每 0.05 秒一发
const DRAIN_INTERVAL_SECONDS := 1.0 / 20.0
## 一帧最多补结算几发：卡顿时 `delta` 变大，不至于一口气掉几十点
const MAX_DRAINS_PER_FRAME := 4
## 原版 `aDamage = 1`，`mBodyMaxHealth >= 500` 时 `aDamage = 3`
const DRAIN_DAMAGE := 1
const BIG_ZOMBIE_DRAIN_DAMAGE := 3
const BIG_ZOMBIE_HEALTH := 500
## 原版 `mZombieType == ZOMBIE_YETI` 时 `aDamage = 10`
const YETI_DRAIN_DAMAGE := 10
const YETI_ID := &"pvz:yeti"

## 本体血量第一次低于临界值时发一次（能掉头的类型 = 掉头那一刻）：当前血量 / 临界值
signal entered_critical(health: int, critical_value: int)
## 血量回到临界值之上（回血）时发一次
signal left_critical(health: int)

## 当前是否已经进入临界值（组件自己维护，外部只读）
var is_in_critical_value := false

var _zombie: Zombie = null
## 距离下一发掉血的秒数
var _drain_accum := 0.0


## 绑定宿主并接血量信号（`health` 在 `_setup_behavior()` 之前已经建好）
func setup(zombie: Zombie) -> void:
	_zombie = zombie
	if _zombie != null and _zombie.health != null:
		_zombie.health.health_changed.connect(_on_health_changed)
	_sync_state()


func _process(delta: float) -> void:
	## 未进入 `isDying` / 已倒地 / 已被碾都不走
	if _zombie == null or not _zombie.is_alive() or not is_dying() \
			or _zombie.state == Zombie.State.MOWERED:
		return
	_drain_accum += delta
	var drains := 0
	while _drain_accum >= DRAIN_INTERVAL_SECONDS and drains < MAX_DRAINS_PER_FRAME:
		_drain_accum -= DRAIN_INTERVAL_SECONDS
		drains += 1
		_zombie.take_body_damage(_drain_damage())
		if not _zombie.is_alive():
			return


#region 对外接口
## 当前临界值：本体满血的 1/3（原版整数除法口径，270 → 90，500 → 166）
func get_critical_value() -> int:
	if _zombie == null or _zombie.health == null:
		return 0
	@warning_ignore("integer_division")
	var value := _zombie.health.maximum / 3
	return value


## 当前本体血量是否低于临界值（原版 `mBodyHealth < mBodyMaxHealth / 3`）
##
## 纯数值判定，不依赖组件是否启用；掉头贴图 / 小推车这类表现仍以宿主的 `has_head()` 为准
## （不能掉部件的僵尸 `has_head()` 恒 true；冰车 / 投石车的 <200 流失另见 `is_dying()`）。
func is_below_critical() -> bool:
	if _zombie == null or _zombie.health == null:
		return false
	return _zombie.health.current < get_critical_value()


## 是否处于原版 `Zombie::Update()` 的 `isDying`：掉头；冰车 / 投石车本体 < 200 也算
func is_dying() -> bool:
	if _zombie == null:
		return false
	if not _zombie.has_head():
		return true
	if _zombie.definition == null:
		return false
	var threshold := _zombie.definition.get_drain_health_threshold()
	return threshold > 0 and _zombie.get_health() < threshold
#endregion


#region 内部
## 血量变化时同步临界状态
func _on_health_changed(_current: int, _maximum: int) -> void:
	_sync_state()


## 进入 / 离开临界各只发一次信号（死亡当帧不再翻状态，避免「满血被秒」也报进入临界）
func _sync_state() -> void:
	if _zombie == null or _zombie.health == null or not _zombie.is_alive():
		return
	var below := is_below_critical()
	if below == is_in_critical_value:
		return
	is_in_critical_value = below
	if is_in_critical_value:
		entered_critical.emit(_zombie.health.current, get_critical_value())
	else:
		left_critical.emit(_zombie.health.current)


## 原版 `UpdateZombie()` 的 `aDamage` 赋值顺序：默认 1 → 雪人 10 → 本体上限 ≥ 500 覆盖成 3
## （雪人 1350 也落在最后一步，所以实际是 3）
func _drain_damage() -> int:
	if _zombie == null:
		return DRAIN_DAMAGE
	var damage := DRAIN_DAMAGE
	if _zombie.id == YETI_ID:
		damage = YETI_DRAIN_DAMAGE
	if _zombie.get_max_health() >= BIG_ZOMBIE_HEALTH:
		damage = BIG_ZOMBIE_DRAIN_DAMAGE
	return damage
#endregion
