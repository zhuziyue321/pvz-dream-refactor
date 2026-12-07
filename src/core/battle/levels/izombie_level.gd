extends BattleLevel
## 益智模式「我是僵尸」的公共底座（原版 `GAMEMODE_PUZZLE_I_ZOMBIE_1..9` + `_ENDLESS`）
##
## 和解谜页的「花瓶终结者」是对称的一套：
##   · 场上没有玩家植物，只有**纸板植物**（棕褐剪影，照常攻击 / 产阳光被禁）；
##   · 每行第 0 列外一颗脑子（280 血，僵尸攻击框压到左沿 ≤20 才开始啃）；
##   · 卡槽里是**僵尸卡**：点草坪放僵尸，普通僵尸只能放红线右侧，蹦极只能投到植物区；
##   · 吃光 5 颗脑子判胜；僵尸走出左沿只是退场，不判负（`BattleManager` 的我是僵尸分支）；
##   · 阳光 150 开局、不掉天空阳光、没有小推车、没有波次。
##
## 植物盘逐格抄 `Challenge::IZombieInitLevel()`（`Lawn/Challenge.cpp` 4971~5197）；
## 卡组抄 `Board::InitLevel()` 的 `GAMEMODE_PUZZLE_I_ZOMBIE_*` 分支（`Lawn/Board.cpp` 1793~1879）。
## 无尽关按原版 `mSurvivalStage` 的思路做简化：每轮 8 株向日葵 / 小喷菇 + 17 株轮换阵型。

