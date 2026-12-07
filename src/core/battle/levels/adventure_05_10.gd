extends BattleLevel
## 冒险 5-10：屋顶·夜，**最终 boss 关**（原版僵王博士战）。
##
## 本关不选卡、不花阳光、不掉天降阳光，走传送带：
## 花盆 55 / 西瓜投手 10 / 火爆辣椒 12 / 卷心菜投手 10 / 玉米投手 5 / 寒冰菇 8
## （原版 `Challenge::UpdateConveyorBelt()` 的 `IsFinalBossLevel()` 分支），
## 补卡间隔 ×0.5（出卡翻倍），开战 2 秒后来第一张。
##
## 僵尸全部由僵王投放，没有自然波次 / 旗帜波：`is_final_boss` 会把流程那几支关掉，
## 开战那一刻 `battle_event_start_battle` 调宿主 `spawn_final_boss()`。
## 胜负只看僵王：头收回完毕 → `BattleManager._on_boss_defeated()` → `flow.finish_battle()`。
##
## 首通奖励是银向日葵（`LootAwards` 按第 50 关算，不写 `complete_loot`）。
## 机制与差异见 `docs/模块/关卡5-10.md`。

func _init() -> void:
	adventure_level = 50
	display_name = "5-10"
	scene_id = BattleScenes.BOSS
	## 波数只用于 `BattleLevel.is_valid()`：本关 `spawn_waves = false`，不会真发波
	wave_count = 30
	## 开战 2 秒滑进第一张卡（原版同一支传 200 tick）
	first_wave_delay = 2.0
	## 进关直接停草坪，不走「先拍房子」的入场镜头（原版僵王关 CAM_POS_ORI）
	camera_init_x = BattleCamera.CAM_POS_ORI
	## 原版 `gZombieAllowedLevels` 第 50 关一行：只作兜底，实际出怪走 `boss_zombie_pool`
	allowed_zombies = [&"pvz:normal", &"pvz:flag", &"pvz:cone", &"pvz:bucket",
		&"pvz:jack_in_the_box", &"pvz:bungee", &"pvz:ladder", &"pvz:catapult",
		&"pvz:gargantuar", &"pvz:imp"]
	## 僵王投放表（原版 `gBossZombieList`）：35 秒后从这里随机，第 1 行去掉巨人
	boss_zombie_pool = [&"pvz:cone", &"pvz:bucket", &"pvz:football", &"pvz:pole_vaulter",
		&"pvz:jack_in_the_box", &"pvz:ladder", &"pvz:zomboni", &"pvz:catapult",
		&"pvz:pogo", &"pvz:newspaper", &"pvz:screen_door", &"pvz:gargantuar"]
	is_final_boss = true
	## 传送带关：不选卡、没有阳光账户、不掉天降阳光
	can_choose_cards = false
	starting_sun = 0
	drop_sky_sun = false
	conveyor_mode = true
	conveyor_initial_delay = 2.0
	## 僵王战出卡翻倍（Dream `set_conveyor_card_interval_scale(0.5)`）
	conveyor_interval_scale = 0.5
	conveyor_cards = [&"pvz:flower_pot", &"pvz:melon_pult", &"pvz:jalapeno",
		&"pvz:cabbage_pult", &"pvz:kernel_pult", &"pvz:ice_shroom"]
	conveyor_weights = [
		{"card": &"pvz:flower_pot", "weight": 55},
		{"card": &"pvz:melon_pult", "weight": 10},
		{"card": &"pvz:jalapeno", "weight": 12},
		{"card": &"pvz:cabbage_pult", "weight": 10},
		{"card": &"pvz:kernel_pult", "weight": 5},
		{"card": &"pvz:ice_shroom", "weight": 8},
	]


## 流程：铺 4 列花盆 → 镜头归位 → 卡槽落下 → 小推车 → 准备安放植物 →
## 传送带开转 → 开战（僵王登场）→ 结算
##
## 没有预览僵尸 / 选卡：本关一只都不自然出，僵王开战即出场。
func run_flow(host: Node) -> void:
	bind_host(host)
	await plant_flower_pot_columns(4)
	await camera_back()
	await show_seed_bank()
	await init_lawn_mover()
	await ready_set_plant()
	await start_conveyor()
	await start_battle()
	await gain()


## 传送带动权重：花盆按场上空盆与带上存量浮动（照 Dream `ZombossConveyorWeightRule`）
##
##   · 场上空花盆 ≤ 5 → 花盆权重 ×0.5（没什么空盆要填了）；
##   · 带上花盆 ≥ 4 → 寒冰菇 / 火爆辣椒 ×2（把位置让给打僵王的两张）。
func conveyor_weight_for(card_id: StringName, weight: int, bank: SeedBank,
		battlefield: Node) -> int:
	var manager := battlefield as BattleManager
	if card_id == &"pvz:flower_pot":
		if manager != null and manager.count_empty_flower_pots() <= 5:
			return int(weight * 0.5)
		return weight
	if card_id == &"pvz:ice_shroom" or card_id == &"pvz:jalapeno":
		if bank != null and bank.count_conveyor_card(&"pvz:flower_pot") >= 4:
			return weight * 2
	return weight
