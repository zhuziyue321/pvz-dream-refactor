extends Node2D
## 小推车探针：三条碾杀支路（翻滚 / 白烟 / 载具爆炸）+ 水里自毁的水花。
##
##   godot --headless --path . res://test/mower_probe.tscn

var _map: BattleMap = null
var _lawn: Node = null
var _failures := 0


func _ready() -> void:
	## 泳池场景（第 2、3 行是水道），白烟支路与水里自毁都要用它
	var setting: BattleSceneSetting = BattleScenes.build_all()[2]
	_map = load(setting.map_scene).instantiate() as BattleMap
	add_child(_map)
	_map.activate(setting)
	await get_tree().process_frame
	_lawn = _map.get_node("Lawn")

	## 1) 普通僵尸：8 帧翻滚演满 1 秒才消失，收尾甩头 / 胳膊
	var basic := _zombie(&"pvz:normal", 0, 600.0)
	var particles_before := _count(_lawn, &"particle")
	_expect(basic.mow_down(), "普通僵尸能起翻滚")
	_expect(basic.is_mowed() and basic.state == Zombie.State.MOWERED, "碾到立刻进 MOWERED")
	await _wait(0.3)
	_expect(is_instance_valid(basic) and basic.is_mowed(), "翻滚中还在场")
	await _wait(0.9)
	_expect(not is_instance_valid(basic), "演完 1.2 秒后消失")
	_expect(_count(_lawn, &"particle") > particles_before, "翻滚收尾甩出头 / 胳膊粒子")

	## 2) 巨人：白烟 + 车后两团灰云 + 甩件，当帧就消失
	var giant := _zombie(&"pvz:gargantuar", 0, 640.0)
	var puff_before := _count(_lawn, &"effect")
	var particle_before_giant := _count(_lawn, &"particle")
	_expect(giant.mow_down(), "巨人被碾走白烟支路")
	_expect(giant.is_mowed() and giant.is_queued_for_deletion(), "白烟支路当帧消失")
	_expect(_count(_lawn, &"effect") > puff_before, "白烟支路播了 PUFF")
	## 两团灰云 + 头 + 胳膊
	_expect(_count(_lawn, &"particle") - particle_before_giant >= 4,
		"白烟支路撒了灰云 / 部件")

	## 3) 投石车：炸掉载具（两团橙云 + 碎渣 + 零件），车里的人跟着消失
	var catapult := _zombie(&"pvz:catapult", 0, 620.0)
	var catapult_before := _count(_lawn, &"particle")
	_expect(catapult.mow_down(), "投石车被碾走爆炸支路")
	_expect(not is_instance_valid(catapult) or catapult.is_queued_for_deletion(),
		"投石车当帧消失")
	_expect(_count(_lawn, &"particle") - catapult_before >= 5,
		"投石车爆炸撒出云 / 碎渣 / 零件")

	## 4) 冰车：同一套爆炸（云偏黄）
	var zamboni := _zombie(&"pvz:zomboni", 1, 620.0)
	var zamboni_before := _count(_lawn, &"particle")
	_expect(zamboni.mow_down(), "冰车被碾走爆炸支路")
	_expect(not is_instance_valid(zamboni) or zamboni.is_queued_for_deletion(),
		"冰车当帧消失")
	_expect(_count(_lawn, &"particle") - zamboni_before >= 5, "冰车爆炸撒出云 / 碎渣 / 零件")

	## 5) 泳池行里的普通僵尸：也走白烟支路（水里不翻滚）
	var swimmer := _zombie(&"pvz:normal", 2, 620.0)
	await _wait(0.4)
	_expect(swimmer.is_in_pool(), "第 2 行僵尸被认成在水里")
	_expect(swimmer.mow_down(), "水里僵尸走白烟支路")
	_expect(not is_instance_valid(swimmer) or swimmer.is_queued_for_deletion(),
		"水里僵尸当帧消失")

	## 6) 草皮车冲进水里自毁：`REANIM_SPLASH` 水花 + 水声
	var mower := LawnMower.new()
	mower.lane = 2
	mower.position = Vector2(60.0, _map.get_zombie_y(60.0, 2))
	_lawn.add_child(mower)
	mower._finish(true)
	_expect(mower.state == LawnMower.State.DONE and not mower.visible, "自毁后推车收场")
	_expect(_count(_lawn, &"splash") >= 1, "自毁时溅起水花")
	_finish()


func _zombie(id: StringName, row: int, x: float) -> Zombie:
	var zombie := ZombieRegistry.create_zombie(ModLoader.registries, id)
	if zombie == null:
		Log.error("PROBE 僵尸建不起来 %s" % String(id))
		return null
	zombie.lane = row
	zombie.position = Vector2(x, _map.get_zombie_y(x, row))
	_lawn.add_child(zombie)
	return zombie


## 数一数草坪层上挂着的特效节点（按类型数：同名节点 Godot 会自动换成 `@Node2D@…` 名字）
func _count(parent: Node, kind: StringName) -> int:
	var total := 0
	for child: Node in parent.get_children():
		var matched := false
		match kind:
			&"particle":
				matched = child is TodParticle
			&"effect":
				matched = child is OneShotEffect
			&"splash":
				matched = child is ZombiePoolSplash
		if matched:
			total += 1
	return total


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _expect(ok: bool, label: String) -> void:
	if ok:
		Log.info("PROBE OK   %s" % label)
	else:
		_failures += 1
		Log.error("PROBE FAIL %s" % label)


func _finish() -> void:
	Log.info("PROBE done failures=%d" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)


