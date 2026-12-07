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
	var ball: BossBall = manager.boss.spawn_ball(true, 2) if manager.boss != null else null
	_expect(ball != null and absf(ball.position.x - 455.0) < 0.5, "火球从 x=455 出生")
	await _wait(0.3)
	_expect(_has_particle(manager.get_battlefield()), "火球滚动带碎石 / 火星粒子")
	await _wait(1.4)
	_expect(not is_instance_valid(pot_c) or not pot_c.is_alive(), "火球压死第 4 列植物")
	## 再吐一颗：原版先把上一颗销毁
	var ball_b: BossBall = manager.boss.spawn_ball(false, 2) if manager.boss != null else null
	_expect(ball_b != null and (not is_instance_valid(ball) or ball.is_queued_for_deletion()),
		"吐新球时销毁旧球")

	## 蹦极：三只分别吊到目标列及右边两列，且落在自己那一列
	var bungee: Zombie = manager.boss.spawn_bungee(0) if manager.boss != null else null
	_expect(bungee != null and bungee.bungee != null, "僵王蹦极能生成")
	if bungee != null and bungee.bungee != null:
		_expect(bungee.bungee.target_cell.x == 0, "蹦极落在目标列（%s）"
			% str(bungee.bungee.target_cell))
		## 原版 `BossBungeeSpawn()`：`mAltitude = mPosY - 30`，8 px/tick，四帧就落地
		_expect(is_equal_approx(bungee.bungee.start_height, BossServices.BUNGEE_START_HEIGHT)
			and bungee.bungee.dive_seconds < 0.1, "僵王蹦极只从 30 px 起吊")

	## 原版 `BossBungeeLeave()`：收队时把被黄油定住的那几只直接 `DieWithLoot()`
	var buttered: Zombie = manager.boss.spawn_bungee(3) if manager.boss != null else null
	_expect(buttered != null and buttered.bungee != null, "第二只蹦极生成")
	if buttered != null and boss.boss != null:
		buttered.apply_butter(5.0)
		_expect(buttered.is_buttered(), "第二只蹦极被黄油定住")
		boss.boss._kill_buttered_bungees()
		_expect(not buttered.is_alive() or buttered.is_queued_for_deletion(), "收队时被黄油的蹦极当场死")

	## 火球压推车：原版 `UpdateBossFireball()` → `SquishMower()`（屋顶关要先有车）
	manager.roof_cleaner_owned = true
	manager._create_mowers()
	var mower := manager.get_mower_for_lane(0)
	_expect(mower != null, "临时补一辆推车（%s）" % str(mower))
	if mower != null:
		mower.position.x = 60.0
		manager.boss.squish_plants_at_ball(0, 20.0)
		_expect(mower.state == LawnMower.State.SQUISHED, "火球压到同格推车 → SQUISHED")
		_expect(mower._animator != null
			and mower._animator.scale.is_equal_approx(LawnMower.SQUISH_SCALE),
			"压扁后缩放 0.85×0.22")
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
	_expect(is_equal_approx(level.conveyor_interval_scale, 0.875), "5-10 出卡间隔 ×0.875")
	_expect(level.conveyor_cards.size() == 6, "5-10 传送带 6 张卡")
	_expect(level.conveyor_initial_cards.size() == 4
		and is_equal_approx(level.conveyor_initial_delay, 10.0), "5-10 开局 4 张 / 首补 10 秒")
	_expect(level.get_cell_plant_reject_reason(null, 0, 8) != "", "第 9 列禁种")
	_expect(level.get_cell_plant_reject_reason(null, 0, 7) == "", "第 8 列能种")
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
	## 驾驶员：原版 `BossSetup()` 的 `AttachReanim(REANIM_BOSS_DRIVER, Boss_head2, 28, -84)`
	_expect(boss.boss._driver != null and boss.boss._driver.is_inside_tree(), "驾驶员挂在 Boss_head2 上")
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

	## 阶段 1 破损贴图：原版 `EffectedByDamage()` 跨过 4/5（32000）当帧换 damage1
	boss.take_damage(DamageKeys.create(5000, null, 0, DamageKeys.TYPE_NORMAL))
	await _wait(0.2)
	_expect(boss.boss._stage == 1, "血 30000 → 第 1 阶段（%d）" % boss.boss._stage)
	var head_sprite := boss.animator.get_node_or_null("Body/Boss_head") as Sprite2D
	_expect(head_sprite != null and head_sprite.texture != null
		and head_sprite.texture.resource_path.ends_with("Zombie_boss_head_damage1.png"),
		"阶段 1 换上 head_damage1")
	## 冰球眼发光：原版 `BossHeadAttack()` 把 `Boss_eyeglow_red` 换成蓝图，火球还原
	boss.boss._override_glow(false)
	var eye := boss.animator.get_node_or_null("Body/Boss_eyeglow_red") as Sprite2D
	_expect(eye != null and eye.texture != null
		and eye.texture.resource_path.ends_with("Zombie_boss_eyeglow_blue.png"), "冰球把眼发光换蓝")
	boss.boss._override_glow(true)
	_expect(eye != null and eye.texture != null
		and not eye.texture.resource_path.ends_with("Zombie_boss_eyeglow_blue.png"), "火球把眼发光换回红")

	## 台上先放一只普通僵尸：死亡演出会把它烧掉
	var bystander := manager.spawn_summoned_zombie(&"pvz:normal", 3, Vector2(300.0, 0.0), 0)
	_expect(bystander != null, "陪葬僵尸生成")

	_expect(boss.take_damage(DamageKeys.create(999999, null, 0, DamageKeys.TYPE_NORMAL)) == 1,
		"致命一击只扣到剩 1")
	_expect(boss.get_health() == 1, "血量封在 1（%d）" % boss.get_health())
	## 原版 `UpdateBoss()`：低头待机里血剩 1 就直接开死亡演出（`BossStartDeath()`）
	await _wait(0.2)
	_expect(boss.boss.is_defeated(), "血剩 1 立刻开死亡演出")
	_expect(_has_particle(manager.get_battlefield()), "死亡演出开场放爆炸粒子")
	_expect(not boss.effected_by_damage(DamageRangeFlags.GROUND), "死亡演出期间免疫")
	## 头收回 1.83 秒 + 死亡动画 5.89 秒（rate 24 / 18，素材 12 fps）
	await _wait(8.2)
	_expect(manager.flow.is_finished(), "死亡动画播完判胜（phase=%d）" % manager.flow.phase)
	_expect(not is_instance_valid(bystander) or not bystander.is_alive(), "死亡时烧掉全场僵尸")
	_expect(boss.get_health() == 1, "僵王本体停在 1 血不倒地")


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


## 战场层上有没有活着的原版粒子系统（火球拖尾 / 死亡爆炸都往这里挂）
func _has_particle(parent: Node) -> bool:
	if parent == null:
		return false
	for child: Node in parent.get_children():
		if child is TodParticle:
			return true
	return false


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
