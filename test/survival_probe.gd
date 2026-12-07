extends Node2D
## 生存模式探针：11 关数据 / 每阶允许出怪 / 多阶流程，全在 headless 里跑。
##
##   godot --headless --path . res://test/survival_probe.tscn
##
## 不跑 `BattleScreen`（选卡要点击，headless 会卡），只验三件事：
##   1. 挑战页 0~14 里能进的 11 关都解析出关卡（场景 / 波数 / 旗数 / 流程），其余四格是空位；
##   2. 每阶允许表照原版 `InitZombieWavesSurvival()` 裁剪（只验硬约束，随机抽到谁不管）；
##   3. `BattleFlowSurvival` 普通 5 旗 / 困难 10 旗判胜、无限不封顶、旗间不结算。

var _failures := 0


func _ready() -> void:
	_probe_entries()
	_probe_levels()
	_probe_allowed_tables()
	_probe_wave_points()
	_probe_flow(SurvivalProgress.Difficulty.NORMAL, 5)
	_probe_flow(SurvivalProgress.Difficulty.HARD, 10)
	_probe_flow(SurvivalProgress.Difficulty.ENDLESS, 0)
	_probe_battle_setup()
	_finish()


## 挑战页下标 → 关卡 id（选关界面点卡就走这一条）
##
## 生存页第三行只有中间一格是无限（泳池），另外四格是空位：没有关卡 id，点不进去。
func _probe_entries() -> void:
	var ids := SurvivalProgress.get_all_level_ids()
	_expect(ids.size() == SurvivalProgress.LEVEL_COUNT,
		"生存只登记 %d 关（%d）" % [SurvivalProgress.LEVEL_COUNT, ids.size()])
	for index in SurvivalProgress.ENTRY_COUNT:
		if not SurvivalProgress.is_survival_index(index):
			_expect(ChallengeProgress.get_level_id(index) == &"",
				"挑战页 %d 是空位（无关卡）" % index)
			_expect(ChallengeDefs.is_blank(index), "挑战页 %d 标成空位" % index)
			continue
		var expected := SurvivalProgress.level_id(index)
		_expect(ChallengeProgress.get_level_id(index) == expected,
			"挑战页 %d → %s" % [index, String(expected)])
		_expect(String(expected).begins_with("pvz:survival_"),
			"生存关卡 id 命名（%s）" % String(expected))
	_expect(SurvivalProgress.is_endless(SurvivalProgress.ENDLESS_INDEX),
		"无限关只有泳池（下标 %d）" % SurvivalProgress.ENDLESS_INDEX)
	for blank in [10, 11, 13, 14]:
		_expect(not SurvivalProgress.is_endless(blank), "下标 %d 不是无限关" % blank)


## 11 关的静态数据
func _probe_levels() -> void:
	for index in SurvivalProgress.ENTRY_COUNT:
		if not SurvivalProgress.is_survival_index(index):
			continue
		var level := BattleLevels.create(ModLoader.registries, SurvivalProgress.level_id(index))
		if level == null:
			_fail("取不到生存关 %s" % String(SurvivalProgress.level_id(index)))
			continue
		var area := SurvivalProgress.area_of(index)
		var difficulty := SurvivalProgress.difficulty_of(index)
		var label := SurvivalProgress.display_name_of(index)
		_expect(level.is_survival, "%s 标记为生存关" % label)
		_expect(level.adventure_level == 0, "%s 不是冒险关（%d）" % [label, level.adventure_level])
		_expect(level.flow_id == BattleFlows.SURVIVAL, "%s 走生存流程" % label)
		_expect(level.scene_id == SurvivalProgress.scene_of(area), "%s 场地场景" % label)
		var waves := SurvivalProgress.waves_per_stage_of(difficulty)
		_expect(level.wave_count == waves and level.survival_waves_per_stage == waves,
			"%s 每阶 %d 波" % [label, waves])
		_expect(level.survival_flags == SurvivalProgress.flags_required_of(difficulty),
			"%s 要守 %d 面旗" % [label, level.survival_flags])
		_expect(level.drop_sky_sun == (area != SurvivalProgress.Area.NIGHT),
			"%s 天降阳光=%s" % [label, str(level.drop_sky_sun)])
		_expect(level.starting_sun == 50 and level.can_choose_cards,
			"%s 开局 50 阳光且能选卡" % label)


