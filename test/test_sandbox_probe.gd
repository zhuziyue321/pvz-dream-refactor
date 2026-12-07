extends Node2D
## 测试沙盒探针（调试模组）：验关卡参数 / 不出怪 / 选卡分页 / 僵尸卡进卡槽 / 定点放僵尸
##
##   godot --headless --path . res://test/test_sandbox_probe.tscn
##
## 不起 BattleScreen（进关要点击），本节点自己当宿主：
##   1. 关卡脚本直接读 `mods/debug_mode/test_sandbox.gd`（不依赖调试模组是否启用）：
##      白天前院 / `adventure_level = 0` / 10 格卡槽 / 允许放僵尸卡；
##   2. 流程：`configure_flow()` 之后不发波、不插旗、不出最后一波大字；
##   3. 选卡：两页（植物 / 僵尸），第二页全是僵尸卡；
##   4. 选卡界面：翻页后第一页的卡藏起来、第二页的卡露出来，已选进卡槽的卡跨页不丢；
##   5. 战斗管理器：沙盒的草坪上召唤一只僵尸能正常入表并往前走（选卡第二页放下去的就是它）。

const LEVEL_SCRIPT := "res://mods/debug_mode/test_sandbox.gd"
const CHOOSER_SCENE := "res://src/battle/card/seed_chooser_screen.tscn"

var _level: BattleLevel = null
var _manager: BattleManager = null


## 宿主口子：关卡 / 模式靠它拿战斗管理器
func get_battle_manager() -> BattleManager:
	return _manager


## 宿主口子：流程取消判定（本探针不跑流程，恒 false）
func is_flow_cancelled() -> bool:
	return false