## 九张盘（下标 = 解谜页「我是僵尸」组内的序号，见 `ChallengeDefs.puzzle_local_index()`）
const STAGES: Array = [
	## 1 僵尸公敌（4 列）
	{
		"columns": 4,
		"cards": [&"pvz:normal", &"pvz:bucket", &"pvz:football"],
		"layout": [
			{"plant": &"pvz:sunflower", "col": 3, "row": 2},
			{"plant": &"pvz:sunflower", "col": 3, "row": 3},
			{"plant": &"pvz:sunflower", "count": 7},
			{"plant": &"pvz:squash", "count": 3},
			{"plant": &"pvz:peashooter", "count": 6},
			{"plant": &"pvz:snow_pea", "count": 2},
		],
	},
	## 2 僵尸公敌2（4 列）
	{
		"columns": 4,
		"cards": [&"pvz:normal", &"pvz:screen_door", &"pvz:bucket"],
		"layout": [
			{"plant": &"pvz:spikeweed", "col": 3, "row": 0},
			{"plant": &"pvz:sunflower", "col": 2, "row": 0},
			{"plant": &"pvz:sunflower", "col": 3, "row": 3},
			{"plant": &"pvz:spikeweed", "count": 1, "row": 0},
			{"plant": &"pvz:peashooter", "count": 1, "row": 0},
			{"plant": &"pvz:snow_pea", "count": 2, "row": 3},
			{"plant": &"pvz:sunflower", "count": 1, "row": 3},
			{"plant": &"pvz:sunflower", "count": 4},
			{"plant": &"pvz:spikeweed", "count": 2},
			{"plant": &"pvz:snow_pea", "count": 2},
			{"plant": &"pvz:peashooter", "count": 4},
		],
	},
	## 3 地道战（4 列）
	{
		"columns": 4,
		"cards": [&"pvz:normal", &"pvz:bucket", &"pvz:digger"],
		"layout": [
			{"plant": &"pvz:potato_mine", "col": 3, "row": 0},
			{"plant": &"pvz:sunflower", "col": 2, "row": 0},
			{"plant": &"pvz:potato_mine", "col": 2, "row": 2},
			{"plant": &"pvz:sunflower", "col": 2, "row": 4},
			{"plant": &"pvz:torchwood", "col": 3, "row": 3},
			{"plant": &"pvz:torchwood", "count": 2, "right_only": true},
			{"plant": &"pvz:sunflower", "count": 5},
			{"plant": &"pvz:peashooter", "count": 7},
			{"plant": &"pvz:split_pea", "count": 1},
		],
	},
	## 4 完全防御（4 列）
	{
		"columns": 4,
		"cards": [&"pvz:normal", &"pvz:bucket", &"pvz:ladder"],
		"layout": [
			{"plant": &"pvz:wall_nut", "col": 3, "row": 0},
			{"plant": &"pvz:sunflower", "col": 2, "row": 0},
			{"plant": &"pvz:wall_nut", "col": 3, "row": 1},
			{"plant": &"pvz:wall_nut", "col": 3, "row": 2},
			{"plant": &"pvz:sunflower", "col": 2, "row": 2},
			{"plant": &"pvz:wall_nut", "col": 3, "row": 3},
			{"plant": &"pvz:wall_nut", "col": 3, "row": 4},
			{"plant": &"pvz:sunflower", "col": 2, "row": 4},
			{"plant": &"pvz:peashooter", "count": 1, "row": 0},
			{"plant": &"pvz:snow_pea", "count": 1, "row": 1},
			{"plant": &"pvz:fume_shroom", "count": 2, "row": 2},
			{"plant": &"pvz:snow_pea", "count": 1, "row": 3},
			{"plant": &"pvz:peashooter", "count": 1, "row": 4},
			{"plant": &"pvz:peashooter", "count": 2},
			{"plant": &"pvz:sunflower", "count": 4},
		],
	},
	## 5 死亡气球（4 列）
	{
		"columns": 4,
		"cards": [&"pvz:normal", &"pvz:bucket", &"pvz:bungee", &"pvz:balloon"],
		"layout": [
			{"plant": &"pvz:sunflower", "col": 3, "row": 2},
			{"plant": &"pvz:sunflower", "col": 3, "row": 3},
			{"plant": &"pvz:cactus", "count": 1, "row": 1},
			{"plant": &"pvz:cactus", "count": 1, "row": 4},
			{"plant": &"pvz:magnet_shroom", "count": 1},
			{"plant": &"pvz:sunflower", "count": 5},
			{"plant": &"pvz:peashooter", "count": 8},
			{"plant": &"pvz:snow_pea", "count": 2},
		],
	},
	## 6 力拔山河（5 列）
	{
		"columns": 5,
		"cards": [&"pvz:normal", &"pvz:pole_vaulter", &"pvz:bucket", &"pvz:gargantuar"],
		"layout": [
			{"plant": &"pvz:garlic", "col": 4, "row": 1},
			{"plant": &"pvz:garlic", "col": 4, "row": 3},
			{"plant": &"pvz:sunflower", "count": 3, "row": 1},
			{"plant": &"pvz:sunflower", "count": 3, "row": 3},
			{"plant": &"pvz:torchwood", "count": 2, "right_only": true},
			{"plant": &"pvz:sunflower", "count": 2},
			{"plant": &"pvz:spikeweed", "count": 3},
			{"plant": &"pvz:snow_pea", "count": 1},
			{"plant": &"pvz:peashooter", "count": 5},
			{"plant": &"pvz:squash", "count": 2},
			{"plant": &"pvz:kernel_pult", "count": 2},
		],
	},
	## 7 太空舞步（5 列）
	{
		"columns": 5,
		"cards": [&"pvz:normal", &"pvz:pole_vaulter", &"pvz:bucket", &"pvz:dancer"],
		"layout": [
			{"plant": &"pvz:sunflower", "col": 4, "row": 2},
			{"plant": &"pvz:sunflower", "col": 4, "row": 4},
			{"plant": &"pvz:sunflower", "count": 6},
			{"plant": &"pvz:potato_mine", "count": 9},
			{"plant": &"pvz:chomper", "count": 8},
		],
	},
	## 8 飞檐走壁（5 列）
	{
		"columns": 5,
		"cards": [&"pvz:imp", &"pvz:cone", &"pvz:bucket", &"pvz:bungee",
			&"pvz:digger", &"pvz:ladder"],
		"layout": [
			{"plant": &"pvz:wall_nut", "count": 3, "right_only": true},
			{"plant": &"pvz:magnet_shroom", "count": 2},
			{"plant": &"pvz:peashooter", "count": 8},
			{"plant": &"pvz:squash", "count": 2},
			{"plant": &"pvz:potato_mine", "count": 2},
			{"plant": &"pvz:sunflower", "count": 8},
		],
	},
	## 9 大混战（6 列）
	{
		"columns": 6,
		"cards": [&"pvz:imp", &"pvz:cone", &"pvz:pole_vaulter", &"pvz:bucket",
			&"pvz:bungee", &"pvz:digger", &"pvz:ladder", &"pvz:football"],
		"layout": [
			{"plant": &"pvz:tall_nut", "col": 5, "row": 1},
			{"plant": &"pvz:torchwood", "col": 5, "row": 3},
			{"plant": &"pvz:potato_mine", "count": 4, "row": 0},
			{"plant": &"pvz:sunflower", "count": 2, "row": 0},
			{"plant": &"pvz:sunflower", "count": 2, "row": 1},
			{"plant": &"pvz:threepeater", "count": 1, "row": 1},
			{"plant": &"pvz:snow_pea", "count": 1, "row": 1},
			{"plant": &"pvz:split_pea", "count": 1, "row": 1},
			{"plant": &"pvz:chomper", "count": 3, "row": 2},
			{"plant": &"pvz:sunflower", "count": 2, "row": 2},
			{"plant": &"pvz:squash", "count": 1, "row": 2},
			{"plant": &"pvz:peashooter", "count": 3, "row": 3},
			{"plant": &"pvz:sunflower", "count": 2, "row": 3},
			{"plant": &"pvz:sunflower", "count": 1, "row": 4},
			{"plant": &"pvz:fume_shroom", "count": 1, "row": 4},
			{"plant": &"pvz:scaredy_shroom", "count": 1, "row": 4},
			{"plant": &"pvz:starfruit", "count": 1, "row": 4},
			{"plant": &"pvz:split_pea", "count": 1, "row": 4},
			{"plant": &"pvz:magnet_shroom", "count": 1, "row": 4},
		],
	},
]
## 无尽卡组（原版 9 张）
const ENDLESS_CARDS: Array[StringName] = [&"pvz:imp", &"pvz:cone", &"pvz:pole_vaulter",
	&"pvz:bucket", &"pvz:bungee", &"pvz:digger", &"pvz:ladder", &"pvz:football", &"pvz:dancer"]
