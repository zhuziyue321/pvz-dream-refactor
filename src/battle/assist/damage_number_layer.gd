class_name DamageNumberLayer
extends Node
## 「显示僵尸受伤」的战斗侧实现：订阅全局 `entity.damaged`，在本场草坪层的僵尸身上弹数字。
##
## 僵尸本体不再认识这个设置（没有 `GameplaySettings` 引用，也没有 `_show_damage_number()`）：
## 伤害结算照常走 `Entity.take_damage()`，本节点只在事件之后补一个纯表现的 `DamageNumber`。
##
## 口径：
##   · 只认本场草坪层上的僵尸（`pvz:entity is Zombie` 且父节点是建场时给的那层）；
##   · 残血流失（`TYPE_LOSS`）不弹，避免掉头后刷屏；
##   · 数值用 `pvz:amount`（含护盾 / 头盔吃掉的量），打铁桶 / 铁网门也能看到数字；
##   · 层级 = 僵尸 `z_index + 2`（压在同行僵尸之上、下一行之下），封顶 4096。
##
## 由 `BattleScreen._create_assists()` 建一次；`_exit_tree()` 退订，不留回调。

## 相对僵尸层级的偏移（与搬走前的僵尸实现同口径）
const Z_OFFSET := 2
## 层级封顶（与实体 / 覆盖层的最高一层一致）
const Z_MAX := 4096

## 本场战场层（僵尸的父节点，平时就是 `BattleMap.get_lawn()`，由 `BattleManager.get_battlefield()` 给）
var _lawn: Node = null


## 装配：记下草坪层并订阅伤害事件；失败返回 false（已打日志）
func setup(lawn: Node) -> bool:
	if lawn == null:
		Log.error("伤害数字：草坪层为空，显示不可用")
		return false
	_lawn = lawn
	ModLoader.events.subscribe(CoreEvents.ENTITY_DAMAGED, _on_entity_damaged, 0, self)
	return true


func _exit_tree() -> void:
	ModLoader.events.unsubscribe_owner(self)


## 一发伤害结算完（`entity.damaged`）：是这场的僵尸、不是流失、量为正才弹
func _on_entity_damaged(damage: Dictionary) -> void:
	if _lawn == null or not GameplaySettings.is_show_damage():
		return
	var zombie := damage.get(DamageKeys.ENTITY) as Zombie
	if zombie == null or not is_instance_valid(zombie) or zombie.get_parent() != _lawn:
		return
	if StringName(damage.get(DamageKeys.TYPE, DamageKeys.TYPE_NORMAL)) == DamageKeys.TYPE_LOSS:
		return
	var amount := DamageKeys.amount(damage)
	if amount <= 0:
		return
	DamageNumber.spawn(_lawn, zombie.get_zombie_rect().get_center(),
			mini(zombie.z_index + Z_OFFSET, Z_MAX), amount)
