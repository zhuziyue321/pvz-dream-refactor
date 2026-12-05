extends BattleLevel
## 冒险 3-2：后院·泳池，20 波。
##
## 一关一个脚本：场景 / 波数 / 特殊标记都写在这里，改这一关的节奏只动本文件。
## 二周目的波数换算在 `BattleLevel.get_wave_count()`，不要在这里展开。

func _init() -> void:
	adventure_level = 22
	display_name = "3-2"
	scene_id = BattleScenes.BACKYARD
	wave_count = 20
