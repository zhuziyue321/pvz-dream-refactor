extends Node2D
## 5-10 僵王探针：关卡数据 / 僵王实体口径 / 易伤窗口 / 踩踏 / 火球 / 死亡判胜 / 传送带权重。
##
##   godot --headless --path . res://test/boss_battle_probe.tscn

const LEVEL_ID := &"pvz:adventure_05_10"
const POT_ID := &"pvz:flower_pot"
const PEA_ID := &"pvz:peashooter"

var _failures := 0


func _ready() -> void:
	_probe_level_data()
	await _probe_boss()

	var level := BattleLevels.create(ModLoader.registries, LEVEL_ID)
	var scene := BattleScenes.find(ModLoader.registries, level.scene_id) if level != null else null
	if level == null or scene == null:
		_fail("5-10 装配材料缺失")
		return
	var manager := BattleManager.new()
	manager.name = "BossStompManager"
	add_child(manager)
	if not manager.setup(level, scene, 1, ModLoader.registries):
		_fail("僵王踩踏：管理器装配失败")
		return
	manager.flow.start_battle()
	var boss := manager.spawn_final_boss()
	if boss == null:
		_fail("僵王踩踏：boss 没登场")
		return
	await _wait(3.4)
	_expect(manager.count_empty_flower_pots() == 0, "空场没有空花盆")
	## 第 6 / 7 列各摆一个花盆，踩踏只砸「第 5 列以后还有植物」的相邻两行
	var pot_a := manager.spawn_plant_at(POT_ID, 1, 5)
	var pot_b := manager.spawn_plant_at(POT_ID, 1, 6)
	_expect(pot_a != null and pot_b != null, "屋顶能摆花盆")
	_expect(manager.count_empty_flower_pots() == 2, "场上空花盆 = 2（%d）"
		% manager.count_empty_flower_pots())
	boss.boss._target_row = 1
	boss.boss._start_stomp()
	await _wait(1.5)
	_expect(not is_instance_valid(pot_a) or not pot_a.is_alive(), "踩踏压死第 6 列花盆")
	_expect(not is_instance_valid(pot_b) or not pot_b.is_alive(), "踩踏压死第 7 列花盆")

	## 火球：起点 455 往左滚，路过第 4 列的植物就压死
	var pot_c := manager.spawn_plant_at(POT_ID, 2, 4)
	_expect(pot_c != null, "第 4 列花盆摆上")
	var ball := manager.spawn_boss_ball(true, 2)
	_expect(ball != null and absf(ball.position.x - 455.0) < 0.5, "火球从 x=455 出生")
	await _wait(1.4)
	_expect(not is_instance_valid(pot_c) or not pot_c.is_alive(), "火球压死第 4 列植物")

	## 蹦极：三只分别吊到目标列及右边两列
	var bungee := manager.spawn_boss_bungee(0)
	_expect(bungee != null and bungee.bungee != null, "僵王蹦极能生成")
	if bungee != null and bungee.bungee != null:
		_expect(bungee.bungee.target_cell.x == 0, "蹦极落在目标列（%s）"
			% str(bungee.bungee.target_cell))
	_finish()


## 关卡静态数据
func _probe_level_data() -> void:
	var level := BattleLevels.create(ModLoader.registries, LEVEL_ID)
	if level == null:
		_fail("取不到关卡 5-10")
		return
	_expect(level.adventure_level == 50 and level.is_final_boss, "5-10 是第 50 关 / 最终 boss")
	_expect(level.scene_id == BattleScenes.BOSS, "5-10 用僵王场景（%s）" % String(level.scene_id))
	_expect(level.conveyor_mode and not level.can_choose_cards, "5-10 是传送带关、不选卡")
	_expect(level.starting_sun == 0 and not level.drop_sky_sun, "5-10 无阳光账户 / 不掉天降阳光")
	_expect(is_equal_approx(level.conveyor_interval_scale, 0.5), "5-10 出卡间隔 ×0.5")
	_expect(level.conveyor_cards.size() == 6, "5-10 传送带 6 张卡")
	_expect(level.get_conveyor_cards(ModLoader.registries).size() == 6,
		"5-10 传送带 6 张卡都能解析")
	var weights := {}
	for item: Dictionary in level.conveyor_weights:
		weights[item["card"]] = int(item["weight"])
	_expect(int(weights.get(&"pvz:flower_pot", 0)) == 55, "花盆权重 55")
	_expect(int(weights.get(&"pvz:melon_pult", 0)) == 10, "西瓜权重 10")
	_expect(int(weights.get(&"pvz:jalapeno", 0)) == 12, "辣椒权重 12")
	_expect(int(weights.get(&"pvz:cabbage_pult", 0)) == 10, "卷心菜权重 10")
	_expect(int(weights.get(&"pvz:kernel_pult", 0)) == 5, "玉米权重 5")
	_expect(int(weights.get(&"pvz:ice_shroom", 0)) == 8, "寒冰菇权重 8")
	_expect(level.boss_zombie_pool.size() == 12, "僵王投放表 12 种（%d）"
		% level.boss_zombie_pool.size())
	_expect(level.boss_zombie_pool.has(&"pvz:gargantuar") \
		and level.boss_zombie_pool.has(&"pvz:zomboni"), "投放表含巨人 / 冰车")
	_expect(LootAwards.adventure_loot(50) == LootRegistry.SILVER_SUNFLOWER, "5-10 首通是银向日葵")
	_expect(is_equal_approx(level.camera_init_x, BattleCamera.CAM_POS_ORI), "5-10 进关直接停草坪")


