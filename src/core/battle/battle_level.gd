class_name BattleLevel
extends RefCounted
## 一关的战斗定义：**一关一个脚本**，脚本 `_init()` 里写这一关的流程参数。
##
## 与 Dream `LevelScriptBase` 同构：**关卡 = 参数（`_init()`）+ 流程（`run_flow()`）**。
## 参数里除了场景 / 波数 / 卡组，还有「进关就该在那儿」的静态状态：
## `initial_plants`（开局预置植物）与 `camera_init_x`（进关镜头 x）——
## 它们由宿主在流程起播前就摆好，不占流程的一步：
##
##   extends BattleLevel
##   func _init() -> void:
##       adventure_level = 1
##       display_name = "1-1"
##       scene_id = BattleScenes.FRONT_DAY
##       wave_count = 4
##       camera_init_x = BattleCamera.CAM_POS_ORI    ## 一进关就停在草坪
##       initial_plants = [{                         ## 进关就站在草坪上
##           "plant": &"pvz:peashooter", "cells": [Vector2i(5, 1)], "first_time": true,
##       }]
##
## 流程**每关都要显式声明** `run_flow()`（基类不再提供默认串）：一步一个 `await`，
## 翻脚本就知道这一关演了什么。正常冒险关照抄这七步：
##
##   func run_flow(host: Node) -> void:
##       bind_host(host)
##       await preview_zombie()
##       await choose_card()             ## 首周目 1-1~1-7 的脚本这一步写 `set_seed_bank()`
##       await init_lawn_mover()
##       await ready_set_plant()
##       await start_battle()
##       await gain()
##
## **一周目 / 二周目不共用关卡脚本**：周目差异各写一份脚本，不在同一份里写 `if 周目` 分支。
## `adventure_XX_YY.gd` 都是首周目那套；1-1~1-7 另有一份 `adventure_XX_YY_round2.gd`
## （原版这几关只有首周目不弹选卡），由 `BattleLevels.create_adventure(..., round)` 按周目取。
## 首周目 1-1~1-7 的脚本直接 `set_seed_bank()`（原版 `Board::ChooseSeedsOnCurrentLevel()`
## 对「首周目 && mLevel <= 7」返回 false，卡槽由关卡直接设定），1-8 及以后直接 `choose_card()`。
##
## 有教程 / 铺草 / 戴夫 / 传送带 / 特殊节奏的关在这七步中间插自己的事件：
##
##   func run_flow(host: Node) -> void:
##       bind_host(host)
##       await set_playable_rows([2])   ## 只在首周目是未铺草皮地图的前四关才要
##       await set_background(UNSODDED_BACKGROUND)
##       await set_sod_layers([...])
##       await preview_zombie()
##       await choose_card()
##       await wait_seconds(2.0)     ## 教程 / 演出就写在这里
##       await init_lawn_mover()
##       await start_battle()
##       await gain()
##
## 关卡专属地图（未铺草皮底图 / 能种的行 / 草皮层）也走流程开头这几步，
## `_init()` 只留节奏参数与「进关就该在那儿」的静态状态。
##
## 节奏参数（场景 / 波数 / 首波 / 周目换算 / 迷你 boss）仍写在字段与方法上，
## 由 `configure_flow()` 灌进 `BattleFlow`（战斗段执行器），关卡脚本不自己数倒计时。
##
## 注册表里登记的是**脚本路径**（`pvz:level` 表，见 `BattleLevels`），按需 `new()` 一份：
## 启动期不编译 50 个关卡脚本（Dream 实测那一步要好几秒）。
##
## 边界：关卡脚本只决定「这一关怎么打」；跨关复用的机制（波数二周目规则、胜负判定）
## 归流程 / 进度层，不要复制到每个关卡脚本里。一关独有的机制留在本文件（红线 7）：
## 在 `run_flow()` 里插事件、或覆写 `on_wave_started()` 这类钩子。

## 默认流程：冒险模式（模组关卡换流程就改 `flow_id`）
const DEFAULT_FLOW_ID := BattleFlows.ADVENTURE
## 原版 `ZOMBIE_COUNTDOWN_FIRST_WAVE` = 1800 tick = 18 秒
const DEFAULT_FIRST_WAVE_DELAY := 18.0
## 二周目开局由戴夫代挑的卡数（原版 `SeedChooserScreen::CrazyDavePickSeeds()` 固定挑 3 张）
const SECOND_ROUND_LOCKED_SEEDS := 3
## 首周目前四关共用的未铺草皮底图（原版 `IMAGE_BACKGROUND1UNSODDED`）
const UNSODDED_BACKGROUND := "res://pak/images/background1unsodded.jpg"
## 二周目规则里「不足 10 波补到」的目标波数（原版 `mNumWaves < 10 ? 20 : ...`）
const SECOND_ROUND_MIN_WAVES := 20
## 二周目其余关卡加多少波（原版 `mNumWaves + 10`）
const SECOND_ROUND_EXTRA_WAVES := 10
## 每个大关几小关（原版 `LEVELS_PER_AREA`）
const LEVELS_PER_AREA := 10
## 首周目「关卡自己定卡槽」的最后一关（原版 `Board::ChooseSeedsOnCurrentLevel()` 的 `mLevel > 7`）
const FIXED_BANK_LAST_LEVEL := 7
## 戴夫在进关前推销卡槽扩充的关卡范围（原版 `CutScene::StartLevelIntro()`：12~24 关）
const DAVE_SELL_FIRST_LEVEL := 12
const DAVE_SELL_LAST_LEVEL := 24
## 这几关戴夫另有台词（2-5 打僵尸 / 2-10 迷你 boss / 3-1 泳池开场），原版不插推销
const DAVE_SELL_SKIP_LEVELS: Array[int] = [15, 20, 21]
## 戴夫最多卖两档（6→7、7→8）；9 / 10 格留给商店，原版 `CanGetPacketUpgrade()` 只看前两档
const DAVE_SELL_MAX_UPGRADES := 2
## 第二档（7→8）从第 16 关（2-6）起才报，原版 `CanGetSecondPacketUpgrade()` 的 `aLevel >= 16`
const DAVE_SELL_SECOND_FIRST_LEVEL := 16

## 注册表 key（`pvz:adventure_01_01`；由 `BattleLevels.create()` 填）
var level_id: StringName = &""
## 冒险关卡序号（1 = 1-1，50 = 5-10）；非冒险模式可为 0
var adventure_level: int = 0
## 显示名（`1-1` / 迷你游戏名）
var display_name: String = ""
## 使用哪一个战斗场景（`battle_scene` 表 id，如 `pvz:front_day`）
var scene_id: StringName = &""
## 使用哪一条战斗流程（`battle_flow` 表 id）
var flow_id: StringName = DEFAULT_FLOW_ID
## 首周目波数（二周目由 `get_wave_count()` 按原版规则换算）
var wave_count: int = 10
## 首波延迟（秒）
var first_wave_delay: float = DEFAULT_FIRST_WAVE_DELAY
## 迷你 boss 关（原版 `IsMiniBossLevel()`：1-10 / 2-10 / 3-10 / 4-10）：
## 二周目**不**按「不足 10 补到 20、其余 +10」加波
var is_mini_boss: bool = false
## 最终 boss 关（原版 5-10，僵王战）
var is_final_boss: bool = false
## 僵王投放僵尸的表（原版 `gBossZombieList`）：只在 `is_final_boss` 关生效，
## 空 = 用 `allowed_zombies`
var boss_zombie_pool: Array[StringName] = []
## 生存模式（5 场地 × 3 难度，见 `SurvivalLevel`）
var is_survival: bool = false
## 生存场地（`SurvivalProgress.Area`：1 白天 / 2 黑夜 / 3 泳池 / 4 浓雾 / 5 屋顶）
var survival_area: int = 0
## 生存难度（`SurvivalProgress.Difficulty`：1 普通 / 2 困难 / 3 无限）
var survival_difficulty: int = 0
## 每阶（每面旗）的波数：普通 10，困难 / 无限 20（原版 `GetNumWavesPerSurvivalStage()`）
var survival_waves_per_stage: int = 10
## 要守住的旗数：普通 5 / 困难 10 / 无限 0（不封顶）
var survival_flags: int = 0
## 本关通关掉落的战利品 id（`loot` 表：`sunflower_seed_packet` / `shovel` / `trophy` …，
## 见 `LootRegistry`）
##
## 空串 = 按 `LootAwards` 的关卡表算；这个字段只当**显式覆盖**（模组 / 特殊关），
## 重打 / 二周目 / 挑战那几支由 `battle_screen._pick_level_loot()` 判（见 `模块/战利品.md` §3）。
var complete_loot: String = ""
## 这一关能不能选卡（原版传送带 / 预选卡填满的关卡不能选）
##
## `false` 时流程连「设置卡槽」都不走（卡槽由传送带 / `starting_cards` 自己管）。
## 注意它**不是**「这一趟弹不弹选卡界面」：首周目 1-1~1-7 是 `can_choose_cards = true`
## 但也不弹选卡（`uses_seed_chooser()` 另外判），卡槽改由 `set_seed_bank()` 设定。
var can_choose_cards: bool = true
## 开局阳光（原版 `Board::mSunMoney`，多数冒险关 50；特殊关在脚本里覆盖）
var starting_sun: int = 50
## 本关卡槽格数：0 = 跟存档（6 + 戴夫 / 商店买过的扩充，上限 10），
## 只有像打僵尸那样**与存档无关**的固定卡关才填正数（原版 `mNumPackets` 写死）
var card_slot_count: int = 0
## 本关固定卡组（`card` 表 id）；留空 = 按冒险解锁进度自动取前 N 张
var starting_cards: Array[StringName] = []
## 开局预置植物（原版 `Board::InitLevel()` 里就站在草坪上的那几株）：
## 宿主装配完管理器、流程起播前摆一次，进关第一帧就看得见，**不占流程的一步**。
## 每项 = {plant: StringName, cells: Array[Vector2i], first_time: bool}
##   · `cells` 与 `system_plant()` / `BattleMap.get_cell_at()` 同序（`Vector2i(x = 列, y = 行)`，0 起算）；
##   · `first_time = true`：只有本关从未通关过才摆（1-5 铲子教学那 3 株豌豆射手）；
##     重打 / 迷你游戏再摆一遍会把保龄球关的草坪堵住。
## 流程中途补种（砸罐子摆障碍、屋顶铺花盆）仍走 `system_plant()`。
var initial_plants: Array[Dictionary] = []
## 进关镜头的 x（画布坐标；口径同 Dream `LevelData.camera_init_x`）：
## 留 NAN = 用相机自己的进门停靠点（可见区左沿贴底图左沿，先拍房子，原版 `CAM_POS_INIT`）；
## 填数字 = 一进关就停在这个 x（`BattleCamera.CAM_POS_ORI` = 草坪归位点，特殊关 / 迷你游戏用）。
## 只影响进关那一瞬，看僵尸 / 归位 / 失败流程的停靠点照旧。
var camera_init_x: float = NAN
## 本关允许出现的僵尸（`zombie` 表 id，原版 `gZombieAllowedLevels` 的一行）；
## 留空 = 按 `starting_level <= 本关` 兜底（模组关卡不用抄这张表）
var allowed_zombies: Array[StringName] = []
## 开场墓碑（原版 `Board::AddGraveStones()`）：夜晚关才有，流程里 `spawn_graves()` 那一步摆出来
##
## 每项 = `{col: int, count: int}`：第 `col` 列随机挑 `count` 行立墓碑。
## 原版冒险 2-1~2-4：
##   2-1 / 2-2 / 2-3 → 第 6 列 1 座、第 7 列 1 座、第 8 列 2 座（4 座）；
##   2-4            → 第 5 列 1 座、第 6 列 1 座、第 7 列 2 座、第 8 列 3 座（7 座）。
## 墓碑挡种植、只有咬咬碑能种在上面；最后一波之后每座还会爬一只僵尸。
var grave_stones: Array[Dictionary] = []

