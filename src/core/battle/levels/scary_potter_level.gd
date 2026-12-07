extends BattleLevel
## 益智模式「花瓶终结者」的公共底座（原版 `GAMEMODE_SCARY_POTTER_1..9` + `_ENDLESS`）
##
## 和冒险 4-5 是同一套罐子玩法，但那一关是「三批 + 批间戴夫台词」，它留在
## `adventure_04_05.gd` 里；这里只服务解谜页那 10 张卡：
##   · **一关一盘**：罐子一次摆满（列段照 `Challenge::ScaryPotterPopulate()` 逐条抄）；
##   · 没有选卡、没有看僵尸、没有小推车（原版 `Board::InitLawnMowers()` 的
##     `!IsScaryPotterLevel()` 分支）；卡槽只有 1 张樱桃炸弹、阳光 0、天空不掉阳光；
##   · 「罐空 + 场上无活僵尸」判胜（原版 `ScaryPotterIsCompleted()`），首次通关掉奖杯；
##   · 无尽关（`is_pot_endless`）每轮清完不判胜：记轮数 → 清场 → 摆下一轮。
##
## 九张盘的内容 / 列段逐项抄 `Challenge::ScaryPotterPopulate()` 的 `mLevel == 0..8` 分支
## （`columns` 就是原文的「9 列里踢掉 `ScaryPotterDontPlaceInCol()` 那几列」，每列 5 行）。
## 第 9 张（破坏之王）多一只**僵尸脸**巨人罐：原版 `ScaryPotterChangePotType(ZOMBIE)` 把
## 巨人罐换成 `POT_ZOMBIE` 外观，提前告诉玩家「这一罐里是巨人」。

## 九张盘（下标 = 解谜页「花瓶」组内的序号，见 `ChallengeDefs.puzzle_local_index()`）
const STAGES: Array = [
	## 1 花瓶终结者：第 5~9 列（踢 0~3），15 株植物 + 10 只僵尸
	{
		"columns": [4, 5, 6, 7, 8],
		"hint_pots": 2,
		"plants": {"pvz:peashooter": 5, "pvz:snow_pea": 5, "pvz:squash": 5},
		"zombies": {"pvz:normal": 6, "pvz:bucket": 3, "pvz:jack_in_the_box": 1},
	},
	## 2 一路向左：第 4~8 列（踢 0/1/2/8），15 株植物 + 10 只僵尸
	{
		"columns": [3, 4, 5, 6, 7],
		"hint_pots": 2,
		"plants": {"pvz:repeater": 7, "pvz:snow_pea": 3, "pvz:wall_nut": 3,
			"pvz:potato_mine": 2},
		"zombies": {"pvz:normal": 6, "pvz:bucket": 3, "pvz:jack_in_the_box": 1},
	},
	## 3 第3个花瓶：第 4~9 列（踢 0/1/2），18 株植物 + 12 只僵尸
	{
		"columns": [3, 4, 5, 6, 7, 8],
		"hint_pots": 2,
		"plants": {"pvz:repeater": 6, "pvz:snow_pea": 4, "pvz:squash": 2,
			"pvz:hypno_shroom": 3, "pvz:wall_nut": 3},
		"zombies": {"pvz:normal": 8, "pvz:bucket": 2, "pvz:dancer": 1,
			"pvz:jack_in_the_box": 1},
	},
	## 4 连锁反应：第 3~9 列（踢 0/1），19 株植物 + 16 只僵尸
	{
		"columns": [2, 3, 4, 5, 6, 7, 8],
		"hint_pots": 2,
		"plants": {"pvz:puff_shroom": 11, "pvz:hypno_shroom": 4, "pvz:repeater": 4},
		"zombies": {"pvz:jack_in_the_box": 8, "pvz:normal": 7, "pvz:football": 1},
	},
	## 5 金属狂潮：第 3~9 列，20 株植物 + 15 只僵尸
	{
		"columns": [2, 3, 4, 5, 6, 7, 8],
		"hint_pots": 2,
		"plants": {"pvz:repeater": 6, "pvz:pumpkin": 3, "pvz:squash": 4,
			"pvz:hypno_shroom": 2, "pvz:snow_pea": 2, "pvz:magnet_shroom": 3},
		"zombies": {"pvz:normal": 6, "pvz:bucket": 5, "pvz:jack_in_the_box": 1,
			"pvz:football": 3},
	},
	## 6 胆怯的制陶工：第 3~9 列，20 株植物 + 15 只僵尸
	{
		"columns": [2, 3, 4, 5, 6, 7, 8],
		"hint_pots": 2,
		"plants": {"pvz:repeater": 7, "pvz:squash": 2, "pvz:tall_nut": 5,
			"pvz:threepeater": 2, "pvz:torchwood": 4},
		"zombies": {"pvz:normal": 7, "pvz:pole_vaulter": 5, "pvz:football": 2,
			"pvz:jack_in_the_box": 1},
	},
	## 7 戏法时刻：第 4~9 列（踢 0/1/2），19 株植物 + 11 只僵尸
	{
		"columns": [3, 4, 5, 6, 7, 8],
		"hint_pots": 2,
		"plants": {"pvz:spikeweed": 13, "pvz:wall_nut": 3, "pvz:squash": 3},
		"zombies": {"pvz:normal": 10, "pvz:bucket": 1},
	},
	## 8 连锁反应之二：第 3~9 列，19 株植物 + 16 只僵尸
	{
		"columns": [2, 3, 4, 5, 6, 7, 8],
		"hint_pots": 2,
		"plants": {"pvz:puff_shroom": 7, "pvz:tall_nut": 3, "pvz:squash": 5,
			"pvz:repeater": 4},
		"zombies": {"pvz:jack_in_the_box": 8, "pvz:normal": 4, "pvz:pogo": 4},
	},
	## 9 破坏之王：第 3~9 列，20 株植物 + 15 只僵尸（其中一只巨人罐刷成僵尸脸提前示警）
	{
		"columns": [2, 3, 4, 5, 6, 7, 8],
		"hint_pots": 2,
		"zombie_hint_pots": 1,
		"plants": {"pvz:repeater": 6, "pvz:snow_pea": 2, "pvz:peashooter": 2,
			"pvz:threepeater": 2, "pvz:squash": 5, "pvz:potato_mine": 1,
			"pvz:wall_nut": 1, "pvz:plantern": 1},
		"zombies": {"pvz:normal": 8, "pvz:bucket": 5, "pvz:jack_in_the_box": 1,
			"pvz:gargantuar": 1},
	},
]
## 无尽关前两轮 = 冒险 4-5 的前两批；第 3 轮起换成「更多植物 + 巨人」的满盘
const ENDLESS_OPENING: Array = [
	{
		"columns": [6, 7, 8],
		"hint_pots": 0,
		"plants": {"pvz:peashooter": 5, "pvz:squash": 5},
		"zombies": {"pvz:normal": 4, "pvz:bucket": 1},
	},
	{
		"columns": [5, 6, 7, 8],
		"hint_pots": 2,
		"plants": {"pvz:peashooter": 4, "pvz:snow_pea": 5, "pvz:squash": 4},
		"zombies": {"pvz:normal": 5, "pvz:bucket": 1, "pvz:football": 1},
	},
	{
		"columns": [3, 4, 5, 6, 7],
		"hint_pots": 2,
		"plants": {"pvz:repeater": 7, "pvz:squash": 2, "pvz:snow_pea": 3,
			"pvz:wall_nut": 3},
		"zombies": {"pvz:normal": 6, "pvz:bucket": 3, "pvz:jack_in_the_box": 1},
	},
]
## 无尽满盘（第 3 轮起）：20 株植物 + 1 阳光罐 + 15 只僵尸，刚好铺满第 3~9 列 35 格
const ENDLESS_FULL := {
	"columns": [2, 3, 4, 5, 6, 7, 8],
	"hint_pots": 2,
	"plants": {"pvz:repeater": 6, "pvz:snow_pea": 2, "pvz:peashooter": 1,
		"pvz:threepeater": 2, "pvz:squash": 5, "pvz:potato_mine": 1,
		"pvz:wall_nut": 1, "pvz:plantern": 1},
	"sun_pots": 1,
	"zombies": {"pvz:normal": 8, "pvz:bucket": 5, "pvz:jack_in_the_box": 1,
		"pvz:gargantuar": 1},
}

