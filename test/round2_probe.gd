extends Node2D
## 二周目探针：验「周目取哪份脚本 / 波数换算 / 戴夫锁卡 / 战利品改判」四件事。
##
##   godot --headless --path . res://test/round2_probe.tscn
##
## 只读进度、不起 BattleScreen：临时把当前用户的 `finished_adventure` 改成 0 / 1 跑两组断言，
## 结束还原（不落盘）。日志出「PROBE 二周目 全部通过」即过。

func _ready() -> void:
	var profile := UserManager.get_current_profile()
	if profile == null:
		Log.error("PROBE 二周目：没有当前用户档，先建一个用户再跑")
		get_tree().quit(1)
		return
	var saved_finished := profile.finished_adventure
	var failures := 0

	profile.finished_adventure = 0
	failures += _check_first_round()

	profile.finished_adventure = 1
	failures += _check_second_round()
	failures += _check_chooser_lock()

	profile.finished_adventure = saved_finished

	if failures > 0:
		Log.error("PROBE 二周目 失败：%d 条" % failures)
		get_tree().quit(1)
		return
	Log.info("PROBE 二周目 全部通过")
	get_tree().quit()


func _expect(condition: bool, label: String) -> int:
	if condition:
		return 0
	Log.error("PROBE 失败：%s" % label)
	return 1


## 首周目：1-1 取正本、不弹选卡、150 阳光、不锁卡
func _check_first_round() -> int:
	var failures := 0
	var level := BattleLevels.create_adventure(ModLoader.registries, 1, 1)
	failures += _expect(level != null, "首周目 1-1 建不出来")
	if level == null:
		return failures
	failures += _expect(level.level_id == BattleLevels.make_id(1), "首周目 1-1 应取正本脚本")
	failures += _expect(not level.uses_seed_chooser(), "首周目 1-1 不该弹选卡")
	failures += _expect(level.starting_sun == 150, "首周目 1-1 开局阳光应为 150")
	failures += _expect(level.get_locked_card_count(6, 6) == 0, "首周目不锁卡")
	return failures