#region 特殊模式开关（迷你游戏 / 传送带 / 保龄球）
## 传送带卡槽（原版 `mSeedBank->mConveyorBelt`）：卡不从阳光买，按时间从右侧滑进来
var conveyor_mode: bool = false
## 传送带卡池（`card` 表 id）；空 = 用 `starting_cards`
var conveyor_cards: Array[StringName] = []
## 传送带抽卡权重（每项 `{card: StringName, weight: int}`；空 = 等概率）
var conveyor_weights: Array[Dictionary] = []
## 传送带开局已有的卡（原版坚果保龄球开局送一张坚果）
var conveyor_initial_cards: Array[StringName] = []
## 传送带从开转到来第一张卡的间隔（秒；原版 `mConveyorBeltCounter`，普通 400 tick，
## 小小大僵尸 200 tick）
var conveyor_initial_delay: float = 4.0
## 传送带补卡间隔倍率（1 = 原速；5-10 僵王战 0.875，原版 `aConveyorSpeedMultiplier`）
var conveyor_interval_scale: float = 1.0
## 出怪点数倍率（原版 `aZombiePoints *= 4` 的坚果保龄球 / 小小大僵尸）
var zombie_points_multiplier: float = 1.0
## 出怪整只缩放（原版 `mScaleZombie`）：1.0 = 原尺寸，小小大僵尸 0.5。
## 血量按平方缩、走路位移按它缩、动画帧率按倒数放，见 `Zombie.set_body_scale()`
var zombie_scale: float = 1.0
## 「小烦恼」关（原版 `IsLittleTroubleLevel()`：冒险 3-5 / 迷你游戏「小小大僵尸」）：
## 僵尸掉钱只有 1/4、预览容量 15（见 `battle_screen._drop_zombie_coin()` / `ZombiePreview`）
var is_little_trouble: bool = false
## 第几波之后的僵尸必掉一枚带箭头的金币（2-1 的「第一枚钱」教学）；0 = 没有这条
var first_coin_after_wave: int = 0
## 暴雨夜（4-10）：雨 + 黑幕 + 闪电整关挂上；出怪预览按原版放大容量
var has_storm: bool = false
## 蹦极狂欢（5-5，原版 `IsBungeeBlitzLevel()`）：出怪预览给每只蹦极同一行补两只
var is_bungee_blitz: bool = false
## 随机抽怪是否受僵尸 `first_wave` 限制
## （冒险关要限制；坚果保龄球这类挑战关原版允许列表里直接全开）
var respect_zombie_first_wave: bool = true
## 旗帜波是否先补「普僵 + 旗帜僵尸」再乘 2.5
##
## 原版 `Board::InitZombieWaves()` 的普僵补齐是通用分支，只有植物僵尸（WAR_AND_PEAS /
## WAR_AND_PEAS_2）单独跳过（那两关没有普僵和旗手）。见 `docs/模块/植物僵尸.md`。
var flag_wave_spawns_plain_zombies: bool = true
## 天空是否掉阳光（原版挑战 / 传送带关不掉）
var drop_sky_sun: bool = true
## 是否显示铲子（原版坚果保龄球不画铲子）
var show_shovel: bool = true
## 卡槽里的僵尸卡能不能直接放到草坪（调试测试沙盒：选卡第二页挑僵尸，点草坪放一只）
##
## 与我是僵尸无关（那一支有自己的导演与红线规则，见 `IzombieDirector`）；
## 打开后 `battle_screen._on_hand_place_plant()` 把僵尸卡当作「放一只僵尸」处理。
var can_place_zombie_cards: bool = false
## 旗帜波之后是否用 `ZOMBIE_COUNTDOWN_BEFORE_FLAG`（45 秒）当下一波间隔
## （原版只在坚果保龄球 / Last Stand 用）
var flag_wave_gap: bool = false
## 坚果保龄球模式：手持卡点草坪不是种植，而是沿该行发射一颗保龄坚果
var is_bowling: bool = false
## 打僵尸模式：空手点草坪 = 挥锤砸僵尸（`battle_screen` 画锤子光标）；
## 出怪不走常规出怪表，由关卡脚本每隔几秒从墓碑里放（原版 `WhackAZombieSpawning()`）
var is_whack_a_zombie: bool = false
## 僵尸迷阵（原版 `GAMEMODE_CHALLENGE_BEGHOULED`）：草坪铺满植物，拖动相邻两株凑三连
var is_beghouled: bool = false
## 僵尸迷阵·旋风（原版 `GAMEMODE_CHALLENGE_BEGHOULED_TWIST`）：点 2x2 方块顺时针转一格
var is_beghouled_twist: bool = false
## 最后一波之后，剩下的墓碑是否各爬一只僵尸（原版夜晚关 `mRiseFromGraveCounter`）；
## 打僵尸自己排最后一波，要关掉
var rise_zombies_from_graves: bool = true

## 砸罐子关（原版 `LawnApp::IsScaryPotterLevel()`：冒险 4-5 / 解谜砸罐子）：
## 夜前院、没有波次、僵尸只从罐子里出来；首批罐子在戴夫开场前就摆好
var is_pot_mode: bool = false
## 每批罐子配置（见 `ScaryPotDirector`），**列号从 0 起算**：
##   {"columns": [6, 7, 8], "hint_pots": 0,
##    "plants": {"pvz:peashooter": 5, "pvz:squash": 5},
##    "zombies": {"pvz:normal": 4, "pvz:bucket": 1}}
var pot_batches: Array[Dictionary] = []
## 批间戴夫台词：第 i 项 = 第 i 批清完后、第 i+1 批摆出前的那段（每项是 `dave_dialog()` 的数组）
var pot_batch_dialogs: Array = []
## 无尽砸罐子（原版 `GAMEMODE_SCARY_POTTER_ENDLESS`）：一轮清完不判胜，
## 清场后按 [method get_pot_stage] 再摆下一轮
var is_pot_endless: bool = false
## 本关有没有小推车（原版 `Board::InitLawnMowers()`：非冒险的砸罐子关不摆车，
## 僵尸进屋直接判负）
var has_lawn_mowers: bool = true
## 本关开局摆不摆钉耙（原版 `Board::PlaceRake()` 对僵尸迷阵直接 return）
var allow_rake: bool = true