## 每阶允许表：只验原版的硬约束
func _probe_allowed_tables() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261206
	var day := SurvivalProgress.Area.DAY
	var stage0_normal := SurvivalWaves.allowed_for_stage(ModLoader.registries, 0, day,
		SurvivalProgress.Difficulty.NORMAL, 10, rng)
	_expect(_same_ids(stage0_normal, [&"pvz:normal", &"pvz:cone"]),
		"第一阶普通 = 普僵 + 路障（%s）" % str(stage0_normal))
	var stage0_hard := SurvivalWaves.allowed_for_stage(ModLoader.registries, 0, day,
		SurvivalProgress.Difficulty.HARD, 20, rng)
	_expect(_same_ids(stage0_hard, [&"pvz:normal", &"pvz:cone", &"pvz:bucket"]),
		"第一阶困难 = 普僵 + 路障 + 铁桶（%s）" % str(stage0_hard))

	var ids := ZombieRegistry.get_registered_ids(ModLoader.registries)
	var snorkel := ids.find(&"pvz:snorkel")
	for stage in [1, 2, 3, 4]:
		for area in [1, 2, 3, 4, 5]:
			for difficulty in [1, 2, 3]:
				var waves := SurvivalProgress.waves_per_stage_of(difficulty)
				var table := SurvivalWaves.allowed_for_stage(ModLoader.registries,
					stage, area, difficulty, waves, rng)
				var tag := "第%d阶/场地%d/难度%d" % [stage + 1, area, difficulty]
				_expect(table.has(&"pvz:normal"), "%s 必有普僵" % tag)
				_expect(table.size() <= 2 + mini(stage + 1, 9),
					"%s 种类数 %d 不超上限" % [tag, table.size()])
				for zombie_id: StringName in table:
					_expect(not SurvivalWaves.SPAWNED_ONLY_IDS.has(zombie_id),
						"%s 不出「只由别人带」的 %s" % [tag, String(zombie_id)])
					if area != SurvivalProgress.Area.POOL and area != SurvivalProgress.Area.FOG:
						_expect(not SurvivalWaves.POOL_ONLY_IDS.has(zombie_id),
							"%s 不出泳池专属 %s" % [tag, String(zombie_id)])
					if area == SurvivalProgress.Area.ROOF:
						_expect(not SurvivalWaves.ROOF_BANNED_IDS.has(zombie_id),
							"%s 屋顶不出 %s" % [tag, String(zombie_id)])
					if area == SurvivalProgress.Area.NIGHT or area == SurvivalProgress.Area.FOG:
						_expect(zombie_id != &"pvz:zomboni",
							"%s 墓碑场地不出冰车" % tag)
					if difficulty == SurvivalProgress.Difficulty.NORMAL and snorkel >= 0:
						_expect(ids.find(zombie_id) <= snorkel,
							"%s 普通难度不出潜水之后的 %s" % [tag, String(zombie_id)])


## 生存点数按跨阶波号：第 11 波（0 起 10）= 10*2/5+1 = 5 点
func _probe_wave_points() -> void:
	_expect(ZombieWaves.base_wave_points(10, 1, 0, true) == 5, "生存波号 10 的点数 = 5")
	_expect(ZombieWaves.base_wave_points(0, 1, 0, true) == 1, "生存第 1 波点数 = 1")
	var allowed: Array[StringName] = [&"pvz:normal", &"pvz:cone", &"pvz:bucket"]
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var wave := ZombieWaves.build_wave(ModLoader.registries, allowed, 0, 1, 1, false, 20,
		rng, 1.0, false, {"absolute_wave_index": 41, "survival_points": true})
	_expect(wave.size() >= 6, "第 5 阶第 1 波的量级（%d 只）" % wave.size())