func _ready() -> void:
	var script := AssetRegistry.get_resource(LEVEL_SCRIPT) as Script
	if script == null:
		_fail("测试沙盒关卡脚本取不到")
		return
	_level = script.new() as BattleLevel
	if _level == null:
		_fail("测试沙盒关卡脚本不是 BattleLevel 子类")
		return
	_level.level_id = &"debug_mode:test_sandbox"

	#region 1. 关卡参数
	var ok := _level.is_valid() \
		and _level.scene_id == BattleScenes.FRONT_DAY \
		and _level.adventure_level == 0 \
		and _level.wave_count == 1 \
		and _level.can_choose_cards \
		and _level.can_place_zombie_cards \
		and _level.get_card_slot_count() == 10 \
		and _level.get_unlocked_plant_count() > 0
	Log.info("PROBE 沙盒参数：%s / 卡槽 %d / 阳光 %d / 放僵尸卡 %s"
		% [String(_level.scene_id), _level.get_card_slot_count(), _level.starting_sun,
		str(_level.can_place_zombie_cards)])
	#endregion

	#region 2. 流程不出怪
	var flow := BattleFlows.create(ModLoader.registries, _level.flow_id)
	var scene := BattleScenes.find(ModLoader.registries, _level.scene_id)
	if flow == null or scene == null:
		_fail("流程或场景取不到")
		return
	_level.configure_flow(flow, scene, 1)
	var no_waves := not flow.spawn_waves and not flow.use_flag_waves \
		and not flow.use_final_wave_banner and not flow.meter_flags_enabled
	Log.info("PROBE 流程：spawn_waves=%s 旗=%s 大字=%s"
		% [str(flow.spawn_waves), str(flow.use_flag_waves), str(flow.use_final_wave_banner)])
	ok = ok and no_waves and _level.get_allowed_zombies(ModLoader.registries).is_empty()
	#endregion

	#region 3. 选卡分页
	var pages := _level.get_chooser_pages(ModLoader.registries)
	var page_plants := 0
	var page_zombies := 0
	if pages.size() == 2:
		page_plants = (pages[0].get("cards", []) as Array).size()
		for card: CardDef in pages[0].get("cards", []):
			if card.is_zombie():
				page_plants = -1
		for card: CardDef in pages[1].get("cards", []):
			if card.is_zombie():
				page_zombies += 1
	Log.info("PROBE 选卡分页：%d 页（植物 %d / 僵尸 %d）"
		% [pages.size(), page_plants, page_zombies])
	ok = ok and pages.size() == 2 and page_plants > 0 and page_zombies > 0
	#endregion

	#region 4. 选卡界面翻页
	var chooser := AssetRegistry.instantiate(CHOOSER_SCENE) as SeedChooserScreen
	if chooser == null:
		_fail("选卡界面实例化失败")
		return
	add_child(chooser)
	await get_tree().process_frame
	if not chooser.setup_pages(pages, _level.get_card_slot_count(), [], 0):
		_fail("选卡界面装配失败（分页）")
		return
	var first_page_last: int = page_plants - 1
	var second_page_first: int = page_plants
	var paging_ok := chooser._candidate_widgets[0].visible \
		and not chooser._candidate_widgets[second_page_first].visible
	## 翻到第二页：第一页的卡藏起来、第二页的卡露出来
	chooser._set_page(1)
	var page2_ok := chooser._candidate_widgets[second_page_first].visible \
		and not chooser._candidate_widgets[first_page_last].visible
	## 在第二页把第一张僵尸卡点进卡槽
	chooser._on_card_clicked(second_page_first)
	await _wait_anim(chooser)
	var bank_ok := chooser._bank_indices[0] == second_page_first \
		and chooser._candidate_widgets[second_page_first].get_parent() \
			== chooser.get_node("BankLayer") \
		and chooser._candidate_widgets[second_page_first].visible
	## 回第一页：僵尸卡仍在卡槽里（跨页不丢），第一页全是植物
	chooser._set_page(0)
	var bank_kept := chooser._candidate_widgets[second_page_first].visible \
		and not chooser._candidates[0].is_zombie()
	chooser._on_card_clicked(0)
	await _wait_anim(chooser)
	var two_ok := chooser._count_in_bank() == 2 and chooser._bank_indices[1] == 0
	Log.info("PROBE 选卡界面：分页可见=%s 翻页可见=%s 僵尸卡进槽=%s 跨页保留=%s 两张=%s"
		% [str(paging_ok), str(page2_ok), str(bank_ok), str(bank_kept), str(two_ok)])
	ok = ok and paging_ok and page2_ok and bank_ok and bank_kept and two_ok
	chooser.queue_free()
	#endregion

	#region 5. 草坪上召唤僵尸
	_manager = BattleManager.new()
	_manager.name = "BattleManager"
	add_child(_manager)
	if not _manager.setup(_level, scene, 1, ModLoader.registries):
		_fail("战斗管理器装配失败")
		return
	_level.bind_host(self)
	var zombie := _manager.spawn_summoned_zombie(&"pvz:normal", 2, Vector2(600.0, 0.0), 0)
	if zombie == null:
		_fail("沙盒草坪召唤僵尸失败")
		return
	var before := zombie.position.x
	await get_tree().create_timer(0.4).timeout
	var moved := is_instance_valid(zombie) and zombie.position.x <= before
	Log.info("PROBE 召唤僵尸：%s / x %.1f → %.1f"
		% [str(zombie != null), before, zombie.position.x if is_instance_valid(zombie) else -1.0])
	ok = ok and moved and _manager.get_zombies().size() == 1
	#endregion

	Log.info("PROBE 测试沙盒：%s" % ("PASS" if ok else "FAIL"))
	get_tree().quit(0 if ok else 1)


## 等卡片的飞行动画全部落地（`_animating` 归零）
func _wait_anim(chooser: SeedChooserScreen) -> void:
	for _i in 60:
		if chooser._animating == 0:
			return
		await get_tree().create_timer(0.05).timeout


func _fail(text: String) -> void:
	Log.error("PROBE 测试沙盒：%s" % text)
	get_tree().quit(1)
