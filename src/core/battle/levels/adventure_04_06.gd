extends BattleLevel
## 冒险 4-6：后院·浓雾，10 波。
##
## 一关一个脚本：场景 / 波数 / 特殊标记都写在这里，改这一关的节奏只动本文件。
## 二周目的波数换算在 `BattleLevel.get_wave_count()`，不要在这里展开。

func _init() -> void:
	adventure_level = 36
	display_name = "4-6"
	scene_id = BattleScenes.FOG
	wave_count = 10
