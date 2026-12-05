extends BattleLevel
## 冒险 1-6：前院·白天，10 波。
##
## 一关一个脚本：场景 / 波数 / 特殊标记都写在这里，改这一关的节奏只动本文件。
## 二周目的波数换算在 `BattleLevel.get_wave_count()`，不要在这里展开。

func _init() -> void:
	adventure_level = 6
	display_name = "1-6"
	scene_id = BattleScenes.FRONT_DAY
	wave_count = 10
	## 本关允许出怪（原版 `gZombieAllowedLevels` 第 6 关一行；权重 0 的只由固定规则放）
	allowed_zombies = [&"pvz:normal", &"pvz:flag", &"pvz:cone", &"pvz:pole_vaulter"]