## 我是僵尸（原版 `GAMEMODE_PUZZLE_I_ZOMBIE_*`）：卡槽里是僵尸卡，点草坪放僵尸，
## 吃光 5 颗脑子过关；没有波次、没有小推车、没有天空阳光，植物会正常攻击
var is_izombie: bool = false
## 无尽我是僵尸（原版 `IsEndlessIZombie()`）：每轮吃完 5 颗脑子清场重摆，不判胜
var is_izombie_endless: bool = false
## 植物区占几列（原版 `mChallenge->mChallengeScore` 的 `aColumns`：前 5 关 4、6~8 关 5、9 关 6）；
## 僵尸只能放这一列及其右侧，蹦极除外（只能投到这一列左侧）
var izombie_plant_columns: int = 4
## 植物摆位表（原版 `Challenge::IZombieInitLevel()`）：
##   {"plant": &"pvz:sunflower", "count": 7}                 —— 任意行 / 列随机
##   {"plant": &"pvz:sunflower", "count": 3, "row": 2}       —— 指定行随机
##   {"plant": &"pvz:sunflower", "col": 3, "row": 2}         —— 指定格（count 恒 1）
## 坚果 / 火炬树桩的随机摆位只落在最右 3 列（原版 `IZombiePlacePlants()`）
var izombie_layout: Array[Dictionary] = []

## 拉霸（原版 `GAMEMODE_CHALLENGE_SLOT_MACHINE`）：卡槽三格当三根卷轴，玩家花 25 阳光拉杆，
## 同面配对掉可用种子包 / 阳光 / 钻石，攒到 2000 阳光拿奖杯过关
var is_slot_machine: bool = false
## 拉一次杆的花费（原版 `TakeSunMoney(25)`）
var slot_pull_cost: int = 25
## 过关线（原版 `ADVICE_SLOT_MACHINE_COLLECT_SUN` 的 `{SCORE}` = 2000）
var slot_win_sun: int = 2000
## 拉霸的奖杯已经可以掉（`SlotMachineMode` 在卷轴停稳、阳光达标那一刻置真；
## 流程每帧读 [method is_custom_victory_met]）
var slot_award_ready: bool = false
#endregion

## 流程宿主（由 `BattleTimelineRunner` / `bind_host()` 注入；事件方法靠它拿场景 / 面板 / 结算口）
var _host: Node = null
## `start_battle()` 定下的通关战利品（已并过 `complete_loot`；`gain()` 留空时用它）
var _battle_loot: String = ""


## 本周目实际波数（原版 `Board::PickZombieWaves()` 的二周目分支）
func get_wave_count(round_index: int = 1) -> int:
	return convert_wave_count(wave_count, round_index)


## 纸条关（每大关第 9 关）：胜利淡出时补的那口 `SOUND_LIGHTFILL` 不播
##
## 原版 `Board::FadeOutLevel()` 里就是按 `mLevel % 10 == 9` 判的；这里落成关卡数据，
## 战斗界面不再比较关号。
func is_note_level() -> bool:
	return adventure_level > 0 and adventure_level % 10 == 9


## 掉钱的稀薄度：小小大僵尸关只有 1/4 的僵尸掉钱，其余关每只都掷
func coin_drop_divisor() -> int:
	return 4 if is_little_trouble else 1


## 浓雾左沿列（原版 4-1~4-4 是 6、4-5~4-9 是 5、4-10 起 4；非迷雾关不参与）
##
## 地图只认这个数（`BattleManager._attach_map()` 把它传给 `BattleMap.set_fog_stage_level()`）。
func fog_left_column() -> int:
	if adventure_level <= 0:
		return 4
	if adventure_level <= 31:
		return 6
	if adventure_level <= 36:
		return 5
	return 4


## 把「首周目波数」换算成某一周目的实际波数
##
## 流程里 `start_battle(wave_count)` 显式传数时也走这一支，二周目加波不会被绕过。
##
## 两条不加波（原版 `Board::PickZombieWaves()` 的写法顺序就是依据）：
##   · 迷你 boss（`IsMiniBossLevel()`）；
##   · 锤僵尸（`IsWhackAZombieLevel()`）：波数在 `mNumWaves = 8` 那一支就写死了，
##     加波分支排在它后面，所以冒险 2-5 二周目仍是 8 组。
func convert_wave_count(base_waves: int, round_index: int = 1) -> int:
	var waves := maxi(base_waves, 1)
	if round_index > 1 and not is_mini_boss and not is_whack_a_zombie:
		waves = SECOND_ROUND_MIN_WAVES if waves < SECOND_ROUND_MIN_WAVES \
			else waves + SECOND_ROUND_EXTRA_WAVES
	return waves


## 首波延迟（秒）；1-2 这类特殊关在子类覆写
func get_first_wave_delay(_round_index: int = 1) -> float:
	return first_wave_delay


## 本关是否配了进关镜头 x（NAN = 没配，走相机的进门停靠点）
func has_camera_init_x() -> bool:
	return not is_nan(camera_init_x)


#region 卡槽（出战卡组）
## 这一趟进关弹不弹选卡界面（原版 `Board::ChooseSeedsOnCurrentLevel()`）
##
## 返回 false 的两种：
##   · `can_choose_cards = false`（传送带 / 预选卡填满）；
##   · **首周目 1-1~1-7**：原版这几关整段没有选卡，卡槽由 `Board::InitLevel()` 直接填。
## 冒险通关过一轮（`finished_adventure > 0`）后 1-1~1-7 恢复选卡。
##
## 关卡脚本**不按它分支**（一周目 / 二周目各有一份脚本）：首周目 1-1~1-7 那份直接
## `set_seed_bank()`，二周目那份走 `choose_card()`。本判据只给预览停留等宿主口径用。
func uses_seed_chooser() -> bool:
	if not can_choose_cards:
		return false
	return not is_first_time_early_level()


## 是否是「首周目 1-1~1-7」这类由关卡直接设定卡槽的关
## （原版 `IsFirstTimeAdventureMode() && mLevel <= 7`，另一路 `!can_choose_cards` 不在本判据里）
func is_first_time_early_level() -> bool:
	if adventure_level < 1 or adventure_level > FIXED_BANK_LAST_LEVEL:
		return false
	return AdventureProgress.get_round() <= 1


## 本关已经解锁的植物数（原版 `LawnApp::GetSeedsAvailable()` 的口径）
##
## 原版从关卡号推：每大关 8 种，1-5 / 1-10 这两小关的奖励不是新植物；
## 1-1 只有豌豆射手（`GetAwardSeedForLevel(1) = 1`），1-2 再加向日葵。
## 非冒险模式（`adventure_level <= 0`）视为全部植物可用。
## 公式本体在 `PlayerProfile.plant_count_for_level()`，主菜单图鉴用同一份口径。
func get_unlocked_plant_count() -> int:
	return PlayerProfile.plant_count_for_level(adventure_level, CardRegistry.get_data_count())


## 本关实际的卡槽格数：写了 [member card_slot_count] 就照它（特殊关写死），
## 否则读当前存档 —— 戴夫 / 商店买过的扩充会跟着进本关（原版 `Board::mNumPackets`）。
func get_card_slot_count() -> int:
	if card_slot_count > 0:
		return clampi(card_slot_count, 1, PlayerProfile.MAX_CARD_SLOT_NUM)
	var profile := UserManager.get_current_profile()
	if profile == null:
		return PlayerProfile.BASE_CARD_SLOT_NUM
	return profile.get_card_slot_num()


## 本关的卡槽卡组（**不经过选卡界面**时的卡组）：`starting_cards` 优先，
## 否则取解锁进度前 `get_card_slot_count()` 张。
##
## 三处用：进关建卡槽（`battle_screen._create_seed_bank()`）、传送带关、
## 以及不弹选卡的关那一步 `set_seed_bank()`（首周目 1-1~1-7 / 预选卡关）。
## 需要选卡的关卡在 `choose_card()` 之后会用玩家选出的卡重填 `SeedBank`。
## 关卡脚本要固定卡组就写 `starting_cards = [&"pvz:peashooter", ...]`。
func get_starting_cards(registries: ModRegistries) -> Array[CardDef]:
	var cards: Array[CardDef] = []
	if not starting_cards.is_empty():
		for card_id: StringName in starting_cards:
			var card := CardRegistry.find(registries, card_id)
			if card == null:
				Log.error("BattleLevel(%s)：卡组里的 %s 没有登记，已跳过"
					% [String(level_id), String(card_id)])
				continue
			cards.append(card)
		return cards
	return CardRegistry.get_available(registries, get_unlocked_plant_count(),
		get_card_slot_count())


## 传送带卡池（按 `conveyor_cards` 解析；空时退回 `starting_cards`）
func get_conveyor_cards(registries: ModRegistries) -> Array[CardDef]:
	var source := conveyor_cards if not conveyor_cards.is_empty() else starting_cards
	var cards: Array[CardDef] = []
	for card_id: StringName in source:
		var card := CardRegistry.find(registries, card_id)
		if card == null:
			Log.error("BattleLevel(%s)：传送带卡池里的 %s 没有登记，已跳过"
				% [String(level_id), String(card_id)])
			continue
		cards.append(card)
	return cards


