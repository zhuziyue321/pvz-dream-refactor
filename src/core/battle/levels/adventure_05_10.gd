extends BattleLevel
## 冒险 5-10：屋顶·夜，**最终 boss 关**（原版僵王博士战）。
##
## 本关不选卡、不花阳光、不掉天降阳光，走传送带：
## 花盆 55 / 西瓜投手 10 / 火爆辣椒 12 / 卷心菜投手 10 / 玉米投手 5 / 寒冰菇 8
## （原版 `Challenge::GetChallengeDefinition()` 的 `IsFinalBossLevel()` 分支）。
## 开局皮带上就有 4 张（卷心菜 / 辣椒 / 卷心菜 / 寒冰菇，原版 `Challenge::StartLevel()` 塞的），
## 之后每 3.5 秒（400 tick × 0.875）来一张；出卡间隔倍率 0.875（原版
## `Challenge::UpdateConveyorBelt()` 的 `aConveyorSpeedMultiplier = 0.875`）。
##
## 僵尸全部由僵王投放，没有自然波次 / 旗帜波：`is_final_boss` 会把流程那几支关掉，
## 开战那一刻 `battle_event_start_battle` 调宿主 `spawn_final_boss()`。
## 胜负只看僵王：头收回 + 死亡动画播完 → `BattleManager` 转发 `notify_defeated()` → 判胜。
##
## 首通奖励是银向日葵（`LootAwards` 按第 50 关算，不写 `complete_loot`）。
## 机制与差异见 `docs/模块/关卡5-10.md`。

## 第 9 列（下标 8）禁种：原版 `Challenge::GetPlantingRestriction()` 对
## `IsFinalBossLevel() && theGridX >= 8` 返回 `PLANTING_NOT_HERE`，给僵王脚下留空
const LAST_PLANTABLE_COLUMN := 7
## 第 9 列禁种时弹的字幕（原版那一支原样是 `[PLANTING_NOT_HERE]`，不另给建议）
const BOSS_FEET_ADVICE := "僵王脚下种不了"

## 空盆少于这个数时三种投手掉价（原版 1955-2058：≤2 → ÷5、≤5 → ÷3）
const PULT_IDS: Array[StringName] = [&"pvz:melon_pult", &"pvz:cabbage_pult",
	&"pvz:kernel_pult"]

func _init() -> void:
	adventure_level = 50
	display_name = "5-10"
	scene_id = BattleScenes.BOSS
	## 波数只用于 `BattleLevel.is_valid()`：本关 `spawn_waves = false`，不会真发波
	wave_count = 30
	## 开战 2 秒后摄像机归位（本关没有自然波次，这个值只影响流程里的等待）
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
	## 开局塞 4 张（原版 `Challenge::StartLevel()`），并把补卡计时推到 10 秒
	conveyor_initial_cards = [&"pvz:cabbage_pult", &"pvz:jalapeno",
		&"pvz:cabbage_pult", &"pvz:ice_shroom"]
	conveyor_initial_delay = 10.0
	## 原版 `aConveyorSpeedMultiplier = 0.875`（间隔 400 / 425 / 500 / 1000 tick 各乘一遍）
	conveyor_interval_scale = 0.875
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


## 僵王脚下（第 9 列）禁种（原版 `Challenge::GetPlantingRestriction()`）
func get_cell_plant_reject_reason(_def: PlantDef, _lane: int, col: int) -> String:
	if col > LAST_PLANTABLE_COLUMN:
		return BOSS_FEET_ADVICE
	return ""


## 传送带权重：照原版 `Challenge::UpdateConveyorBelt()` 的 `IsFinalBossLevel()` 分支
##
##   1. 花盆随「场上 + 带上」的总数线性衰减：`TodAnimateCurve(0, 35, total, 55, 1)`；
##   2. 花盆按 `TodAnimateCurve` 算完后，砸车相位（`PHASE_BOSS_DROP_RV`）直接顶到 500；
##   3. 三种投手：空盆 ≤ 2 → ÷5、≤ 5 → ÷3（没盆可种，投手再刷也没用）；
##   4. 通用传送带规则：带上同款 ≥ 4 → 1、≥ 3 → 5、与上一张相同 → ÷2。
func conveyor_weight_for(card_id: StringName, weight: int, bank: SeedBank,
		battlefield: Node) -> int:
	if bank == null:
		return weight
	var manager := battlefield as BattleManager
	var on_belt := bank.count_conveyor_card(card_id)
	var total := on_belt
	if manager != null:
		total += _count_plants(manager, card_id)
	var result := weight
	if card_id == &"pvz:flower_pot":
		## 35 个（场上 + 带上）时衰减到 1：`TodAnimateCurve` 的线性插值
		var t := clampf(float(total) / 35.0, 0.0, 1.0)
		result = int(round(lerpf(float(weight), 1.0, t)))
		if manager != null and manager.is_boss_dropping_rv():
			result = 500
	elif PULT_IDS.has(card_id) and manager != null:
		var empty := manager.count_empty_flower_pots()
		if empty <= 2:
			result = int(result / 5.0)
		elif empty <= 5:
			result = int(result / 3.0)
	if on_belt >= 4:
		result = 1
	elif on_belt >= 3:
		result = mini(result, 5)
	if bank.last_conveyor_card == card_id:
		result = int(result / 2.0)
	return maxi(result, 0)


## 场上某种植物的存活数（原版 `CountPlantByType()`）
func _count_plants(manager: BattleManager, plant_id: StringName) -> int:
	var count := 0
	for plant: Plant in manager.get_plants():
		if plant != null and is_instance_valid(plant) and plant.is_alive() \
				and plant.id == plant_id:
			count += 1
	return count
