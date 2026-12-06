extends BattleLevel
## 冒险 1-2：前院·白天，6 波。
##
## 一关一个脚本：场景 / 波数 / 特殊标记都写在这里，改这一关的节奏只动本文件。
## 二周目的波数换算在 `BattleLevel.get_wave_count()`，不要在这里展开。

func _init() -> void:
	adventure_level = 2
	display_name = "1-2"
	scene_id = BattleScenes.FRONT_DAY
	wave_count = 6

	## 本关允许出怪（原版 `gZombieAllowedLevels` 第 2 关一行；权重 0 的只由固定规则放）
	allowed_zombies = [&"pvz:normal", &"pvz:flag"]
## 原版 1-2 首周目首波要等 50 秒（`ZOMBIE_COUNTDOWN * 2`），二周目回到 18 秒。
func get_first_wave_delay(round_index: int = 1) -> float:
	if round_index == 1:
		return 50.0
	return super.get_first_wave_delay(round_index)


## 首周目这一关仍是教程关，`mReadySetPlantTime = 0`（`IsFirstTimeAdventureMode() && aLevel <= 2`）；
## 已通关再打才播「准备…安放…植物」（Dream `adventure_01_02.gd` 同口径）。
func can_play_ready_set_plant() -> bool:
	return is_cleared()