## 传送带开局已有的卡（解析失败的那几张跳过）
func get_conveyor_initial_cards(registries: ModRegistries) -> Array[CardDef]:
	var cards: Array[CardDef] = []
	for card_id: StringName in conveyor_initial_cards:
		var card := CardRegistry.find(registries, card_id)
		if card == null:
			Log.error("BattleLevel(%s)：传送带初始卡 %s 没有登记，已跳过"
				% [String(level_id), String(card_id)])
			continue
		cards.append(card)
	return cards


## 选卡界面的候选池：固定卡组 = `starting_cards`（只让玩家在这几张里调整），
## 否则 = 全部已解锁普通植物 + 商店买过的紫卡（原版 `GetSeedsAvailable()` +
## `HasSeedType()` 的口径，顺序 = 登记顺序）。
func get_chooser_cards(registries: ModRegistries) -> Array[CardDef]:
	if not starting_cards.is_empty():
		return get_starting_cards(registries)
	var cards := CardRegistry.get_available(registries, get_unlocked_plant_count(),
		CardRegistry.get_data_count())
	var profile := UserManager.get_current_profile()
	if profile != null:
		for plant_id: Variant in profile.upgrade_plants:
			var card := CardRegistry.find(registries, StringName(plant_id))
			if card != null and card.is_upgrade() and not cards.has(card):
				cards.append(card)
	return cards


## 选卡候选分页：每页 `{title: String, cards: Array[CardDef]}`，第一页 = [method get_chooser_cards]
##
## 默认只有一页（不画翻页按钮）；需要翻页的关覆写本方法，把额外页追加在后面 ——
## 调试模组的「测试沙盒」就是第二页放僵尸卡（见 `mods/debug_mode/test_sandbox.gd`）。
## 页标题只给页签按钮用，一页时留空即可。
func get_chooser_pages(registries: ModRegistries) -> Array[Dictionary]:
	var cards := get_chooser_cards(registries)
	if cards.is_empty():
		return []
	return [{"title": "植物", "cards": cards}]


## 打开选卡界面时预先放进卡槽的卡：只有固定卡组关卡会预填，其余从空槽开始选
## （原版只有重打已通关的关卡才由疯狂戴夫预选，见 `CrazyDavePickSeeds()`）。
func get_preselected_cards(registries: ModRegistries) -> Array[CardDef]:
	var cards: Array[CardDef] = []
	if starting_cards.is_empty():
		return cards
	return get_starting_cards(registries)


## 这一趟选卡要锁住前几格（0 = 不锁）
##
## 原版二周目（`!IsFirstTimeAdventureMode()`）每关进选卡界面都先由戴夫挑 3 张塞进前 3 槽，
## 玩家只能改后面的槽（重打旧关也用 `CrazyDavePickSeeds()`，本作先只接二周目这一支）。
## **至少留一格给玩家选**：戴夫锁的卡既不能超过卡槽数 - 1，也不能把候选抽干
##（`min(3, 槽位 - 1, 候选数 - 1)`）；否则预选会把卡槽填满或让玩家无卡可选，
## 选卡界面直接卡死。1-1 只有 1 张候选 → 0 张锁定。
func get_locked_card_count(slot_count: int, candidate_count: int) -> int:
	if adventure_level <= 0 or not can_choose_cards or not starting_cards.is_empty():
		return 0
	if AdventureProgress.get_round() <= 1:
		return 0
	var most := mini(mini(SECOND_ROUND_LOCKED_SEEDS, slot_count - 1), candidate_count - 1)
	return maxi(most, 0)


## 戴夫代挑的卡（随机的 `count` 张；只从本关候选里挑，见 [_can_dave_pick]）
##
## 原版是「按关卡 RNG 抽 3 张、抽过的不再抽」；这里同样不放回抽取，顺序 = 进卡槽 0..N 槽。
func pick_locked_cards(registries: ModRegistries, candidates: Array[CardDef],
		count: int) -> Array[CardDef]:
	var locked: Array[CardDef] = []
	if count <= 0:
		return locked
	var scene := BattleScenes.find(registries, scene_id)
	var pool: Array[CardDef] = []
	for card: CardDef in candidates:
		if _can_dave_pick(card, scene):
			pool.append(card)
	while locked.size() < count and not pool.is_empty():
		var index := randi_range(0, pool.size() - 1)
		locked.append(pool[index])
		pool.remove_at(index)
	if locked.size() < count:
		Log.warn("BattleLevel(%s)：可锁的卡只有 %d 张，少于要锁的 %d 张"
			% [String(level_id), locked.size(), count])
	return locked


## 这张卡能不能被戴夫锁进前几槽（原版 `CrazyDavePickSeeds()` 的过滤）
##
## 剔除：紫卡 / 模仿者（`is_upgrade()`）、僵尸卡、保龄球专用卡，以及本关明显用不上的
## （白天锁蘑菇 / 无泳池锁水生 / 非屋顶锁花盆 / 没墓碑锁咬咬碑 / 没气球锁三叶草 /
## 没蹦极·投石车锁萝卜伞 / 屋顶锁火炬树桩）。
func _can_dave_pick(card: CardDef, scene: BattleSceneSetting) -> bool:
	if card == null or card.plant_def == null:
		return false
	if card.is_zombie() or card.is_upgrade() or card.bowling_only:
		return false
	var def := card.plant_def
	var night := scene != null and scene.is_night()
	var pool := scene != null and scene.is_pool_stage()
	var roof := scene != null and scene.is_roof_stage()
	if def.is_aquatic() and not pool:
		return false
	if def.is_mushroom() and not night:
		return false
	if def.id == &"pvz:flower_pot" and not roof:
		return false
	if def.id == &"pvz:coffee_bean" and not night:
		return false
	if def.id == &"pvz:grave_buster" and grave_stones.is_empty():
		return false
	if def.id == &"pvz:blover" and not allowed_zombies.has(&"pvz:balloon"):
		return false
	if def.id == &"pvz:umbrella_leaf" \
			and not (allowed_zombies.has(&"pvz:bungee") or allowed_zombies.has(&"pvz:catapult")):
		return false
	if def.id == &"pvz:torchwood" and roof:
		return false
	return true
#endregion


#region 出怪（本关允许的种类）
## 本关允许出哪些僵尸：`allowed_zombies` 优先（关卡脚本自己指定）；
## 没填时按「登记顺序 + `starting_level <= 本关` + 权重 > 0」兜底。
##
## 返回的是**注册顺序**（原版枚举顺序），出怪表的固定登场 / 最后一波补齐按它排。
## 权重 0 的类型（旗帜 / 伴舞 / 小鬼…）也可以留在列表里：随机抽取会跳过它们，
## 它们只由「旗帜波补旗子」「关卡固定出怪」这类显式规则放。
func get_allowed_zombies(registries: ModRegistries) -> Array[StringName]:
	var ids: Array[StringName] = []
	if not allowed_zombies.is_empty():
		for zombie_id: StringName in allowed_zombies:
			if ZombieRegistry.find(registries, zombie_id) == null:
				Log.error("BattleLevel(%s)：允许出怪列表里的 %s 没有登记，已跳过"
					% [String(level_id), String(zombie_id)])
				continue
			ids.append(zombie_id)
		return ids
	for zombie_id: StringName in ZombieRegistry.get_registered_ids(registries):
		var def := ZombieRegistry.find(registries, zombie_id)
		if def == null or def.starting_level <= 0 or def.pick_weight <= 0:
			continue
		if def.starting_level > maxi(adventure_level, 1):
			continue
		ids.append(zombie_id)
	return ids


## 生存模式第 [param stage] 阶（0 起）的允许出怪表（原版 `InitZombieWavesSurvival()`）：
## 非生存关 = 整关一张表；生存关由 `SurvivalLevel` 覆写成「按阶算」
func get_survival_allowed_zombies(registries: ModRegistries, _stage: int) -> Array[StringName]:
	return get_allowed_zombies(registries)


## 整关出怪表预生成时对某一波的加工（默认原样返回）：一关专属的「固定客串」挂这里
##
## 原版 `Board::PickZombieWaves()` 里夹带这类特殊只（4-10 中段的雪人就是这种），
## 本作把「什么时候额外来一只」的决定权留给关卡脚本：只数 / 权重仍归 `ZombieWaves`，
## 本钩子只做增删，不重算点数。预览僵尸读的是同一份表，所以加进来的只也会被统计。
##
## [param wave] 1 起；[param total] 本局总波数（已按二周目 / 迷你 boss 换算）；
## [param round_index] 1 = 首周目。
func decorate_wave(wave_ids: Array[StringName], _wave: int, _total: int,
		_round_index: int) -> Array[StringName]:
	return wave_ids


## 本波僵尸怎么进场：默认整波从场地右沿走进来（`ZombieSpawner.spawn_wave()`）。
##
## 一关专属的进场方式覆写这里（5-5 蹦极闪电战：每只都由蹦极僵尸吊到场上）；
## 「这一波出哪些僵尸」仍归 `ZombieWaves` / `decorate_wave`，本钩子只管怎么放进来。
func spawn_wave_zombies(spawner: ZombieSpawner, zombie_ids: Array[StringName],
		wave: int, is_flag: bool) -> Array[Zombie]:
	return spawner.spawn_wave(zombie_ids, wave, is_flag)
#endregion