## 僵王实体：站位 / 受击框 / 免疫窗口 / 血量封 1 / 低头致死 / 判胜
func _probe_boss() -> void:
	var level := BattleLevels.create(ModLoader.registries, LEVEL_ID)
	var scene := BattleScenes.find(ModLoader.registries, level.scene_id) if level != null else null
	if level == null or scene == null:
		_fail("僵王实体：装配材料缺失")
		return
	var manager := BattleManager.new()
	manager.name = "BossBattleManager"
	add_child(manager)
	if not manager.setup(level, scene, 1, ModLoader.registries):
		_fail("僵王实体：管理器装配失败")
		return
	manager.flow.start_battle()
	var boss := manager.spawn_final_boss()
	if boss == null:
		_fail("僵王没登场")
		return
	_expect(manager.get_boss() == boss, "get_boss() 取得到")
	_expect(boss.position == Vector2.ZERO, "僵王站位 (0,0)")
	_expect(boss.z_index == ZombieBossComponent.TOP_Z_INDEX, "僵王在最高渲染层")
	_expect(boss.get_max_health() == 40000, "僵王 40000 血（%d）" % boss.get_max_health())
	_expect(boss.get_attack_rect() == Rect2(), "僵王没有攻击框")
	var rect := boss.get_zombie_rect()
	_expect(rect.position == Vector2(700.0, 80.0) and rect.size == Vector2(90.0, 430.0),
		"受击框 (700,80,90,430)，实际 %s" % str(rect))
	_expect(not boss.effected_by_damage(DamageRangeFlags.GROUND), "入场动作不吃伤害")
	var hp := boss.get_health()
	_expect(boss.take_damage(DamageKeys.create(5000, null, 0, DamageKeys.TYPE_NORMAL)) == hp \
		and boss.get_health() == hp, "非易伤窗口攻击全免")

	await _wait(3.5)
	_expect(boss.boss.get_phase() == ZombieBossComponent.Phase.IDLE, "入场 3.25 秒后待机（%d）"
		% boss.boss.get_phase())
	var before := manager.get_zombies().size()
	boss.boss._start_spawn()
	await _wait(2.0)
	_expect(manager.get_zombies().size() > before, "召唤落地放出一只僵尸")
	boss.boss._start_head_attack()
	await _wait(4.9)
	_expect(boss.boss.get_phase() == ZombieBossComponent.Phase.HEAD_IDLE_BEFORE,
		"低头进入易伤相位（%d）" % boss.boss.get_phase())
	_expect(boss.effected_by_damage(DamageRangeFlags.GROUND), "低头时吃地面伤害")
	_expect(boss.take_damage(DamageKeys.create(5000, null, 0, DamageKeys.TYPE_NORMAL)) == 35000,
		"低头时正常扣血")
	_expect(boss.get_health() == 35000, "扣到 35000（%d）" % boss.get_health())
	_expect(boss.take_damage(DamageKeys.create(999999, null, 0, DamageKeys.TYPE_NORMAL)) == 1,
		"致命一击只扣到剩 1")
	_expect(boss.get_health() == 1, "血量封在 1（%d）" % boss.get_health())
	_expect(not boss.boss.is_defeated(), "血量 1 还不算死，等下一次低头")

	## 台上放一只普通僵尸，死亡演出要把它烧掉
	var bystander := manager.spawn_summoned_zombie(&"pvz:normal", 3, Vector2(300.0, 0.0), 0)
	_expect(bystander != null, "陪葬僵尸生成")
	await _wait(5.2)
	_expect(boss.boss.is_defeated(), "低头待机结束触发死亡")
	await _wait(2.2)
	_expect(manager.flow.is_finished(), "头收回后判胜（phase=%d）" % manager.flow.phase)
	_expect(not is_instance_valid(bystander) or not bystander.is_alive(), "死亡时烧掉全场僵尸")
	_expect(boss.get_health() == 1, "僵王本体停在 1 血不倒地")


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _expect(ok: bool, label: String) -> void:
	if ok:
		Log.info("PROBE OK   %s" % label)
	else:
		_failures += 1
		Log.error("PROBE FAIL %s" % label)


func _fail(label: String) -> void:
	_failures += 1
	Log.error("PROBE FAIL %s" % label)
	_finish()


func _finish() -> void:
	Log.info("PROBE done failures=%d" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)
