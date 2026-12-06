extends BattleLevel
## 冒险 1-8：前院·白天，10 波；铁桶僵尸第一次登场（第 1 波就可能出）。
##
## 一关一个脚本：场景 / 波数 / 特殊标记都写在这里，改这一关的节奏只动本文件。
## 二周目的波数换算在 `BattleLevel.get_wave_count()`，不要在这里展开。
## 流程走基类的默认串（展示僵尸 → 选卡 → 小推车 → 准备安放植物 → 开战 → 战利品）。

func _init() -> void:
	adventure_level = 8
	display_name = "1-8"
	scene_id = BattleScenes.FRONT_DAY
	wave_count = 10
	## 本关允许出怪（原版 `gZombieAllowedLevels` 第 8 关一行；权重 0 的只由固定规则放）
	allowed_zombies = [&"pvz:normal", &"pvz:flag", &"pvz:cone", &"pvz:bucket"]
	## 原版本关通关奖励是双发射手种子包（= `LootAwards.award_plant_id(8)`）
	complete_loot = "repeater_seed_packet"
