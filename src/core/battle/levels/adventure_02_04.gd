extends BattleLevel
## 冒险 2-4：前院·夜晚，20 波。
##
## 一关一个脚本：场景 / 波数 / 特殊标记都写在这里，改这一关的节奏只动本文件。
## 二周目的波数换算在 `BattleLevel.get_wave_count()`，不要在这里展开。
##
## 原版第 14 关允许表：普通 / 旗帜 / 路障 / 撑杆跳 / 铁网门（铁桶、报纸在 14 关都是 0）。
## 墓碑比前三关多：5 列 1、6 列 1、7 列 2、8 列 3（共 7 座，原版 `mLevel == 14` 那一支）。

func _init() -> void:
	adventure_level = 14
	display_name = "2-4"
	scene_id = BattleScenes.FRONT_NIGHT
	wave_count = 20
	## 本关允许出怪（原版 `gZombieAllowedLevels` 第 14 关一行；权重 0 的只由固定规则放）
	allowed_zombies = [&"pvz:normal", &"pvz:flag", &"pvz:cone", &"pvz:pole_vaulter",
		&"pvz:screen_door"]
	## 开场墓碑：第 5 列 1 座、第 6 列 1 座、第 7 列 2 座、第 8 列 3 座
	grave_stones = [
		{"col": 5, "count": 1},
		{"col": 6, "count": 1},
		{"col": 7, "count": 2},
		{"col": 8, "count": 3},
	]


## 流程：预览僵尸 → 立墓碑 → 选卡 → 小推车 → 准备安放植物 → 开战 → 结算
func run_flow(host: Node) -> void:
	bind_host(host)
	## 戴夫的卡槽推销排在开场预览之前（原版 `CutScene` 的开场段）
	await dave_sell_card_slot()
	await preview_zombie()
	await spawn_graves()
	await choose_card()
	await init_lawn_mover()
	await ready_set_plant()
	await start_battle()
	await gain()