#region 关卡流程（run_flow + 一步一个事件）
## 本关流程 —— **顺序结构的协程**，由 `BattleTimelineRunner` 注入宿主后 await。
##
## **每一关都必须自己声明**（基类不再提供默认串）：一行一个事件，翻脚本就知道本关演了什么。
## 正常冒险关照抄这七步（首周目 1-1~1-7 把 `choose_card()` 换成 `camera_back()` + `set_seed_bank()`）：
##
##   func run_flow(host: Node) -> void:
##       bind_host(host)
##       await preview_zombie()
##       await choose_card()
##       await init_lawn_mover()
##       await ready_set_plant()
##       await start_battle()
##       await gain()
##
## 取消（退出关卡 / 切场景）由 `_run_event()` 统一挡住，逐句不用再判。
func run_flow(_host: Node) -> void:
	Log.error("BattleLevel(%s)：没有声明 run_flow()，本关流程整段跳过"
		% String(level_id))


## 注入流程宿主：单步方法靠它拿场景 / 面板 / 结算口
## （驱动器在 `run_flow()` 之前会调一次；关卡脚本自己也要先调）
func bind_host(host: Node) -> void:
	_host = host


## 预览僵尸（原版开场预览：摆出怪表 + 停 1.5 秒 + 镜头右移 2 秒 + 停一下再看下一步）
##
## 右移到位后的停留按原版过场时间轴分两档：**这一趟要弹选卡**的关到选卡面板滑入
## （`TimePanRightEnd` 3500 → `TimeSeedChoserSlideOnStart` 4000 = 0.5 秒）；不弹选卡的关
## 直接等到左移开始（`TimePanLeftStart` 4500 = 1.0 秒）。
func preview_zombie(zombie_ids: Array[StringName] = []) -> void:
	var event := BattleEventShowZombie.new()
	event.zombie_ids = zombie_ids
	event.hold_seconds = 0.5 if uses_seed_chooser() else 1.0
	await _run_event(event, "展示僵尸")


## `preview_zombie()` 的旧名（早期关卡脚本与文档里写作 `show_zombie()`）
func show_zombie(zombie_ids: Array[StringName] = []) -> void:
	await preview_zombie(zombie_ids)


## 选卡：弹原版 `SeedChooserScreen` 让玩家挑卡组，确认后写回卡槽
##
## 1-8 及以后的关卡直接写这一步；首周目 1-1~1-7 的脚本换成 [method set_seed_bank]
## （一周目 / 二周目不共用脚本，不在这里判周目）。
func choose_card() -> void:
	await _run_event(BattleEventChooseCard.new(), "选卡")


## 设置卡槽：不弹选卡界面，按关卡卡组（或 [param cards] 显式指定）填好卡槽并让它落下
##
## 原版首周目 1-1~1-7：`Board::InitLevel()` 按「已解锁植物的前 N 张」填卡槽，
## `CutScene` 在镜头归位 / 铺草皮之后才让卡槽条落下来（这一段原版没有独立事件，
## 本作收成一步，见 `BattleEventSetSeedBank`）。
##
## 排在这一关的「选卡」位置 —— 铺草皮的关放在 `roll_sod()` 之后（原版 `aTimePrepareEnd` 之后），
## 没草皮的关紧跟 `camera_back()`。
func set_seed_bank(cards: Array[StringName] = []) -> void:
	var event := BattleEventSetSeedBank.new()
	event.cards = cards
	await _run_event(event, "设置卡槽")


## 开战：战斗段交给 `battle_flow` 表里的流程实现（阶段 / 波次 / 倒计时）
##
## 三个参数都是**可选覆盖**，不传（`-1` / 空数组 / 空串）就用 `_init()` 里配的那一份：
##   · [param wave_count] 首周目波数（二周目仍由 `get_wave_count()` 换算，不在这里展开）；
##   · [param allowed_zombies] 本关允许出怪（空 = `allowed_zombies` 字段）；
##   · [param complete_loot] 通关战利品（空 = `complete_loot` 字段，仍空 = `LootAwards` 关卡表）。
## 覆盖发生在开战前一刻：`BattleFlow` 重新 `setup()`、出怪计划重生成，之后才真正开打。
## `complete_loot` 会记住给末尾的 `gain()` 用，正常关不用再写一遍。
func start_battle(wave_count: int = -1, allowed_zombies: Array[StringName] = [],
		complete_loot: String = "") -> void:
	_battle_loot = complete_loot if not complete_loot.is_empty() else self.complete_loot
	var event := BattleEventStartBattle.new()
	event.wave_count = wave_count
	event.allowed_zombies = allowed_zombies
	await _run_event(event, "开战")


## 结算：先掉本关战利品、等玩家点开，再收尾（见 `BattleEventGain` / `模块/战利品.md`）
##
## [param loot] 留空 = 用 `start_battle()` 记下的那份（它已经并过 `_init()` 的 `complete_loot`）。
func gain(loot: String = "") -> void:
	var event := BattleEventGain.new()
	event.loot = loot if not loot.is_empty() else _battle_loot
	await _run_event(event, "结算")


## 纯等待（关卡演出 / 教程用）
func wait_seconds(seconds: float = 1.0) -> void:
	var event := BattleEventWait.new()
	event.wait_time = seconds
	await _run_event(event, "等待 %s 秒" % str(seconds))


#region 演出 / 教程快捷工具（与 Dream `LevelScriptBase` 同口径，全是一句一个事件）
## 相机归位（展示僵尸之后）
func camera_back() -> void:
	await _run_event(BattleEventCameraBack.new(), "相机归位")


## 套上本关的地图变体（前四关首周目：未铺草皮底图 + 能种的行 + 草皮层）
##
## 都是 `run_flow()` 的**开头几步**（`bind_host()` 之后、`preview_zombie()` 之前）：
## 原版这层是 `Board::DrawBackdrop()` 的静态分支，进关第一帧就该是「未铺草皮的样子」。
## 三步各自可省，只写这一关真正需要的：
##
##   await set_playable_rows([2])                       ## 能种 / 出怪的行，空 = 全部行
##   await set_background(UNSODDED_BACKGROUND)          ## 未铺草皮底图
##   await set_sod_layers(layers, rolls)                ## 草皮层（固定 / 揭示 + 草皮卷）
##
## 二周目由宿主整份忽略（`IsFirstTimeAdventureMode()` 只覆盖首周目前四关）。
## 填了带 `reveal = true` 的草皮层时还要在流程里调 `roll_sod()`（原版排在过场预览、
## 镜头归位之后），否则草坪永远停在未铺状态。
func set_playable_rows(rows: Array[int]) -> void:
	var event := BattleEventSetPlayableRows.new()
	event.rows = rows
	await _run_event(event, "设置可玩行")


## 换成本关的底图（原版首周目 1-1~1-4 共用 `IMAGE_BACKGROUND1UNSODDED`）
func set_background(path: String) -> void:
	var event := BattleEventSetBackground.new()
	event.path = path
	await _run_event(event, "设置底图")


## 搭本关的草皮层（固定层满宽、揭示层宽 0 等 `roll_sod()` 起播），铺满时长固定 2 秒
##
## `layers` 每层 = `{texture, position, reveal, width, src_x}`：
##   `reveal = false` 进关满宽；`reveal = true` 从 0 铺到 `width`（缺省 = 贴图宽）；
##   `src_x > 0` 从源图该 x 起裁（1-4 用正常底图揭开最后两行）。
## `rolls` 每项 = `{offset, particle}`；空表 = 1-1 的单卷口径。
func set_sod_layers(layers: Array[Dictionary], rolls: Array[Dictionary] = []) -> void:
	var event := BattleEventSetSodLayers.new()
	event.layers = layers
	event.rolls = rolls
	await _run_event(event, "设置草皮层")


## 铺草皮（原版首周目 1-1：镜头归位后才起卷，2 秒铺完）
func roll_sod() -> void:
	await _run_event(BattleEventRollSod.new(), "铺草皮")


## 立本关的墓碑（原版 `CutScene` 的 `TimeGraveStoneStart` 那一拍：镜头归位后从土里升起来）
##
## 夜晚关排在 `camera_back()` 之后、`set_seed_bank()` / `choose_card()` 之前：
## 墓碑升起的同时卡槽 / 选卡照常往下走（原版也是并行的，不阻塞过场）。
## 没有 `grave_stones` 的关调这一步是空操作。
func spawn_graves() -> void:
	var event := BattleEventSpawnGraves.new()
	event.graves = grave_stones
	await _run_event(event, "设置墓碑")


## 让小推车从屏幕外滚进来（不等到位，流程继续往下走）
func init_lawn_mover() -> void:
	await _run_event(BattleEventInitLawnMover.new(), "初始化小推车")


## 放开玩家操作（能种 / 收阳光，但还没开战）
##
## [param show_seed_bank] 默认 true：卡槽栏同时落下（普通教程关的「开手」= 开卡槽）。
## 1-5 首周目铲子教学传 false：只开手、卡槽整条继续藏着，铲子单独画。
func allow_operation(show_seed_bank: bool = true) -> void:
	var event := BattleEventAllowOperation.new()
	event.show_seed_bank = show_seed_bank
	await _run_event(event, "允许操作")


