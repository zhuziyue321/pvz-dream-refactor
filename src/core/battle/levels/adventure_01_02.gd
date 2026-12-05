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

## 原版 1-2 首周目首波要等 50 秒（`ZOMBIE_COUNTDOWN * 2`），二周目回到 18 秒。
func get_first_wave_delay(round_index: int = 1) -> float:
	if round_index == 1:
		return 50.0
	return super.get_first_wave_delay(round_index)
