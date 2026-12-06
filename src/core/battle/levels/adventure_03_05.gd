extends BattleLevel
## 冒险 3-5：后院·泳池，20 波；**小僵尸关**（原版 `LawnApp::IsLittleTroubleLevel()`
## 的冒险分支 = `mLevel == 25`，和迷你游戏「小小大僵尸」同一套玩法）。
##
## 规则照 `../stabledecompile-master/Lawn/Challenge.cpp` 的 `IsLittleTroubleLevel()` 分支
## + `Board.cpp`（迷你游戏那份写在 `minigame_10_little_trouble.gd`，两关差异只有三处：
## 波数 20 / 二周目 +10、有戴夫开场、通关掉火爆辣椒）：
##   · 出怪点数 ×4（`PickZombieWaves()` 的 `aZombiePoints *= 4`）；
##   · 首波 2 秒（`Challenge::StartLevel()` 的 `mZombieCountDown = 200`）、
##     非旗帜波间隔写死 750 tick = 7.5 秒（`Board::UpdateZombieSpawning()`，无随机）；
##   · 传送带（`HasConveyorBeltSeedBank()` 含本关）：睡莲 25 / 坚果 15 / 豌豆 25 / 樱桃 35，
##     开转 2 秒来第一张（`mConveyorBeltCounter = 200`），之后按张数 4 / 4.25 / 5 / 10 秒补；
##   · 不选卡、不花阳光、不掉天降阳光、不播「准备-安放-植物」；
##   · 全关僵尸缩到 0.5：本体 / 头盔 / 护盾血量 ÷4、走路动画帧率翻倍、掉钱只有 1/4。
##
## 首周目开场戴夫讲 3 句（原版 `CutScene.cpp:897` 的 `mCrazyDaveDialogStart = 701`，
## 文本照 `../Dream/data/strings/lawn_strings.txt` 的 `[CRAZY_DAVE_701~703]`）。重打不再播。
## 允许出怪照原版 `Challenge.cpp` 的 `mZombieAllowed`：普通 / 路障 / 橄榄球 / 潜水；
## 旗帜只由旗帜波固定放，潜水只落水面行（`ZombiePoolComponent` 的泳姿）。
##
## 一关一个脚本：改这一关的节奏只动本文件；二周目的波数换算在
## `BattleLevel.get_wave_count()`，不要在这里展开。
##
## 3-1~3-4 共用的泳池规则见 `docs/模块/关卡3-1~3-4.md`，小僵尸规则见
## `docs/模块/迷你游戏-小小大僵尸.md` §冒险 3-5。

## 首周目开场 3 句（原版 3-5 开场：僵尸这回数量少但更难缠）
const DAVE_OPENING: Array = [
	{"text": "僵尸的进攻计划其实是件有趣的事情。有时他们的数量会很少。"},
	{"text": "很少但很卑鄙！"},
	{"text": "防守好你的小腿吧！{SCREAM}"},
]


func _init() -> void:
	adventure_level = 25
	display_name = "3-5"
	scene_id = BattleScenes.BACKYARD
	wave_count = 20
	## 原版 `mZombieCountDown = 200` tick：开战 2 秒发第一波
	first_wave_delay = 2.0
	## 传送带关：不选卡、没有阳光账户、不掉天降阳光
	can_choose_cards = false
	starting_sun = 0
	drop_sky_sun = false
	conveyor_mode = true
	## 原版 `IsLittleTroubleLevel()` 的 `aZombiePoints *= 4`
	zombie_points_multiplier = 4.0
	## 原版 `ZombieInitialize()` 的 `mScaleZombie = 0.5f`
	zombie_scale = 0.5
	## 掉钱 1/4、预览容量 15（原版 `IsLittleTroubleLevel()`）
	is_little_trouble = true
	## 本关允许出怪（原版 `Challenge.cpp` 的小僵尸表；旗帜只由旗帜波固定放）
	allowed_zombies = [
		&"pvz:normal",
		&"pvz:flag",
		&"pvz:cone",
		&"pvz:football",
		&"pvz:snorkel",
	]
	## 传送带卡池与权重照原版 `UpdateConveyorBelt()` 的 `IsLittleTroubleLevel()` 分支
	## （与迷你游戏同一份，和模式无关）
	conveyor_cards = [
		&"pvz:lily_pad",
		&"pvz:wall_nut",
		&"pvz:peashooter",
		&"pvz:cherry_bomb",
	]
	conveyor_weights = [
		{"card": &"pvz:lily_pad", "weight": 25},
		{"card": &"pvz:wall_nut", "weight": 15},
		{"card": &"pvz:peashooter", "weight": 25},
		{"card": &"pvz:cherry_bomb", "weight": 35},
	]
	## 原版 `mConveyorBeltCounter = 200`：开转 2 秒来第一张
	conveyor_initial_delay = 2.0
	## 不写 `complete_loot`：第 25 关的奖励按 `LootAwards.award_seed_index(25)` 算成
	## 火爆辣椒种子包；重打 / 二周目由宿主改判钱袋


## 小僵尸关的波次口径：非旗帜波固定 7.5 秒（原版 `mZombieCountDown = 750`，无随机浮动）
func configure_flow(flow: BattleFlow, scene: BattleSceneSetting, round_index: int = 1,
		base_wave_override: int = -1) -> void:
	super.configure_flow(flow, scene, round_index, base_wave_override)
	if flow == null:
		return
	flow.wave_interval_seconds = 7.5
	flow.wave_interval_range_seconds = 0.0


## 流程：戴夫开场（仅首周目）→ 预览僵尸 → 镜头归位 → 卡槽落下 → 小推车 → 准备安放
## → 皮带开转 → 开战 → 结算
##
## 不选卡，所以没有 `choose_card()`：卡槽按 `!ChooseSeedsOnCurrentLevel()` 落在镜头归位之后
## （与 1-10 / 迷你游戏「小小大僵尸」同口径）。皮带与第一波同一拍启动。
func run_flow(host: Node) -> void:
	bind_host(host)
	## 戴夫在镜头还对着房子时讲完（原版开场演出排在镜头右移看僵尸之前）
	if not is_cleared():
		await dave_dialog(DAVE_OPENING)
	await preview_zombie()
	await camera_back()
	await show_seed_bank()
	await init_lawn_mover()
	await ready_set_plant()
	await start_conveyor()
	await start_battle()
	await gain()