## 无尽公共前排：向日葵 + 小喷菇共 8 株（原版 `aSunflowerCount + aPuffshroomCount`）
const ENDLESS_SUN_PLANTS := 8

## 用九张盘里的第几张（0..8）；无尽关不看这个
var stage_index: int = 0
## 本关在挑战表里的下标（`ChallengeDefs.ENTRIES` / `PlayerChallenge...` 的 key）
var challenge_index: int = -1


func _init() -> void:
	## 一关一个脚本：子类在 `configure()` 里写挑战下标 / 名字 / 用第几盘
	display_name = ""
	adventure_level = 0
	## 我是僵尸都在白天前院
	scene_id = BattleScenes.FRONT_DAY
	## 解谜关没有波次（`configure_flow()` 会关掉发波）；20 只为通过关卡数据校验 / 对齐原版表
	wave_count = 20
	camera_init_x = BattleCamera.CAM_POS_ORI
	can_choose_cards = false
	starting_sun = 150
	drop_sky_sun = false
	has_lawn_mowers = false
	show_shovel = false
	is_izombie = true
	configure()
	var stage: Dictionary = STAGES[clampi(stage_index, 0, STAGES.size() - 1)]
	izombie_plant_columns = int(stage["columns"])
	starting_cards = _to_card_ids(stage["cards"] as Array)
	card_slot_count = starting_cards.size()
	for entry: Dictionary in (stage["layout"] as Array):
		izombie_layout.append(entry)
	if is_izombie_endless:
		izombie_plant_columns = 5
		starting_cards = []
		for card: StringName in ENDLESS_CARDS:
			starting_cards.append(card)
		card_slot_count = starting_cards.size()