## 用九张盘里的第几张（0..8）；无尽关不看这个
var stage_index: int = 0
## 本关在挑战表里的下标（`ChallengeDefs.ENTRIES` / `PlayerProfile.challenge_records` 的 key）
var challenge_index: int = -1


func _init() -> void:
	## 一关一个脚本：子类在 `configure()` 里写挑战下标 / 名字 / 用第几盘
	display_name = ""
	scene_id = BattleScenes.FRONT_NIGHT
	## 解谜关没有波次（僵尸只从罐子里出来）；20 只为与原版 `gZombieWaves` 第 35 关对齐
	wave_count = 20
	camera_init_x = BattleCamera.CAM_POS_ORI
	can_choose_cards = false
	card_slot_count = 1
	starting_cards = [&"pvz:cherry_bomb"]
	starting_sun = 0
	drop_sky_sun = false
	has_lawn_mowers = false
	is_pot_mode = true
	configure()
	if is_pot_endless:
		## 无尽第一轮：和冒险 4-5 同一张盘；之后每轮由 `get_pot_stage()` 现算
		pot_batches = [ENDLESS_OPENING[0]]
	else:
		pot_batches = [STAGES[clampi(stage_index, 0, STAGES.size() - 1)]]


## 子类覆写：写挑战表下标 / 显示名 / 用第几盘（无尽关把 [member is_pot_endless] 打开）
func configure() -> void:
	pass


func run_flow(host: Node) -> void:
	bind_host(host)
	## 进关就摆满一盘（原版 `ScaryPotterPopulate()` 在 `InitLevel` 里一次摆完，没有开场台词）
	await spawn_pots(0)
	if _is_cancelled():
		return
	await set_seed_bank()
	if _is_cancelled():
		return
	await pot_battle()
	await gain()


## 第 [param stage] 轮（0 起）的罐子配置；无尽关第 3 轮起按轮次加巨人、减普通僵尸
func get_pot_stage(stage: int) -> Dictionary:
	if not is_pot_endless:
		return super.get_pot_stage(stage)
	if stage < 0:
		return {}
	if stage < ENDLESS_OPENING.size():
		return ENDLESS_OPENING[stage]
	## 原版：`extra = ClampInt(mSurvivalStage / 10, 0, 8)`；
	## 普通僵尸 8 - extra、巨人 1 + extra，总数恒为 15
	var extra := clampi(stage / 10, 0, 8)
	var config: Dictionary = ENDLESS_FULL.duplicate(true)
	var zombies: Dictionary = config["zombies"]
	zombies["pvz:normal"] = 8 - extra
	zombies["pvz:gargantuar"] = 1 + extra
	config["zombie_hint_pots"] = extra + 1
	return config


## 无尽：一轮清完就把轮数落盘（原版 `PuzzleSaveStreak()`；输了也不丢）
func on_pot_round_cleared(round: int) -> void:
	if not is_pot_endless:
		return
	var record := ChallengeProgress.save_pot_streak(challenge_index, round)
	Log.info("砸罐子无尽：第 %d 轮清完，最高记录 %d" % [round, record])
