extends BattleLevel
## 冒险 3-10：后院·泳池，30 波；**迷你 boss 关**（原版 `LawnApp::IsMiniBossLevel()`：
## 冒险 10 / 20 / 30 / 40，二周目不按「不足 10 补 20、其余 +10」加波）。
##
## 本关是泳池篇的传送带关（原版 `Board::HasConveyorBeltSeedBank()` 含迷你 boss）：
## 不选卡、不花阳光、不掉天降阳光，皮带按权重抽 8 种植物；出怪点数照迷你 boss 乘 3
## （`ZombieWaves.MINI_BOSS_MULTIPLIER`），首波 1 秒就来。
##
## 一关一个脚本：场景 / 波数 / 特殊标记都写在这里，改这一关的节奏只动本文件。
## 二周目的波数换算在 `BattleLevel.get_wave_count()`，不要在这里展开。
##
## 原版第 30 关允许表：普通 / 旗帜 / 路障 / 铁桶 / 潜水 / 冰车 / 雪橇车 / 海豚骑士
## （撑杆跳在 30 关是 0）；冰车铺冰、雪橇脱轨、海豚跃植物的机制见
## `docs/模块/关卡3-6~3-9.md`，本关自己的传送带与奖励见 `docs/模块/关卡3-10.md`。

func _init() -> void:
	adventure_level = 30
	display_name = "3-10"
	scene_id = BattleScenes.BACKYARD
	wave_count = 30
	## 原版迷你 boss `mZombieCountDown = 100` tick：开战 1 秒就发第一波
	first_wave_delay = 1.0
	## 本关允许出怪（原版 `gZombieAllowedLevels` 第 30 关一行；旗帜只由旗帜波固定放）
	allowed_zombies = [&"pvz:normal", &"pvz:flag", &"pvz:cone", &"pvz:bucket",
		&"pvz:snorkel", &"pvz:zomboni", &"pvz:bobsled", &"pvz:dolphin_rider"]
	## 迷你 boss：二周目波数停在 30（原版 `PickZombieWaves()` 的 `!IsMiniBossLevel()` 分支）
	is_mini_boss = true
	## 传送带关：不选卡、没有阳光账户、不掉天降阳光（原版传送带卡不花阳光）
	can_choose_cards = false
	starting_sun = 0
	drop_sky_sun = false
	conveyor_mode = true
	## 卡池与权重照原版 `Challenge.cpp` 的 `mLevel == 30` 分支：
	## 莲叶 25 / 窝瓜 5 / 三线射手 25 / 缠绕水草 5 / 火爆辣椒 10 / 地刺 10 / 火炬树桩 10 / 高坚果 10
	conveyor_cards = [
		&"pvz:lily_pad",
		&"pvz:squash",
		&"pvz:threepeater",
		&"pvz:tangle_kelp",
		&"pvz:jalapeno",
		&"pvz:spikeweed",
		&"pvz:torchwood",
		&"pvz:tall_nut",
	]
	conveyor_weights = [
		{"card": &"pvz:lily_pad", "weight": 25},
		{"card": &"pvz:squash", "weight": 5},
		{"card": &"pvz:threepeater", "weight": 25},
		{"card": &"pvz:tangle_kelp", "weight": 5},
		{"card": &"pvz:jalapeno", "weight": 10},
		{"card": &"pvz:spikeweed", "weight": 10},
		{"card": &"pvz:torchwood", "weight": 10},
		{"card": &"pvz:tall_nut", "weight": 10},
	]
	## 不写 `complete_loot`：第 30 关按 `LootAwards.award_seed_index(30) = 24`
	## （`SEED_SEASHROOM`）算成海蘑菇种子包；重打 / 二周目由宿主改判钱袋


## 流程：预览僵尸 → 卡槽落下 → 小推车 → 准备安放植物 → 传送带开转 → 开战 → 结算
##
## 不选卡，所以没有 `choose_card()`；泳池白天关不挪镜头，卡槽直接落到 6000 tick 那一段
## （与 1-10 同口径），落下走 `show_seed_bank()`（传送带不能用 `set_seed_bank()`）。
## 皮带与第一波同一拍启动。
func run_flow(host: Node) -> void:
	bind_host(host)
	await preview_zombie()
	await show_seed_bank()
	await init_lawn_mover()
	await ready_set_plant()
	await start_conveyor()
	await start_battle()
	await gain()
