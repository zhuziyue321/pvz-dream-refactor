extends BattleLevel
## 冒险 5-10：屋顶·白天，30 波；最终 boss 关（原版僵王战，场景暂归屋顶）。
##
## 一关一个脚本：场景 / 波数 / 特殊标记都写在这里，改这一关的节奏只动本文件。
## 二周目的波数换算在 `BattleLevel.get_wave_count()`，不要在这里展开。

func _init() -> void:
	adventure_level = 50
	display_name = "5-10"
	scene_id = BattleScenes.ROOF
	wave_count = 30
	is_final_boss = true
