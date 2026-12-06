extends BattleLevel
## 冒险 2-6：前院·夜晚，10 波。
##
## 一关一个脚本：场景 / 波数 / 特殊标记都写在这里，改这一关的节奏只动本文件。
## 二周目的波数换算在 `BattleLevel.get_wave_count()`，不要在这里展开。
##
## 原版第 16 关允许表：普通 / 旗帜 / 路障 / 橄榄球（铁桶 / 报纸 / 铁网门在 16 关都是 0）。
## 橄榄球僵尸是这一关的新登场僵尸（`starting_level == 16`，原版中段与最后一波各固定一只）。
## 墓碑照第 14 关那一支：5 列 1、6 列 1、7 列 2、8 列 3（共 7 座，原版 `mLevel == 14 || == 16`）。

func _init() -> void:
	adventure_level = 16
	display_name = "2-6"
	scene_id = BattleScenes.FRONT_NIGHT
	wave_count = 10
	## 本关允许出怪（原版 `gZombieAllowedLevels` 第 16 关一行；权重 0 的只由固定规则放）
	allowed_zombies = [&"pvz:normal", &"pvz:flag", &"pvz:cone", &"pvz:football"]
	## 开场墓碑：第 5 列 1 座、第 6 列 1 座、第 7 列 2 座、第 8 列 3 座
	grave_stones = [
		{"col": 5, "count": 1},
		{"col": 6, "count": 1},
		{"col": 7, "count": 2},
		{"col": 8, "count": 3},
	]


## 流程：预览僵尸 → 立墓碑 → 选卡 → 小推车 → 准备安放植物 → 开战 → 结算
## 首通奖励走 `LootAwards`：第 16 关是胆小菇种子包。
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
