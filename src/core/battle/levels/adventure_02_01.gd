extends BattleLevel
## 冒险 2-1：前院·夜晚，10 波。
##
## 一关一个脚本：场景 / 波数 / 特殊标记都写在这里，改这一关的节奏只动本文件。
## 二周目的波数换算在 `BattleLevel.get_wave_count()`，不要在这里展开。
##
## 夜晚关的三件事都在本文件里看得见：
##   · 天不掉阳光（`BattleScenes.FRONT_NIGHT` 的 `is_day_sun = false`，关卡不用再写）；
##   · 开场墓碑（`grave_stones`，原版 `Board::AddGraveStones()` 第 11 关：6 列 1、7 列 1、8 列 2）；
##   · 新僵尸：报纸僵尸（原版 `ZOMBIE_NEWSPAPER`，第 11 关起允许，中段固定放一只）。

func _init() -> void:
	adventure_level = 11
	display_name = "2-1"
	scene_id = BattleScenes.FRONT_NIGHT
	wave_count = 10
	## 本关允许出怪（原版 `gZombieAllowedLevels` 第 11 关一行；权重 0 的只由固定规则放）
	allowed_zombies = [&"pvz:normal", &"pvz:flag", &"pvz:newspaper"]
	## 开场墓碑：第 6 列 1 座、第 7 列 1 座、第 8 列 2 座
	grave_stones = [
		{"col": 6, "count": 1},
		{"col": 7, "count": 1},
		{"col": 8, "count": 2},
	]


## 流程：预览僵尸 → 立墓碑 → 选卡 → 小推车 → 准备安放植物 → 开战 → 结算
## （墓碑在选卡时就从土里升起来，原版 `TimeGraveStoneStart` 与卡槽是同一拍）
func run_flow(host: Node) -> void:
	bind_host(host)
	await preview_zombie()
	await spawn_graves()
	await choose_card()
	await init_lawn_mover()
	await ready_set_plant()
	await start_battle()
	await gain()
