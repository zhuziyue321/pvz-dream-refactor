extends BattleLevel
## 冒险 4-10：后院·浓雾，20 波；迷你 boss 关（原版 `IsMiniBossLevel()`，二周目不加波）。
##
## 一关一个脚本：场景 / 波数 / 特殊标记都写在这里，改这一关的节奏只动本文件。
## 二周目的波数换算在 `BattleLevel.get_wave_count()`，不要在这里展开。

func _init() -> void:
	adventure_level = 40
	display_name = "4-10"
	scene_id = BattleScenes.FOG
	wave_count = 20
	## 本关允许出怪（原版 `gZombieAllowedLevels` 第 40 关一行；权重 0 的只由固定规则放）
	allowed_zombies = [&"pvz:normal", &"pvz:flag", &"pvz:cone", &"pvz:bucket", &"pvz:jack_in_the_box", &"pvz:balloon", &"pvz:digger", &"pvz:pogo"]
	is_mini_boss = true
