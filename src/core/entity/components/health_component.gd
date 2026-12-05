class_name HealthComponent
extends Node
## 实体血量组件：血量状态的**唯一真相源**，宿主（`Entity`）只转发不复制（红线 6）。
##
## 为什么单独一个节点而不是宿主上的两个 `var`：植物与僵尸都要「上限 / 当前 / 扣血 / 死亡」，
## 把这几件事收进一个组件，将来加护盾、减伤、分段外观（坚果三段）都改这一处，宿主不用动。
##
## 死亡信号只发一次：血量到 0 后 `take_damage()` / `kill()` 再调用都不再发（宿主 `die()` 也有一次守卫）。

## 血量变化（扣血 / 回血 / 处决都会发；参数是**变化后**的当前值与上限）
signal health_changed(current: int, maximum: int)
## 血量归零（只在第一次归零时发）
signal died()

## 伤害前事件里「实际打出去多少」的键（模组改这个数就是减伤 / 增伤）
const DAMAGE_AMOUNT_KEY := &"amount"

## 血量上限（至少 1：0 上限的实体没有意义，装配时就夹住）
var maximum: int = 1
## 当前血量（0 = 已死）
var current: int = 1


## 装配上限并把当前拉满；重复调用等于重开一份血量
func setup(max_health: int) -> void:
	maximum = maxi(max_health, 1)
	current = maximum
	health_changed.emit(current, maximum)


func is_alive() -> bool:
	return current > 0


## 扣血，返回扣完剩余；`amount <= 0` 或已死不做事（伤害值不走负数加血）
##
## 扣血前发 `entity.damage`（**可取消、可改伤害**），扣血后发 `entity.damaged`；
## 处决（`kill()`）不经过这里 —— 伤害事件不该拦住「铲子 / 清场」这类非战斗死亡。
func take_damage(amount: int) -> int:
	if amount <= 0 or current <= 0:
		return current
	var host := get_parent()
	var payload := CoreEvents.emit(CoreEvents.ENTITY_DAMAGE, {
		"entity": host,
		DAMAGE_AMOUNT_KEY: amount,
		"cancelled": false,
	})
	if bool(payload.get(ModEventBus.CANCEL_KEY, false)):
		return current
	var applied := int(payload.get(DAMAGE_AMOUNT_KEY, amount))
	if applied <= 0:
		return current
	var before := current
	var left := _apply_delta(-applied)
	CoreEvents.emit(CoreEvents.ENTITY_DAMAGED, {
		"entity": host,
		"amount": before - left,
		"requested": amount,
		"health": left,
		"maximum": maximum,
	})
	return left


## 回血，返回回完剩余；已死不复活（要复活就重建实体，别把死掉的节点拉回来）
func heal(amount: int) -> int:
	if amount <= 0 or current <= 0:
		return current
	var before := current
	var left := _apply_delta(amount)
	if left > before:
		CoreEvents.emit(CoreEvents.ENTITY_HEALED, {
			"entity": get_parent(),
			"amount": left - before,
			"health": left,
			"maximum": maximum,
		})
	return left


## 直接归零（处决 / 铲除 / 清场）：与扣血走同一条死亡信号，但不经过任何减伤
func kill() -> void:
	if current <= 0:
		return
	current = 0
	health_changed.emit(current, maximum)
	died.emit()


## 当前血量占比（0~1；给血条 / 分段外观用）
func get_ratio() -> float:
	if maximum <= 0:
		return 0.0
	return float(current) / float(maximum)


## 统一写入口：夹住边界、发信号、归零发死亡
func _apply_delta(delta: int) -> int:
	current = clampi(current + delta, 0, maximum)
	health_changed.emit(current, maximum)
	if current == 0:
		died.emit()
	return current