## 二周目：1-1~1-7 取变体、波数换算、1-5 保龄球、锁卡上限、战利品钱袋
func _check_second_round() -> int:
	var failures := 0
	var levels: Array[BattleLevel] = []
	for index in range(1, BattleLevels.ROUND_VARIANT_LAST_LEVEL + 1):
		var variant := BattleLevels.create_adventure(ModLoader.registries, index, 2)
		failures += _expect(variant != null, "二周目 1-%d 建不出来" % index)
		if variant == null:
			continue
		levels.append(variant)
		var variant_id := BattleLevels.make_round_variant_id(index)
		failures += _expect(variant.level_id == variant_id,
			"二周目 1-%d 应取 `_round2` 变体（实际 %s）" % [index, String(variant.level_id)])
		failures += _expect(variant.adventure_level == index,
			"二周目 1-%d 变体的 adventure_level 不对（%d）" % [index, variant.adventure_level])

	if levels.size() == BattleLevels.ROUND_VARIANT_LAST_LEVEL:
		var first := levels[0]
		failures += _expect(first.uses_seed_chooser(), "二周目 1-1 应弹选卡")
		failures += _expect(first.starting_sun == 50, "二周目 1-1 开局阳光应为 50")
		failures += _expect(first.get_wave_count(2) == 20, "二周目 1-1 应为 20 波")
		failures += _expect(levels[1].get_first_wave_delay(2) == 18.0,
			"二周目 1-2 首波应为 18 秒")
		failures += _expect(levels[2].get_wave_count(2) == 20, "二周目 1-3 应为 20 波")
		var bowling := levels[4]
		failures += _expect(bowling.is_bowling, "二周目 1-5 应是保龄球关")
		failures += _expect(not bowling.can_choose_cards, "二周目 1-5 不该弹选卡")
		failures += _expect(bowling.initial_plants.is_empty(), "二周目 1-5 不该预置豌豆")
		failures += _expect(bowling.get_wave_count(2) == 20, "二周目 1-5 应为 20 波")
		failures += _expect(levels[6].get_wave_count(2) == 30, "二周目 1-7 应为 30 波")

		## 戴夫锁卡：全部植物都在候选里时锁 3 张；候选不足时至少留 1 张
		##（1-1 只有 1 张候选 → 0 张）
		var candidates := CardRegistry.get_available(ModLoader.registries, 40, 40)
		var locked_three := levels[2].get_locked_card_count(6, candidates.size())
		var locked_short := levels[2].get_locked_card_count(6, 3)
		Log.info("PROBE 二周目 锁卡：周目=%d 候选=%d 全量锁=%d 三选锁=%d"
			% [AdventureProgress.get_round(), candidates.size(), locked_three, locked_short])
		failures += _expect(locked_three == 3, "全量候选应锁 3 张（实际 %d）" % locked_three)
		failures += _expect(locked_short == 2, "3 张候选应锁 2 张、留 1 张（实际 %d）"
			% locked_short)
		failures += _expect(levels[0].get_locked_card_count(1, 1) == 0,
			"二周目 1-1 只有 1 张候选时不能锁")
		var locked := levels[2].pick_locked_cards(ModLoader.registries, candidates, 3)
		failures += _expect(locked.size() == 3, "戴夫没挑够卡")
		var seen: Array[StringName] = []
		for card: CardDef in locked:
			failures += _expect(candidates.has(card), "戴夫挑了候选外的卡")
			failures += _expect(not card.is_upgrade(), "戴夫不该挑紫卡 / 模仿者")
			failures += _expect(not seen.has(card.id), "戴夫挑重复了同一张卡")
			seen.append(card.id)

	## 1-8 起没有 `_round2` 副本，二周目共用正本
	var eighth := BattleLevels.create_adventure(ModLoader.registries, 8, 2)
	failures += _expect(eighth != null and eighth.level_id == BattleLevels.make_id(8),
		"二周目 1-8 应共用正本")
	failures += _expect(not BattleLevels.has_round_variant(ModLoader.registries, 8),
		"1-8 不该登记二周目变体")

	## 战利品：二周目普通关 / 终关 → 钱袋，纸条关仍给纸条
	failures += _expect(LootAwards.adventure_reward(1, false, true) == LootRegistry.MONEY_BAG,
		"二周目 1-1 奖励应为钱袋")
	failures += _expect(LootAwards.adventure_reward(50, false, true) == LootRegistry.MONEY_BAG,
		"二周目 5-10 奖励应为钱袋")
	failures += _expect(LootAwards.adventure_reward(9, false, true) == LootRegistry.note_id(1),
		"二周目 1-9 仍应掉第 1 张纸条")
	return failures


## 选卡界面：前 N 张预选锁进 0..N-1，点锁住的卡不退（原版 `CrazyDavePicked`）
func _check_chooser_lock() -> int:
	var failures := 0
	var chooser := AssetRegistry.instantiate(
		"res://src/battle/card/seed_chooser_screen.tscn") as SeedChooserScreen
	if chooser == null:
		return _expect(false, "选卡界面场景实例化失败")
	add_child(chooser)
	var pool := CardRegistry.get_available(ModLoader.registries, 40, 40)
	if pool.size() < 3:
		chooser.queue_free()
		return _expect(false, "选卡候选不足 3 张，锁卡没法验")
	var three: Array[CardDef] = [pool[0], pool[1], pool[2]]
	var preselected: Array[CardDef] = [three[0], three[1]]
	failures += _expect(chooser.setup(three, 3, preselected, 2), "选卡界面装配失败")
	failures += _expect(chooser._locked_slots == [0, 1], "前 2 张应锁在 0 / 1 槽")
	chooser._on_card_clicked(0)
	failures += _expect(chooser._states[0] == SeedChooserScreen.State.IN_BANK,
		"点锁住的卡不该退回候选")
	chooser._on_card_clicked(1)
	failures += _expect(chooser._states[1] == SeedChooserScreen.State.IN_BANK,
		"点第二张锁卡也不该退回候选")
	chooser.queue_free()
	return failures