## 进关就把铲子画出来（卡槽不落下、玩家还不能动手）
##
## 原版 1-5 一进关 HUD 上就有铲子：过场里草坪左边站着戴夫，右边铲子已经在那儿；
## 卡槽要等「开手」那一拍才谈得上。这里只画，不给操作。
func reveal_shovel() -> void:
	await _run_event(BattleEventRevealShovel.new(), "显示铲子")


## 卡槽 / 传送带整条从屏幕上方落下（原版 `CutScene` 的 `TimeSeedBankOnStart ~ End`，0.25 秒）
##
## 选卡关不用写：`choose_card()` 内部会放。首周目 1-1~1-7 也不用单独写：
## `set_seed_bank()` 自带落下。**传送带关要自己排这一步**（1-5 是铲子教学结束、开打之前那一拍）。
func show_seed_bank() -> void:
	await _run_event(BattleEventShowSeedBank.new(), "卡槽落下")


## 装配 / 重配传送带卡槽：卡池 + 权重 + 开局已有的卡（原版 `SeedBank::mConveyorBelt`）
##
## 各参数留空（延迟传 -1）= 用 `_init()` 的 `conveyor_cards` / `conveyor_weights` /
## `conveyor_initial_cards` / `conveyor_initial_delay`。
## 传送带在这一步之后仍是**停着**的，要走得再 `start_conveyor()`。
func setup_conveyor(cards: Array[StringName] = [], weights: Array[Dictionary] = [],
		initial_cards: Array[StringName] = [], initial_delay: float = -1.0) -> void:
	var event := BattleEventSetupConveyor.new()
	event.cards = cards
	event.weights = weights
	event.initial_cards = initial_cards
	event.initial_delay = initial_delay
	await _run_event(event, "装配传送带")


## 传送带开始滚动（卡片滑到卡位 + 定时补新卡；原版 `mConveyorBeltCounter` 从这里起算）
##
## 停在开战前那一步：教学 / 过场期间皮带不动，玩家拿不到卡，也不会提前掉卡。
func start_conveyor() -> void:
	await _run_event(BattleEventStartConveyor.new(), "传送带开始滚动")


## 起本关的暴雨夜（4-10；原版 `Challenge::StartLevel()` 的暴雨夜分支）
##
## 排在流程第一步：雨 + 黑幕 + 闪电立刻挂上，整关（含过场）都在黑场里打闪电。
## 不阻塞流程，只有真正下暴雨的关才调这一步。
func start_storm_weather() -> void:
	await _run_event(BattleEventStartStorm.new(), "起暴雨夜")


## 本关播不播「准备…安放…植物」（原版 `CutScene::StartLevelIntro()` 的 `mReadySetPlantTime > 0`）
##
## 原版置 0 的两类：
##   · 首周目 1-1 / 1-2（`IsFirstTimeAdventureMode() && aLevel <= 2`）：那两关是教程关，
##     1-1 自己排流程、1-2 在关卡脚本里按「已通关」覆写本方法；
##   · 不选卡的特殊模式（我是僵尸 / 砸罐子 / 保龄球…）：这里用 `can_choose_cards` 兜住。
##
## **别改成 `uses_seed_chooser()`**：首周目 1-3~1-7 虽然也不选卡，原版照样播红字
## （那一支只按 `aLevel > 2` 判），用 `uses_seed_chooser()` 会让这几关整段没演出。
## 流程在「小推车入场」与「开战」之间调它（原版 `aTimeReadySetPlant`）。
func can_play_ready_set_plant() -> bool:
	return can_choose_cards


## 「准备…安放…植物」红字（重打已通关的关时用）
func ready_set_plant() -> void:
	await _run_event(BattleEventReadySetPlant.new(), "准备安放植物")


## 屏幕底部提示条；空串 = 收起
func hint(text: String = "") -> void:
	var event := BattleEventHint.new()
	event.text = text
	await _run_event(event, "提示：" + text)


## 收起屏幕底部的提示条（`hint("")` 的同义写法，读流程时更直白，对齐 Dream `hide_hint()`）
func hide_hint() -> void:
	await hint("")


## 底部**小**提示条（原版 `MESSAGE_STYLE_HINT_FAST`：贴底、5 秒自己收起、不占流程）
##
## 与 [method hint] 的区别：那条是通栏教程条、要自己收；这条是战斗中随手一句
## （原版「捡到第一枚金币」那种）。不需要 await，调用即弹。
func fast_hint(text: String) -> void:
	if _host == null or not is_instance_valid(_host):
		return
	if _host.has_method("show_tutorial_hint_fast"):
		_host.show_tutorial_hint_fast(text)


## 关卡戴夫对话：播完一段台词（逐句点击 / 空格推进）才继续流程
##
## [param lines] 每项 `{"text": String, "event": StringName}`；`event` 可省，非空时宿主在
## 念到那句时处理（1-5 的「我们去玩保龄球！」→ 显示红线）。
func dave_dialog(lines: Array) -> void:
	var event := BattleEventDaveDialog.new()
	event.lines = lines
	await _run_event(event, "戴夫对话")


## 戴夫推销卡槽扩充（原版 `CutScene` 1501~1570 那段）：够钱 → 报价 + 是 / 否框；
## 2-2 且钱不够 → 只念「攒到 $750 我就卖你点实用的」。
##
## 条件全在 [method can_sell_card_slot]：首周目、12~24 关、能选卡、商店还没开门、
## 还没被拒绝两次。钱不够的关（除 2-2）直接跳过，不打扰玩家。
func dave_sell_card_slot() -> void:
	if not can_sell_card_slot():
		return
	var event := BattleEventDaveSell.new()
	event.money_hint_level = adventure_level == DAVE_SELL_FIRST_LEVEL
	await _run_event(event, "戴夫推销卡槽")


## 本关开场要不要弹戴夫推销（不代表一定报价：钱不够时只有 2-2 会念一句提示）
func can_sell_card_slot() -> bool:
	if not can_choose_cards:
		return false
	if adventure_level < DAVE_SELL_FIRST_LEVEL or adventure_level > DAVE_SELL_LAST_LEVEL:
		return false
	if DAVE_SELL_SKIP_LEVELS.has(adventure_level):
		return false
	## 原版 `IsFirstTimeAdventureMode()`：只有首周目才推销
	if AdventureProgress.get_round() > 1:
		return false
	var profile := UserManager.get_current_profile()
	if profile == null:
		return false
	## 商店（3-4 通关后）接手卖剩下的卡槽（原版只在 12~24 关推销）
	if profile.is_shop_unlocked_by_progress():
		return false
	if profile.card_slot_declines >= PlayerProfile.MAX_CARD_SLOT_DECLINES:
		return false
	## 第一档 12~24 关都报；第二档原版从 16 关（2-6）才报，别在 2-2~2-4 就卖 7→8
	match profile.card_slot_upgrades:
		0:
			return true
		1:
			return adventure_level >= DAVE_SELL_SECOND_FIRST_LEVEL
		_:
			return false


## 显示 / 隐藏坚果保龄球红线（幂等）
func bowling_stripe(visible: bool = true) -> void:
	var event := BattleEventBowlingStripe.new()
	event.visible = visible
	await _run_event(event, "保龄球红线")


## 砸罐子：先把第 [param index] 批罐子摆上（原版进关就摆第一批，戴夫开场时看得见）
##
## [param batches] 留空 = 用 [member pot_batches]。
func spawn_pots(index: int = 0, batches: Array = []) -> void:
	var event := BattleEventPotBattle.new()
	event.spawn_index = index
	event.batches = batches if not batches.is_empty() else pot_batches
	await _run_event(event, "摆罐子")


## 砸罐子：开打 → 每批等到「罐空 + 无活僵尸」→ 批间清场 / 台词 / 下一批 → 判胜
##
## 原版每批之间走 `PuzzleNextStageClear()`（植物 / 残余僵尸一起清掉），
## 第二批罐子在戴夫念台词时补上；本作收成「台词念完再摆」。
## [param batches] / [param dialogs] 留空 = 用关卡字段。
func pot_battle(batches: Array = [], dialogs: Array = []) -> void:
	var event := BattleEventPotBattle.new()
	event.batches = batches if not batches.is_empty() else pot_batches
	event.dialogs = dialogs if not dialogs.is_empty() else pot_batch_dialogs
	event.endless = is_pot_endless
	await _run_event(event, "砸罐子")


## 砸罐子第 [param stage] 轮（0 起）的罐子配置；没配到返回空字典
##
## 冒险 4-5 / 普通解谜关一轮就完，`pot_batches` 有几份就是几批；
## 无尽关（`is_pot_endless`）覆写成「按轮次给盘」。
func get_pot_stage(stage: int) -> Dictionary:
	if stage < 0 or stage >= pot_batches.size():
		return {}
	return pot_batches[stage]


## 砸罐子无尽：一轮清完（罐空 + 场上无活僵尸）后调，[param round] 是刚打完的轮数（1 起）
##
## 默认什么都不做；无尽关在这里把轮数落盘（原版 `PuzzleSaveStreak()` 每轮都存）。
func on_pot_round_cleared(_round: int) -> void:
	pass


