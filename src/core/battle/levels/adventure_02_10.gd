extends BattleLevel
## 冒险 2-10：前院·夜晚，20 波；迷你 boss 关（原版 `IsMiniBossLevel()`，二周目不加波）。
##
## 一关一个脚本：场景 / 波数 / 特殊标记都写在这里，改这一关的节奏只动本文件。
## 二周目的波数换算在 `BattleLevel.get_wave_count()`，不要在这里展开。

func _init() -> void:
	adventure_level = 20
	display_name = "2-10"
	scene_id = BattleScenes.FRONT_NIGHT
	wave_count = 20
	## 本关允许出怪（原版 `gZombieAllowedLevels` 第 20 关一行；权重 0 的只由固定规则放）
	allowed_zombies = [&"pvz:normal", &"pvz:flag", &"pvz:cone", &"pvz:screen_door", &"pvz:football", &"pvz:dancer", &"pvz:backup_dancer"]
	is_mini_boss = true
