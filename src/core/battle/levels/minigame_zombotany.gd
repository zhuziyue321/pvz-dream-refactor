extends BattleLevel
## 迷你游戏「植物僵尸」（ZomBotany，原版 `GAMEMODE_CHALLENGE_WAR_AND_PEAS`，挑战表下标 15 /
## 迷你游戏第 1 张）：白天前院 20 波，出场的僵尸头顶各挂一株植物。
##
## 规则照 `../stabledecompile-master/Lawn/Board.cpp` + `Challenge.cpp` + `Zombie.cpp`：
##   · 场景 = 白天前院（`Board::PickBackground()` 的 `BACKGROUND_1_DAY`），5 行 9 列；
##   · 波数 20（`InitZombieWaves()` 的 `mNumWaves = 20`），点数倍率 1；
##   · 允许出怪只有两种（`Challenge.cpp` 那一支）：豌豆僵尸 + 坚果僵尸，**没有普僵**；
##   · 旗帜波照常 ×2.5，但**不补** `min(points, 8)` 只普僵、也不补旗帜僵尸
##     （`InitZombieWaves()` 里 WAR_AND_PEAS 的例外分支）—— 大波只是同两种头更密；
##   · 初始阳光 50，正常选卡（原版 `InitLevel()` 的非特殊模式口径）；
##   · 墓碑 / 天降阳光 / 小推车都按前院常规。
##
## 僵尸数值与六个头的挂载 / 行为见 `ZombieData.ZOMBIES`（`zombotany` 字段）与
## `ZombieZombotanyComponent`；机制 / 差异 / 回归清单见 `docs/模块/植物僵尸.md`。

## 原版 `InitZombieWaves()`：`GAMEMODE_CHALLENGE_WAR_AND_PEAS` 的 `mNumWaves = 20`
const WAVE_COUNT := 20


func _init() -> void:
	## 非冒险模式：卡池 = 全部已登记植物
	adventure_level = 0
	display_name = "植物僵尸"
	scene_id = BattleScenes.FRONT_DAY
	wave_count = WAVE_COUNT
	## 原版点数倍率分支不含这一关，倍率 1
	zombie_points_multiplier = 1.0
	## 原版 `Challenge.cpp` 的 WAR_AND_PEAS 允许表：只有这两种植物头
	allowed_zombies = [
		&"pvz:pea_head",
		&"pvz:wallnut_head",
	]
	## 挑战关的允许表已经是「全开」口径，不再按 `first_wave` 卡
	respect_zombie_first_wave = false
	## 旗帜波不补普僵 / 旗帜僵尸（原版 WAR_AND_PEAS 的例外）
	flag_wave_spawns_plain_zombies = false
	## 不写 `complete_loot`：迷你游戏按挑战表掉奖杯 / 钱袋（`battle_screen._pick_level_loot()`）


## 流程：预览僵尸 → 选卡 → 小推车 → 准备安放 → 开战 → 结算
func run_flow(host: Node) -> void:
	bind_host(host)
	await preview_zombie()
	await choose_card()
	await init_lawn_mover()
	await ready_set_plant()
	await start_battle()
	await gain()
