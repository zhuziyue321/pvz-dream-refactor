extends Node
## 事件总线探针：不依赖模组装载，直接对 `ModEventBus` 跑契约用例。
##
##   godot --headless --path . res://test/event_bus_probe.tscn
##
## 覆盖：优先级顺序 / 取消中断 / 重复订阅去重 / 分发中退订（快照）/ 死回调清理 /
## owner 批量退订 / 核心命名空间护栏 / deferred / 统计 / CoreEvents schema。

var _failures := 0
var _order: Array[String] = []
var _snap_bus: ModEventBus = null


class Listener extends RefCounted:
	func on_event(_payload: Dictionary) -> void:
		pass


func _ready() -> void:
	## 1) 优先级：高 → 低；同优先级按注册先后
	_order.clear()
	var bus := ModEventBus.new()
	bus.subscribe(&"probe.event", _on_priority_low, -5)
	bus.subscribe(&"probe.event", _on_priority_high, 10)
	bus.subscribe(&"probe.event", _on_priority_mid, 0)
	bus.emit(&"probe.event")
	_expect(_order == ["high", "mid", "low"], "优先级顺序 high → mid → low（实际 %s）" % str(_order))

	## 2) 取消：置 cancelled 后中断后续监听
	_order.clear()
	bus.subscribe(&"probe.event", _on_cancel, 100)
	bus.subscribe(&"probe.event", _on_priority_mid, 0)
	var payload := bus.emit(&"probe.event")
	_expect(CoreEvents.is_cancelled(payload), "取消标记写回 payload")
	_expect(not _order.has("mid"), "取消后低优先级监听不再执行（实际 %s）" % str(_order))

	## 3) 重复订阅：同一 Callable 只保留一条，优先级更新
	var dup := ModEventBus.new()
	dup.subscribe(&"probe.event", _on_priority_mid, 0)
	dup.subscribe(&"probe.event", _on_priority_mid, 5)
	_order.clear()
	dup.emit(&"probe.event")
	_expect(_order == ["mid"], "重复订阅只调用一次（实际 %s）" % str(_order))
	_expect(dup.get_listener_count(&"probe.event") == 1, "重复订阅后监听数仍为 1")

	## 4) 分发中退订：走快照，本轮不受影响、下一轮才生效
	var snap := ModEventBus.new()
	_snap_bus = snap
	snap.subscribe(&"probe.event", _on_remove_mid, 5)
	snap.subscribe(&"probe.event", _on_priority_mid, 0)
	_order.clear()
	snap.emit(&"probe.event")
	_expect(_order == ["remover", "mid"], "监听里退订别人不会打断本轮（实际 %s）" % str(_order))
	_order.clear()
	snap.emit(&"probe.event")
	_expect(_order == ["remover"], "下一轮只剩退订者（实际 %s）" % str(_order))

	## 5) 死回调：对象释放后 emit 跳过并清掉，监听数归零
	var dead_bus := ModEventBus.new()
	var listener := Listener.new()
	dead_bus.subscribe(&"probe.event", listener.on_event, 0)
	_expect(dead_bus.get_listener_count(&"probe.event") == 1, "活回调计入监听数")
	listener = null
	dead_bus.emit(&"probe.event")
	_expect(dead_bus.get_listener_count(&"probe.event") == 0, "死回调被清理")

	## 6) owner 批量退订
	var owner_bus := ModEventBus.new()
	var owner := Listener.new()
	owner_bus.subscribe(&"probe.event", owner.on_event, 0, owner)
	owner_bus.subscribe(&"probe.other", owner.on_event, 0, owner)
	_expect(owner_bus.get_listener_count(&"probe.event") == 1, "owner 订阅登记成功")
	owner_bus.unsubscribe_owner(owner)
	_expect(owner_bus.get_listener_count(&"probe.event") == 0, "owner 退订清掉 event")
	_expect(owner_bus.get_listener_count(&"probe.other") == 0, "owner 退订清掉 other")

	## 7) 命名空间护栏：模组不能发 core.* / battle.*
	var guard_bus := ModEventBus.new()
	_order.clear()
	guard_bus.subscribe(&"core.mods_loaded", _on_priority_mid, 0)
	guard_bus.emit(&"core.mods_loaded", {"count": 1, "order": []})
	_expect(_order.is_empty(), "模组 emit core.* 被拒")
	guard_bus.emit(&"probe.allowed", {"value": 1})
	_expect(guard_bus.get_stats()["events"].has(&"probe.allowed"), "自定义命名空间事件放行")

	## 8) deferred：flush 之前不发，flush 之后按序发
	var deferred_bus := ModEventBus.new()
	_order.clear()
	deferred_bus.subscribe(&"probe.deferred", _on_priority_mid, 0)
	deferred_bus.emit_deferred(&"probe.deferred")
	_expect(_order.is_empty(), "deferred 事件未 flush 前不分发")
	deferred_bus.flush_deferred()
	_expect(_order == ["mid"], "deferred 事件 flush 后分发")

	## 9) 统计
	var stats := deferred_bus.get_stats()
	_expect(int(stats.get("total_emits", 0)) == 1, "统计记到 1 次 emit")

	## 10) CoreEvents schema：缺键报出来，齐全不报
	var missing := CoreEvents.validate(CoreEvents.BATTLE_PLANT_PLACING, {})
	_expect(missing.size() == 5, "plant_placing 缺 5 个必填键（实际 %d）" % missing.size())
	var full := {
		"card_index": 0, "lane": 0, "col": 0, "plant_id": &"pvz:peashooter",
		"sun_cost": 100, "cancelled": false,
	}
	_expect(CoreEvents.validate(CoreEvents.BATTLE_PLANT_PLACING, full).is_empty(),
		"plant_placing 键齐全不报缺")

	_finish()


func _on_priority_high(_payload: Dictionary) -> void:
	_order.append("high")


func _on_priority_mid(_payload: Dictionary) -> void:
	_order.append("mid")


func _on_priority_low(_payload: Dictionary) -> void:
	_order.append("low")


func _on_cancel(payload: Dictionary) -> void:
	_order.append("cancel")
	CoreEvents.cancel(payload)


func _on_remove_mid(_payload: Dictionary) -> void:
	_order.append("remover")
	_snap_bus.unsubscribe(&"probe.event", _on_priority_mid)


func _expect(condition: bool, message: String) -> void:
	if condition:
		return
	_failures += 1
	Log.error("[事件总线探针] 失败：%s" % message)


func _finish() -> void:
	if _failures == 0:
		Log.info("[事件总线探针] result=PASS")
		get_tree().quit(0)
		return
	Log.error("[事件总线探针] result=FAIL（%d 项）" % _failures)
	get_tree().quit(1)