## 多阶流程：一阶 10 / 20 波，清完发 stage_cleared、最后才 WIN
func _probe_flow(difficulty: int, required_flags: int) -> void:
	var index := 0
	if difficulty == SurvivalProgress.Difficulty.HARD:
		index = 5
	elif difficulty == SurvivalProgress.Difficulty.ENDLESS:
		index = SurvivalProgress.ENDLESS_INDEX
	var level := BattleLevels.create(ModLoader.registries, SurvivalProgress.level_id(index))
	if level == null:
		_fail("流程探针取不到 %s" % SurvivalProgress.display_name_of(index))
		return
	var flow := BattleFlowSurvival.new()
	flow.setup(null, 0, 1, level.wave_count, 0.0)
	flow.configure_survival(level)
	var tag := SurvivalProgress.display_name_of(index)
	_expect(flow.waves_per_stage == level.wave_count, "%s 每阶波数灌进流程" % tag)
	_expect(not flow.use_final_wave_banner, "%s 不出最后一波大字" % tag)
	flow.start_battle()
	_expect(flow.is_running(), "%s 开打" % tag)

	var stages := 5 if required_flags > 0 else 6
	## 计数放数组里：GDScript 的 lambda 按值捕获局部变量，直接 ++ 改不到外面
	var cleared_events := [0]
	var last_flags := 0
	flow.stage_cleared.connect(func(_stage: int, _flags: int, _final: bool) -> void:
		cleared_events[0] += 1)
	for stage in stages:
		for wave in flow.waves_per_stage:
			flow._countdown = 0.0
			flow.advance(0.016)
		_expect(flow.all_waves_are_spawned, "%s 第 %d 阶 %d 波已发完"
			% [tag, stage + 1, flow.waves_per_stage])
		flow.notify_battle_cleared()
		last_flags = flow.get_flags_completed()
		if required_flags > 0 and (stage + 1) * flow.flags_per_stage >= required_flags:
			_expect(flow.phase == BattleFlow.Phase.WIN, "%s 第 %d 阶判胜" % [tag, stage + 1])
			break
		_expect(flow.is_waiting_next_stage(), "%s 第 %d 阶停在旗间" % [tag, stage + 1])
		_expect(flow.phase == BattleFlow.Phase.BATTLE, "%s 第 %d 阶没提前 WIN" % [tag, stage + 1])
		flow.start_next_stage()
		_expect(flow.survival_stage == stage + 1, "%s 进到第 %d 阶" % [tag, stage + 2])
		_expect(flow.wave == 0 and not flow.all_waves_are_spawned,
			"%s 第 %d 阶波号归零" % [tag, stage + 2])
		_expect(is_equal_approx(flow.get_countdown(), BattleFlow.FIRST_WAVE_DELAY_SECONDS),
			"%s 第 %d 阶首波 18 秒" % [tag, stage + 2])

	if required_flags > 0:
		_expect(last_flags == required_flags, "%s 守满 %d 面旗" % [tag, required_flags])
		_expect(cleared_events[0] == stages - 1, "%s 发了 %d 次旗间事件"
			% [tag, cleared_events[0]])
	else:
		_expect(flow.phase == BattleFlow.Phase.BATTLE, "%s 无限关打了 6 阶还没结束" % tag)
		_expect(flow.get_flags_completed() == 12, "%s 无限关已守 12 面旗（%d）"
			% [tag, flow.get_flags_completed()])


## 真管理器 + 出怪执行器：整阶计划 10 波、换阶后按新允许表重生成并真放出一波
func _probe_battle_setup() -> void:
	var level := BattleLevels.create(ModLoader.registries,
		SurvivalProgress.level_id(0))
	var scene := BattleScenes.find(ModLoader.registries, level.scene_id) if level != null else null
	if level == null or scene == null:
		_fail("管理器探针：生存 1-普通 的关卡 / 场景取不到")
		return
	var manager := BattleManager.new()
	manager.name = "SurvivalBattleManager"
	add_child(manager)
	if not manager.setup(level, scene, 1, ModLoader.registries):
		_fail("管理器探针：BattleManager 装配失败")
		return
	var spawner := ZombieSpawner.new()
	spawner.name = "SurvivalSpawner"
	add_child(spawner)
	if not spawner.setup(manager, ModLoader.registries):
		_fail("管理器探针：出怪执行器装配失败")
		return
	_expect(spawner.get_wave_plan().size() == 10, "第一阶计划 10 波（%d）"
		% spawner.get_wave_plan().size())
	var stage0_ids := spawner.get_wave_plan()[0] as Array
	_expect(stage0_ids.size() >= 1, "第一阶第 1 波非空（%d 只）" % stage0_ids.size())

	spawner.rebuild_survival_stage(3)
	_expect(spawner.get_wave_plan().size() == 10, "第 4 阶计划仍是 10 波")
	var stage3_ids: Array = spawner.get_wave_plan()[0]
	_expect(stage3_ids.size() >= stage0_ids.size(), "第 4 阶第 1 波不比第一阶少")

	var wave_ids: Array[StringName] = []
	wave_ids.assign(stage0_ids)
	spawner.spawn_wave(wave_ids, 1, false)
	_expect(manager.get_zombies().size() == wave_ids.size(),
		"真放出一波（%d 只）" % manager.get_zombies().size())


func _same_ids(actual: Array[StringName], expected: Array) -> bool:
	if actual.size() != expected.size():
		return false
	for index in expected.size():
		if actual[index] != StringName(expected[index]):
			return false
	return true


func _expect(ok: bool, label: String) -> void:
	if ok:
		Log.info("PROBE OK   %s" % label)
	else:
		_failures += 1
		Log.error("PROBE FAIL %s" % label)


func _fail(label: String) -> void:
	_failures += 1
	Log.error("PROBE FAIL %s" % label)


func _finish() -> void:
	Log.info("PROBE done failures=%d" % _failures)
	get_tree().quit(1 if _failures > 0 else 0)