## 我是僵尸：摆植物 / 放 5 颗脑子 → 开打 → 吃光判胜；无尽关每轮吃完清场重摆
func izombie_battle() -> void:
	var event := BattleEventIZombieBattle.new()
	event.endless = is_izombie_endless
	await _run_event(event, "我是僵尸")


## 我是僵尸第 [param stage] 轮（0 起）的植物摆位；普通关只有一轮，无尽关覆写成「按轮次给盘」
func get_izombie_layout(stage: int = 0) -> Array[Dictionary]:
	if is_izombie_endless:
		return _endless_izombie_layout(stage)
	return izombie_layout


## 无尽我是僵尸的按轮植物盘（原版 `Challenge::IZombieInitLevel()` 的 `mLevel == 50` 分支：
## 每轮 12 / 14 / 16 / 18 / 20 株，之后按 [param stage] 递增，列宽固定 5）
##
## 原版每一轮都是随机盘；这里用同一套条目结构按轮放大，具体数量对齐 Dream
## `puzzle_zombie_10.gd` 的 `get_stage_data()`。
func _endless_izombie_layout(stage: int) -> Array[Dictionary]:
	var plants := [&"pvz:peashooter", &"pvz:snow_pea", &"pvz:repeater",
		&"pvz:kernel_pult", &"pvz:spikeweed", &"pvz:split_pea", &"pvz:threepeater"]
	var count := mini(20, 12 + stage * 2)
	var layout: Array[Dictionary] = []
	for index in count:
		layout.append({
			"plant": plants[(stage + index) % plants.size()],
			"count": 1,
		})
	return layout


## 我是僵尸无尽：一轮吃完（5 颗脑子）后调，[param round] 是刚打完的轮数（1 起）
##
## 默认什么都不做；无尽关在这里把最高轮数落盘（原版 `PuzzleSaveStreak()`）。
func on_izombie_round_cleared(_round: int) -> void:
	pass


## 箭头指向卡槽里的某张植物卡
func arrow_card(plant_id: StringName) -> void:
	var event := BattleEventArrow.new()
	event.target = BattleEventArrow.Target.CARD
	event.plant_id = plant_id
	await _run_event(event, "箭头指向种子包")


## 箭头指向场上的阳光
func arrow_sun() -> void:
	var event := BattleEventArrow.new()
	event.target = BattleEventArrow.Target.SUN
	await _run_event(event, "箭头指向阳光")


## 箭头指向卡槽右边的铲子（1-5 铲子教学第一步）
func arrow_shovel() -> void:
	var event := BattleEventArrow.new()
	event.target = BattleEventArrow.Target.SHOVEL
	await _run_event(event, "箭头指向铲子")


## 收起箭头
func hide_arrow() -> void:
	await _run_event(BattleEventArrow.new(), "收起箭头")


## 箭头指向一块**能种下 plant_id 的草地**（plant_id 空 = 随便一块空草地）
##
## 对齐 Dream `arrow_lawn()`：落点由宿主每帧重找（格子被占了就跟着换一块），
## 关卡脚本只写「指草坪」。
func arrow_lawn(plant_id: StringName = &"") -> void:
	var event := BattleEventArrow.new()
	event.target = BattleEventArrow.Target.LAWN
	event.plant_id = plant_id
	await _run_event(event, "箭头指向草地")


## 箭头指向草坪上第一株还活着的植物（对齐 Dream `arrow_plant()`）
func arrow_plant() -> void:
	var event := BattleEventArrow.new()
	event.target = BattleEventArrow.Target.PLANT
	await _run_event(event, "箭头指向草坪上的植物")


## 教程专属：草皮闪烁（原版「点草地种下种子」那一步整条草皮一明一暗）
func sod_flash(active: bool = true) -> void:
	var event := BattleEventSodFlash.new()
	event.active = active
	await _run_event(event, "草皮闪烁")


## 教程专属：单独掉一颗阳光
func spawn_sun(position: Vector2 = Vector2(360.0, 210.0), value: int = 25) -> void:
	var event := BattleEventSpawnSun.new()
	event.position = position
	event.value = value
	await _run_event(event, "生成一颗阳光")


## 等玩家捡起一张卡（plant_id 空 = 任意）
func wait_take_card(plant_id: StringName = &"", timeout: float = 0.0) -> void:
	await _wait_action(BattleEventWaitAction.Kind.TAKE_CARD, 1, plant_id, 0, timeout,
		"等待玩家捡起卡片")


## 等草坪上出现 count 株植物
func wait_plant(count: int = 1, plant_id: StringName = &"") -> void:
	await _wait_action(BattleEventWaitAction.Kind.PLANT, count, plant_id, 0, 0.0,
		"等待玩家种下植物")


## 限时等玩家种下 count 株：时限内种下返回 true，到点没动手返回 false
func wait_plant_timeout(count: int = 1, plant_id: StringName = &"",
		timeout: float = 4.0) -> bool:
	var event := _make_action(BattleEventWaitAction.Kind.PLANT, count, plant_id, 0, timeout)
	await _run_event(event, "限时等待玩家种下植物")
	return event.is_done


## 等玩家收走一颗阳光
func wait_collect_sun() -> void:
	await _wait_action(BattleEventWaitAction.Kind.COLLECT_SUN, 1, &"", 0, 0.0,
		"等待玩家收集阳光")


## 等阳光攒到 sun_value
func wait_sun_enough(sun_value: int = 100) -> void:
	await _wait_action(BattleEventWaitAction.Kind.SUN_ENOUGH, 0, &"", sun_value, 0.0,
		"等待阳光足够")


## 等玩家拿起铲子（1-5 铲子教学）
func wait_take_shovel() -> void:
	await _wait_action(BattleEventWaitAction.Kind.TAKE_SHOVEL, 1, &"", 0, 0.0,
		"等待玩家拿起铲子")


## 等玩家铲掉 count 株植物（1-5 铲子教学）
func wait_dig_plant(count: int = 1) -> void:
	await _wait_action(BattleEventWaitAction.Kind.DIG_PLANT, count, &"", 0, 0.0,
		"等待玩家铲掉植物")


## 等草坪上一株植物都不剩（1-5 铲子教学收尾）
func wait_dig_all() -> void:
	await _wait_action(BattleEventWaitAction.Kind.DIG_ALL, 1, &"", 0, 0.0,
		"等待玩家铲光草坪")


## 等场上出现第一只僵尸（超时也放行；对齐 Dream `wait_zombie_appear()`）
##
## 给「僵尸一来就收提示条 / 放下一句台词」用：[param timeout] 默认 30 秒，
## 到点还没等到就不卡流程（首波 18 秒 + 旗帜波前的波动都在这个窗口里）。
func wait_zombie_appear(timeout: float = 30.0) -> void:
	await _wait_action(BattleEventWaitAction.Kind.ZOMBIE_APPEAR, 1, &"", 0, timeout,
		"等待第一只僵尸出现")


## 流程中途直接摆植物（原版 `Board::NewPlant()`）：不花阳光、不经过卡槽
##
## 进关就该在那儿的（1-5 铲子教学那 3 株豌豆射手）别用这里，写 `_init()` 的 `initial_plants`：
## 那种植物要在过场第一帧就站着，不能等流程走到某一步。
## [param cells] 每项 `Vector2i(x = 列, y = 行)`，与 `BattleMap.get_cell_at()` 同序。
func system_plant(plant_id: StringName, cells: Array[Vector2i]) -> void:
	var event := BattleEventSpawnPlant.new()
	event.plant_id = plant_id
	event.cells = cells
	await _run_event(event, "摆放植物")


## 屋顶开局预铺花盆（原版 `Board::plant_flower_pot_columns()`）：从第 1 列起整列铺
##
## `columns = 4` 是原版屋顶 5-1~5-4 的口径；行数按屋顶 5 行。裸屋顶没盆就无处可种，
## 这段必须排在戴夫台词 / 选卡之前，让玩家一进场就看见种植位。
func plant_flower_pot_columns(columns: int = 4, rows: int = 5) -> void:
	var cells: Array[Vector2i] = []
	for col in columns:
		for lane in rows:
			cells.append(Vector2i(col, lane))
	await system_plant(&"pvz:flower_pot", cells)


func _make_action(kind: BattleEventWaitAction.Kind, count: int, plant_id: StringName,
		sun_value: int, timeout: float) -> BattleEventWaitAction:
	var event := BattleEventWaitAction.new()
	event.kind = kind
	event.count = count
	event.plant_id = plant_id
	event.sun_value = sun_value
	event.timeout = timeout
	return event


func _wait_action(kind: BattleEventWaitAction.Kind, count: int, plant_id: StringName,
		sun_value: int, timeout: float, note: String) -> void:
	await _run_event(_make_action(kind, count, plant_id, sun_value, timeout), note)


## 本关在当前周目是否已经通关过（教程 / 一次性演出只播一次）
func is_cleared() -> bool:
	if _host == null or not is_instance_valid(_host):
		return false
	if _host.has_method("is_level_cleared"):
		return bool(_host.is_level_cleared())
	return false


