extends BattleLevel
## 冒险 2-5：前院·夜晚，10 波。
##
## 一关一个脚本：场景 / 波数 / 特殊标记都写在这里，改这一关的节奏只动本文件。
## 二周目的波数换算在 `BattleLevel.get_wave_count()`，不要在这里展开。
##
## 原版第 15 关是夜晚里**唯一没有开场墓碑**的一关：
## `Board::InitLevel()` 的 `AddGraveStones()` 在 `mLevel == 15` 走到 `TOD_ASSERT()`，
## 实际一座也不摆（2-4 / 2-6 的 7 座墓碑是 `mLevel == 14 || 16` 那一支）。
## 所以本关不写 `grave_stones`，`run_flow()` 里也不调 `spawn_graves()`；
## 没有墓碑，自然也没有「最后一波之后从墓碑爬僵尸」的收尾。
##
## 允许表照 `gZombieAllowedLevels` 第 15 关一行：普通 / 旗帜 / 路障 / 铁桶 / 撑杆跳 / 报纸。
## 铁网门、橄榄球、舞王在这一关都是 0；报纸只在 11 / 12 / 15 三关出现。
## 首通奖励是魅惑菇（`LootAwards.award_seed_index(15)` = 12）。

func _init() -> void:
	adventure_level = 15
	display_name = "2-5"
	scene_id = BattleScenes.FRONT_NIGHT
	wave_count = 10
	## 本关允许出怪（原版 `gZombieAllowedLevels` 第 15 关一行；权重 0 的只由固定规则放）
	allowed_zombies = [&"pvz:normal", &"pvz:flag", &"pvz:cone", &"pvz:bucket",
		&"pvz:pole_vaulter", &"pvz:newspaper"]


## 流程：预览僵尸 → 选卡 → 小推车 → 准备安放植物 → 开战 → 结算
## 本关没有墓碑，所以没有 `spawn_graves()` 这一拍。
func run_flow(host: Node) -> void:
	bind_host(host)
	await preview_zombie()
	await choose_card()
	await init_lawn_mover()
	await ready_set_plant()
	await start_battle()
	await gain()
