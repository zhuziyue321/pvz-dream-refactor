extends BattleLevel
## 冒险 1-5（二周目）：前院·白天，**坚果保龄球**（原版 `IsWallnutBowlingLevel()` 的冒险分支）。
##
## 和首周目那份的区别：
##   · 不摆铲子教学用的 3 株豌豆（草坪是空的，`initial_plants` 整个不写）；
##   · 不播戴夫开场 7 句 / 铲子教学，只从「我们去玩保龄球！」说起（原版重打 / 二周目的那一支）；
##   · 红线一进关就有；传送带 / 小推车 / 第一波的时序与首周目完全一致；
##   · 波数 8 → 二周目按原版换算成 20（保龄球关不加出怪点数，见 `BattleLevel.get_wave_count()`）。
##
## 一关一个脚本：改二周目这一关的节奏只动本文件。

## 二周目只播这 5 句（原版 `CRAZY_DAVE_2405` 起，第 1 句带 `show_bowling_stripe`）
const DAVE_SURPRISE_REPLAY: Array = [
	{"text": "我们去玩保龄球！{MOUTH_SMALL_SMILE}", "event": &"show_bowling_stripe"},
	{"text": "{SHOW_WALLNUT}嘿，拿好这个坚果！"},
	{"text": "为什么我要给你坚果？{MOUTH_SMALL_OH}"},
	{"text": "因为我疯了！！！！！{MOUTH_BIG_SMILE}"},
	{"text": "现在出发！快给我赢个冠军回来！！！{MOUTH_BIG_SMILE} {SCREAM}"},
]


func _init() -> void:
	adventure_level = 5
	display_name = "1-5"
	scene_id = BattleScenes.FRONT_DAY
	wave_count = 8
	## 原版坚果保龄球 `mZombieCountDown = 200` tick
	first_wave_delay = 2.0
	## 本关允许出怪（原版 `gZombieAllowedLevels` 第 5 关一行；旗帜只由旗帜波固定放）
	allowed_zombies = [&"pvz:normal", &"pvz:flag", &"pvz:cone"]
	## 保龄球：不选卡、没有阳光账户、点草坪发射而不是种植
	can_choose_cards = false
	starting_sun = 0
	is_bowling = true
	## 原版 `aZombiePoints *= 4`（`Board.cpp` 的 `IsWallnutBowlingLevel` 分支）
	zombie_points_multiplier = 4.0
	## 旗帜波之后 45 秒才来下一波（`ZOMBIE_COUNTDOWN_BEFORE_FLAG`）
	flag_wave_gap = true
	## 传送带：开局一张坚果，之后坚果 85% / 爆炸坚果 15%
	conveyor_mode = true
	conveyor_cards = [&"pvz:wall_nut_bowling", &"pvz:explode_o_nut"]
	conveyor_weights = [
		{"card": &"pvz:wall_nut_bowling", "weight": 85},
		{"card": &"pvz:explode_o_nut", "weight": 15},
	]
	conveyor_initial_cards = [&"pvz:wall_nut_bowling"]
	starting_cards = [&"pvz:wall_nut_bowling"]
	## 不掉天降阳光；铲子照常画
	drop_sky_sun = false
	show_shovel = true
	## 保龄球关是非滚动过场：进关镜头直接停在草坪（原版 `camera_init_x = CAM_POS_ORI`）
	camera_init_x = BattleCamera.CAM_POS_ORI
	## 首周目的 3 株豌豆是铲子教学道具，二周目草坪上什么都不用摆


## 流程：画铲子 → 红线 → 戴夫 5 句 → 传送带 / 卡槽 / 小推车 → 皮带 → 开战 → 结算
## （没有预览僵尸：原版 `CutScene::IsNonScrollingCutscene()`）
func run_flow(host: Node) -> void:
	bind_host(host)
	await reveal_shovel()
	await bowling_stripe(true)
	await dave_dialog(DAVE_SURPRISE_REPLAY)
	await setup_conveyor()
	await show_seed_bank()
	await init_lawn_mover()
	await start_conveyor()
	await start_battle(wave_count, allowed_zombies)
	await gain()
