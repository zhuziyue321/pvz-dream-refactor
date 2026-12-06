extends BattleLevel
## 冒险 2-7：前院·夜晚，20 波（第 10 / 20 波旗帜）。
##
## 一关一个脚本：场景 / 波数 / 特殊标记都写在这里，改这一关的节奏只动本文件。
## 二周目的波数换算在 `BattleLevel.get_wave_count()`，不要在这里展开。
##
## 原版第 17 关允许表：普通 / 旗帜 / 路障 / 铁网门 / 橄榄球（铁桶 / 报纸在 17 关是 0）。
## 没有新登场僵尸；铁网门与橄榄球沿用前面的登场关。
## 墓碑变多：4 列 1、5 列 2、6 列 2、7 列 3、8 列 3（共 11 座，原版 `mLevel == 17/18/19` 那一支）。

func _init() -> void:
	adventure_level = 17
	display_name = "2-7"
	scene_id = BattleScenes.FRONT_NIGHT
	wave_count = 20
	## 本关允许出怪（原版 `gZombieAllowedLevels` 第 17 关一行；权重 0 的只由固定规则放）
	allowed_zombies = [&"pvz:normal", &"pvz:flag", &"pvz:cone", &"pvz:screen_door",
		&"pvz:football"]
	## 开场墓碑：第 4 列 1 座、第 5 列 2 座、第 6 列 2 座、第 7 列 3 座、第 8 列 3 座
	grave_stones = [
		{"col": 4, "count": 1},
		{"col": 5, "count": 2},
		{"col": 6, "count": 2},
		{"col": 7, "count": 3},
		{"col": 8, "count": 3},
	]


## 流程：预览僵尸 → 立墓碑 → 选卡 → 小推车 → 准备安放植物 → 开战 → 结算
## 首通奖励走 `LootAwards`：第 17 关是寒冰菇种子包。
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