## 冒险**另一关**有没有通关过（对齐 Dream `is_level_success(level_save_key)`）
##
## 本作存档按「关号 + 周目」记、不用存档名：1-1 = 1 …… 5-10 = 50（[member adventure_level] 同口径）。
## 给「本关演不演某段要看前置关通没通过」用：
##   if is_adventure_level_cleared(12):    ## 2-2 打过 → 商店已经开门
##       ...
## [param round_index] 1 = 首周目（与 [method is_cleared] 同口径，查首周目那份记录）。
func is_adventure_level_cleared(level_number: int, round_index: int = 1) -> bool:
	if level_number <= 0:
		return false
	var dir := UserManager.get_current_user_dir()
	if dir.is_empty():
		return false
	return AdventureSave.load_from_dir(dir).is_cleared(level_number, maxi(round_index, 1))
#endregion


#region 一关专属的胜负 / 格子限种（观星这类关卡挂在这里，跨关复用的别抄进各关）

## 本关是否用「关卡自己的判胜条件」替代「最后一波清完就赢」（原版 `Challenge::Update()` 的轮询关）
##
## true 时流程每帧问一次 [method is_custom_victory_met]，达标立刻判胜 ——
## 也就是说这类关**不必等出怪走到最后一波**（观星：星星轮廓点种满就赢）。
func has_custom_victory() -> bool:
	return false


## 关卡自定义判胜条件现在达没达成（只有 [method has_custom_victory] 为 true 时会被问）
func is_custom_victory_met() -> bool:
	return false


## 波次全打完、僵尸也清光了，但自定义判胜条件还没达成时，判负还是照常判胜
##
## 默认 false（照常判胜）；观星这类「有限波次内要达标」的关覆写成 true。
func loses_when_waves_cleared() -> bool:
	return false


## 自定义进度条（0~1；只有接了 `meter_progress_provider` 的模式会问）
##
## 僵尸迷阵：配对次数 / 75。管理器由宿主建、关卡脚本拿，所以这里动态问宿主要。
func get_beghouled_progress() -> float:
	if _host != null and is_instance_valid(_host) and _host.has_method("get_beghouled"):
		var mode: Node = _host.get_beghouled()
		if mode != null and is_instance_valid(mode) and mode.has_method("get_progress"):
			return mode.get_progress()
	return 0.0


## 格子级的种植限制（原版 `Board::CanPlantAt()` 里按关卡模式挡的那几支）：
## 返回非空 = 这一格不能种这张卡，串就是拒因；默认什么都不挡。
##
## 与 `BattleManager.get_place_reject_reason()` 里那些系统规则（越界 / 已有植物 / 墓碑…）并列，
## 由 [`BattleManager`](../battle_manager.gd) 在解出植物定义之后问一次。
## [param lane] 行（0 起）、[param col] 列（0 起）。
func get_cell_plant_reject_reason(_def: PlantDef, _lane: int, _col: int) -> String:
	return ""


## 僵尸卡落点的限放（只有 `can_place_zombie_cards` 的关会被问）：
## 返回非空 = 这一格不能放，串就是拒因；默认整块草坪都能放。
##
## 系统规则（行 / 列越界、没铺草皮的行、卡片冷却 / 阳光）由宿主先判，这里只加「这一关特有」的。
func get_zombie_card_reject_reason(_def: ZombieDef, _lane: int, _col: int) -> String:
	return ""


## 右下进度条是否改由关卡自己给比例（负数 = 照流程的波次进度）
##
## 拉霸的进度条在原版里是「已收集阳光 / 2000」（`Challenge::Update()` 的
## `mProgressMeterWidth = TodAnimateCurve(0, 2000, sun, 0, PROGRESS_METER_COUNTER, ...)`），
## 与波次无关，所以这条由关卡覆写。
func get_progress_ratio_override() -> float:
	return -1.0


## 进度条上要不要画旗帜（拉霸这类「连续挑战」原版 `ProgressMeterHasFlags()` 返回 false）
func progress_meter_shows_flags() -> bool:
	return true
#endregion


## 跑一个流程事件：填备注后 await 它的 run()
##
## 宿主没了 / 流程已取消就直接放弃这段流程：流程协程可能挂在某个等待上时玩家退出了关卡，
## 醒来后再访问宿主就是已释放对象。取消判定收在这一个口子上，关卡脚本逐句不用再判。
func _run_event(event: BattleTimelineEvent, note: String) -> void:
	event.note = note
	if not event.is_enabled:
		return
	if _is_cancelled():
		return
	await event.run(_host)


## 流程是否已被宿主取消（退出关卡 / 切场景）
func _is_cancelled() -> bool:
	if _host == null or not is_instance_valid(_host):
		return true
	if _host.has_method("is_flow_cancelled"):
		return bool(_host.is_flow_cancelled())
	return false
#endregion


## 把本关参数套进一份流程实例（宿主进关时调；场景实例由宿主从注册表取）
##
## [param base_wave_override] > 0 时用流程里 `start_battle(wave_count)` 显式传的首周目波数，
## 仍走 `convert_wave_count()` 换算本周目；不传就用字段 `wave_count`。
func configure_flow(flow: BattleFlow, scene: BattleSceneSetting, round_index: int = 1,
		base_wave_override: int = -1) -> void:
	if flow == null:
		Log.error("BattleLevel(%s)：configure_flow 收到空流程" % String(level_id))
		return
	var base := base_wave_override if base_wave_override > 0 else wave_count
	flow.setup(scene, adventure_level, round_index,
		convert_wave_count(base, round_index), get_first_wave_delay(round_index))
	flow.use_flag_wave_gap = flag_wave_gap
	## 生存：每阶 10 / 20 波、旗间不结算（流程换成 `BattleFlowSurvival`）
	if is_survival and flow.has_method("configure_survival"):
		flow.configure_survival(self)
	## 砸罐子关没有波次：僵尸全从罐子里出来，胜负由罐子层按「罐空 + 无活僵尸」判
	## （`BattleFlow.finish_battle()`），别让流程自己发波 / 插旗
	if is_pot_mode:
		flow.spawn_waves = false
		flow.use_flag_waves = false
	## 我是僵尸同样没有波次：胜负由脑子层判（5 颗吃完 / 无僵尸且没钱）
	if is_izombie:
		flow.spawn_waves = false
		flow.use_flag_waves = false
	## 僵王战：僵尸全部由僵王投放，没有自然波次 / 旗帜波 / 最后一波大字；
	## 胜负由僵王死亡那一下 `BattleFlow.finish_battle()` 判（见 `ZombieBossComponent`）
	if is_final_boss:
		flow.spawn_waves = false
		flow.use_flag_waves = false
		flow.use_final_wave_banner = false
	## 打僵尸（冒险 2-5 / 迷你游戏 15）：原版 `WhackAZombieSpawning()` 把波写成**固定 20 秒窗口**
	## —— 没有旗帜波，也不按「本波打残」提前发下一波，窗口最后 3 秒不再冒新怪（那一段在导演里）。
	if is_whack_a_zombie:
		flow.use_flag_waves = false
		flow.use_health_skip = false
		flow.wave_interval_seconds = 20.0
		flow.wave_interval_range_seconds = 0.0
	## 拉霸：原版 `IsContinuousChallenge()` 的关，最后一波发完继续发（波号一直涨、每 10 波一面旗），
	## 永远不会因为「波次打完」结束；胜负只看 2000 阳光的奖杯
	if is_slot_machine:
		flow.repeat_last_wave = true
		flow.use_final_wave_banner = false
	## 僵尸迷阵：同样是连续挑战，但原版最后一波之后出怪表是空的，不再补怪；
	## 进度条换成「配对次数 / 75」，没有旗帜刻度
	if is_beghouled or is_beghouled_twist:
		flow.continuous_waves = true
		flow.use_final_wave_banner = false
		flow.meter_flags_enabled = false
		flow.meter_progress_provider = get_beghouled_progress
	## 关卡自定义判胜（观星：轮廓点种满就赢，不等最后一波）：接上就每帧问一次
	if has_custom_victory():
		flow.victory_provider = is_custom_victory_met
		flow.lose_on_waves_cleared = loses_when_waves_cleared()


#region 流程钩子（子类按需覆写；默认什么都不做）
## 流程开始（入场）时
func on_flow_started(_flow: BattleFlow) -> void:
	pass


## 发一波僵尸时
func on_wave_started(_flow: BattleFlow, _wave: int, _is_flag: bool) -> void:
	pass


## 本关胜利
func on_level_won(_flow: BattleFlow) -> void:
	pass


## 本关失败
func on_level_lost(_flow: BattleFlow) -> void:
	pass


## 传送带抽卡权重钩子：每抽一张调一次，返回这张卡本次的权重（0 = 本次不抽它）
##
## [param bank] 卡槽（可读 `conveyor_packet_count()` 数场上已有的同类卡）；
## [param battlefield] 战斗管理器（可读 `get_plants()` 数场上空花盆）。
## 默认原样放行；只有需要按场面调权重的关（5-10 僵王战）覆写。
func conveyor_weight_for(_card_id: StringName, weight: int, _bank: SeedBank,
		_battlefield: Node) -> int:
	return weight
#endregion


## 数据是否可用（登记后由 `BattleLevels.create()` 校验）
func is_valid() -> bool:
	return adventure_level >= 0 \
		and not display_name.is_empty() \
		and scene_id != &"" \
		and wave_count > 0 \
		and not flow_id.is_empty()