func _to_card_ids(raw: Array) -> Array[StringName]:
	var cards: Array[StringName] = []
	for card: Variant in raw:
		cards.append(StringName(card))
	return cards


## 子类覆写：写挑战表下标 / 显示名 / 用第几盘（无尽关把 [member is_izombie_endless] 打开）
func configure() -> void:
	pass


func run_flow(host: Node) -> void:
	bind_host(host)
	await set_seed_bank()
	if _is_cancelled():
		return
	await izombie_battle()
	if _is_cancelled():
		return
	## 无尽永远不判胜，没有颁奖
	if not is_izombie_endless:
		await gain()


## 无尽第 [param stage] 轮的植物盘（0 起）：8 株产阳光植物 + 17 株按轮轮换的阵型，共 25 格
##
## 原版按 `mSurvivalStage` 随机挑「输出 / 爆炸 / 倾斜 / 穿刺 / 恢复 / 综合 / 控制 / 即死」阵；
## 这里按轮次轮流取三种，数量对齐原版 25 格（5 列 × 5 行）。
func get_izombie_layout(stage: int = 0) -> Array[Dictionary]:
	if not is_izombie_endless:
		return izombie_layout
	var puff := 0
	if stage == 1:
		puff = 1
	elif stage >= 2:
		puff = clampi(2 + floori(float(stage) / 3.0), 2, 5)
	var layout: Array[Dictionary] = [
		{"plant": &"pvz:sunflower", "count": ENDLESS_SUN_PLANTS - puff},
	]
	if puff > 0:
		layout.append({"plant": &"pvz:puff_shroom", "count": puff})
	match stage % 3:
		0:
			layout.append({"plant": &"pvz:snow_pea", "count": 9})
			layout.append({"plant": &"pvz:split_pea", "count": 4})
			layout.append({"plant": &"pvz:repeater", "count": 4})
		1:
			layout.append({"plant": &"pvz:potato_mine", "count": 9})
			layout.append({"plant": &"pvz:chomper", "count": 8})
		_:
			layout.append({"plant": &"pvz:wall_nut", "count": 1, "right_only": true})
			layout.append({"plant": &"pvz:torchwood", "count": 1, "right_only": true})
			layout.append({"plant": &"pvz:potato_mine", "count": 1})
			layout.append({"plant": &"pvz:chomper", "count": 2})
			layout.append({"plant": &"pvz:peashooter", "count": 1})
			layout.append({"plant": &"pvz:split_pea", "count": 1})
			layout.append({"plant": &"pvz:kernel_pult", "count": 1})
			layout.append({"plant": &"pvz:threepeater", "count": 1})
			layout.append({"plant": &"pvz:snow_pea", "count": 1})
			layout.append({"plant": &"pvz:squash", "count": 1})
			layout.append({"plant": &"pvz:fume_shroom", "count": 1})
			layout.append({"plant": &"pvz:umbrella_leaf", "count": 1})
			layout.append({"plant": &"pvz:starfruit", "count": 1})
			layout.append({"plant": &"pvz:magnet_shroom", "count": 1})
			layout.append({"plant": &"pvz:spikeweed", "count": 2})
	return layout


## 无尽：一轮吃完把轮数落盘（原版 `PuzzleSaveStreak()`；输了也不丢）
func on_izombie_round_cleared(round: int) -> void:
	if not is_izombie_endless:
		return
	var record := ChallengeProgress.save_izombie_streak(challenge_index, round)
	Log.info("我是僵尸无尽：第 %d 轮清完，最高记录 %d" % [round, record])
