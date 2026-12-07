extends BattleLevel
## 冒险 4-10：后院·浓雾，20 波；**迷你 boss 关**（原版 `LawnApp::IsMiniBossLevel()`：
## 冒险 10 / 20 / 30 / 40，二周目不按「不足 10 补 20、其余 +10」加波）。
##
## 本关是浓雾篇的传送带关（原版 `Board::HasConveyorBeltSeedBank()` 含迷你 boss）：
## 不选卡、不花阳光、不掉天降阳光，皮带按权重抽 8 种植物；出怪点数照迷你 boss 乘 3
## （`ZombieWaves.MINI_BOSS_MULTIPLIER`），首波 1 秒就来。
##
## 4-10 在原版同时是「暴雨夜」（`LawnApp::IsStormyNightLevel()` = 冒险 40 关）：
## 平时整块草坪纯黑、打闪电的那一瞬才亮起来（`StormWeather`，见 `docs/模块/关卡4-10.md`）；
## 二周目起中段还会夹带一只**雪人**客串（`decorate_wave()`，见 `docs/模块/迷雾僵尸.md` §6）。
##
## 一关一个脚本：场景 / 波数 / 特殊标记都写在这里，改这一关的节奏只动本文件。
## 二周目的波数换算在 `BattleLevel.get_wave_count()`，不要在这里展开。
##
## 雾左沿 37~40 关都是第 4 列（`Board::LeftFogColumn()`），本关不写列号；
## 小丑 / 气球 / 矿工 / 跳跳的机制见 `docs/模块/迷雾僵尸.md`。

## 雪人（原版只在 4-10 中段来一次）
const YETI_ID := &"pvz:yeti"
## 本进程内雪人是否已经**真的进场**（原版 `LawnApp::mSawYeti`：会话级，重开游戏才复位；
## 同一局里重打 4-10 不会再见到第二只）
static var _yeti_seen := false
## 本局雪人安排在哪一波（1 起；0 = 本局不来）
static var _yeti_wave := 0


func _init() -> void:
	adventure_level = 40
	display_name = "4-10"
	## 每局重新排：上一局记下的「雪人在第几波」不带过来（`_yeti_seen` 是进程级的，不清）
	_yeti_wave = 0
	scene_id = BattleScenes.FOG
	wave_count = 20
	## 原版迷你 boss `mZombieCountDown = 100` tick：开战 1 秒就发第一波
	## （暴雨夜那一支先写 200，迷你 boss 分支随后覆盖成 100）
	first_wave_delay = 1.0
	## 本关允许出怪（原版 `gZombieAllowedLevels` 第 40 关一行；旗帜只由旗帜波固定放）
	allowed_zombies = [&"pvz:normal", &"pvz:flag", &"pvz:cone", &"pvz:bucket",
		&"pvz:jack_in_the_box", &"pvz:balloon", &"pvz:digger", &"pvz:pogo"]
	## 迷你 boss：二周目波数停在 20（原版 `PickZombieWaves()` 的 `!IsMiniBossLevel()` 分支）
	is_mini_boss = true
	## 暴雨夜：雨 + 黑幕 + 闪电整关挂上（原版 `IsStormyNightLevel()`）
	has_storm = true
	## 传送带关：不选卡、没有阳光账户、不掉天降阳光（原版传送带卡不花阳光）
	can_choose_cards = false
	starting_sun = 0
	drop_sky_sun = false
	conveyor_mode = true
	## 原版 `Challenge::StartLevel()` 给暴雨夜 / 迷你 boss 都写 `mConveyorBeltCounter = 200`
	## （2 秒后补第一张；之后按皮带上剩几张 400~1000 tick）
	conveyor_initial_delay = 2.0
	## 卡池与权重照原版 `Challenge::UpdateConveyorBelt()` 的 `mLevel == 40` 分支：
	## 莲叶 25 / 海蘑菇 10 / 磁力菇 5 / 三叶草 5 / 仙人掌 15 / 杨桃 25 / 裂荚豌豆 5 / 南瓜头 10
	conveyor_cards = [
		&"pvz:lily_pad",
		&"pvz:sea_shroom",
		&"pvz:magnet_shroom",
		&"pvz:blover",
		&"pvz:cactus",
		&"pvz:starfruit",
		&"pvz:split_pea",
		&"pvz:pumpkin",
	]
	conveyor_weights = [
		{"card": &"pvz:lily_pad", "weight": 25},
		{"card": &"pvz:sea_shroom", "weight": 10},
		{"card": &"pvz:magnet_shroom", "weight": 5},
		{"card": &"pvz:blover", "weight": 5},
		{"card": &"pvz:cactus", "weight": 15},
		{"card": &"pvz:starfruit", "weight": 25},
		{"card": &"pvz:split_pea", "weight": 5},
		{"card": &"pvz:pumpkin", "weight": 10},
	]
	## 不写 `complete_loot`：第 40 关按 `LootAwards.award_seed_index(40) = 32`
	## （`SEED_CABBAGEPULT`）算成卷心菜投手种子包；重打 / 二周目由宿主改判钱袋


## 流程：起暴雨夜 → 预览僵尸 → 卡槽落下 → 小推车 → 准备安放植物 → 传送带开转 → 开战 → 结算
##
## 不选卡，所以没有 `choose_card()`；后院浓雾关不挪镜头，卡槽直接落到 6000 tick 那一段
## （与 1-10 / 3-10 同口径），落下走 `show_seed_bank()`（传送带不能用 `set_seed_bank()`）。
## 皮带与第一波同一拍启动。暴雨夜排在第一拍：原版 `Challenge::StartLevel()` 进关就把
## 黑幕拉上，过场也是黑着过的。
func run_flow(host: Node) -> void:
	bind_host(host)
	await start_storm_weather()
	await preview_zombie()
	await show_seed_bank()
	await init_lawn_mover()
	await ready_set_plant()
	await start_conveyor()
	await start_battle()
	await gain()


## 暴雨夜的固定客串：中段那一波多带一只雪人（原版 `PickZombieWaves()` 的 `aWave == mNumWaves / 2`）
##
## 原版还要 `CanSpawnYetis()`：通关过一次冒险、且二周目或当前进度已到 40 关；
## 雪人来了就记进 `mSawYeti`，一个进程只来一次。这里照抄这个口径。
func decorate_wave(wave_ids: Array[StringName], wave: int, total: int,
		_round_index: int) -> Array[StringName]:
	if _yeti_seen or not can_spawn_yeti():
		_yeti_wave = 0
		return wave_ids
	var mid_wave := floori(total / 2.0) + 1
	_yeti_wave = mid_wave
	if wave != mid_wave:
		return wave_ids
	wave_ids.append(YETI_ID)
	return wave_ids


## 雪人**真的进场**那一拍才记 `mSawYeti`（原版在 `ZombieInitialize()` 里写）：
## 没打到中段就重开，这次客串机会还在，不会被出怪表预生成白吃掉
func on_wave_started(_flow: BattleFlow, wave: int, _is_flag: bool) -> void:
	if _yeti_wave > 0 and wave == _yeti_wave:
		_yeti_seen = true


## 原版 `LawnApp::CanSpawnYetis()`：没通关过冒险就不来；
## 二周目（`finished_adventure >= 2`）或进度已到 40 关（`level >= adventure_level`）才来
func can_spawn_yeti() -> bool:
	var profile := UserManager.get_current_profile()
	if profile == null or profile.finished_adventure <= 0:
		return false
	return profile.finished_adventure >= 2 or profile.level >= adventure_level
