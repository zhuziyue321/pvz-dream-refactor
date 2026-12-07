extends BattleLevel
## 迷你游戏「观星」（原版 `GAMEMODE_CHALLENGE_SEEING_STARS` = "Seeing Stars"，挑战表下标 21 /
## 迷你游戏第 7 张）：白天前院的草坪上画着一个星星轮廓，**每个轮廓点都种上星星果就通关**。
##
## 规则照 `../stabledecompile-master/Lawn/Challenge.cpp` 的观星那一支 + `Board.cpp`：
##   · 场景 = 白天前院（`Board::InitLevel()` 的 `GAMEMODE_CHALLENGE_SEEING_STARS` 分支
##     给 `BACKGROUND_1_DAY`），5 行 9 列；
##   · 轮廓点图 `gArtChallengeStarFruit`（`Challenge.cpp:2646` 那张 6×9 表）：
##     本关草坪 5 行，表里第 6 行全空，落在草坪上的共 **14 个点**：
##     ```
##     ...#.....
##     ...##....
##     .######..
##     ...###...
##     ...#..#..
##     ```
##   · **轮廓点上只收星星果**（另放南瓜头 / 莲叶当载体，原版同款例外），放别的会弹
##     `[ADVICE_WRONG_ART_TYPE]`「你只能把星星果种子种在这里」；轮廓点之外**不挡**
##     （原版 `Board::CanPlantAt()` 只在「这一格本身有预留植物」时才挡，别处随便种）；
##   · 没种上的轮廓点上画一棵半透明星星果虚影（原版 `Challenge::DrawArtChallenge()`，
##     白 alpha 100/255）；种上（或站了别的植物）就收起来，见 `SeeingStarsOutline`；
##   · 波次：非冒险模式落到 `PickZombieWaves()` 的最后一支 `mNumWaves = 40`；
##     白名单 = 普通 / 旗帜 / 路障 / 铁桶，点数倍率 1（`Board.cpp:666-686` 不含这一支）；
##   · 选卡：原版 `SeedChooserScreen` 把星星果**预选进卡槽**（玩家摘掉会弹
##     `[SEED_CHOOSER_SEEING_STARS_WARNING]`），本作照预选做，摘不摘不拦。
##
## 与原版的差异（一处，写在这里别再翻原版猜）：
##   · 原版 PC 是**无限波次**（`IsContinuousChallenge()`：最后一波发完就重复最后一波），
##     永远不会因为波次打完而结束。本作没有无限波循环，改按手机版口径：**4 面旗帜 = 40 波**
##     （第 40 波清完还没种满就算输），与 Dream `minigame_07_seeing_stars.gd` 一致。
##   · 原版「摘掉星星果」有确认弹窗，本作只预选、不拦（选卡界面没有警告框这一档）。
##
## 胜负不走「最后一波清完就赢」：判胜条件挂在 [method has_custom_victory] 上，
## 流程每帧问一次 [method is_custom_victory_met]，种满那一刻就结算（见 `BattleFlow.victory_provider`）。

## 星星轮廓点（`Vector2i(x = 列, y = 行)`，行 / 列都 0 起，与 `BattleMap.get_cell_at()` 同序）
## 原版表 `gArtChallengeStarFruit` 去掉全空的第 6 行 = 这 14 个点（顺序按原版逐行扫）
const STAR_CELLS: Array[Vector2i] = [
	Vector2i(3, 0),
	Vector2i(3, 1), Vector2i(4, 1),
	Vector2i(1, 2), Vector2i(2, 2), Vector2i(3, 2), Vector2i(4, 2), Vector2i(5, 2), Vector2i(6, 2),
	Vector2i(3, 3), Vector2i(4, 3), Vector2i(5, 3),
	Vector2i(3, 4), Vector2i(6, 4),
]
## 轮廓点上要种的植物（原版 `gArtChallengeStarFruit` 里填的就是它）
const STAR_FRUIT_ID := &"pvz:starfruit"
## 轮廓点上除了星星果还能放的东西（原版 `CanPlantAt()` 的 `SEED_LILYPAD` / `SEED_PUMPKINSHELL` 例外）：
## 它们只是载体，挡不住「这一格要种星星果」，所以不算违规；南瓜头罩着的星星果照样算达标
const STAR_CELL_CARRIERS: Array[StringName] = [&"pvz:pumpkin", &"pvz:lily_pad"]
## 轮廓点上种别的东西时弹的那句（原版 `[ADVICE_WRONG_ART_TYPE]`：你只能把{SEED} 种子种在这里）
const WRONG_ART_ADVICE := "你只能把星星果种子种在这里"
## 开打时那句提示（原版 `[ADVICE_FILL_IN_STARFRUIT]`）
const FILL_IN_ADVICE := "用星星果塞满这个被围出的空间吧！"
## 本关几面旗（原版手机版「4 面旗帜内种满」，见文件头的差异说明）
const FLAG_COUNT := 4
## 每面旗几波
const WAVES_PER_FLAG := 10

## 轮廓虚影层（挂上战场，跟着场景释放；只存一份用来重进关时替换）
var _outline: SeeingStarsOutline = null


func _init() -> void:
	## 非冒险模式：卡池 = 全部已登记植物（星星果一定在候选里，见 `get_preselected_cards()`）
	adventure_level = 0
	display_name = "观星"
	scene_id = BattleScenes.FRONT_DAY
	wave_count = FLAG_COUNT * WAVES_PER_FLAG
	## 原版点数倍率分支不含观星，倍率 1
	zombie_points_multiplier = 1.0
	## 白名单照原版落默认那三种（外加旗帜，旗帜只由旗帜波固定放）
	allowed_zombies = [
		&"pvz:normal",
		&"pvz:flag",
		&"pvz:cone",
		&"pvz:bucket",
	]
	## 不写 `complete_loot`：迷你游戏按挑战表掉奖杯 / 钱袋（`battle_screen._pick_level_loot()`）


## 选卡界面：星星果预选进卡槽（原版卡槽 0 就是它，玩家摘掉会警告）
func get_preselected_cards(registries: ModRegistries) -> Array[CardDef]:
	var cards: Array[CardDef] = []
	var card := CardRegistry.find(registries, STAR_FRUIT_ID)
	if card != null:
		cards.append(card)
	return cards


## 流程：预览僵尸 → 选卡 → 挂星星虚影 → 小推车 → 准备安放 → 开战（种满即胜）
func run_flow(host: Node) -> void:
	bind_host(host)
	await preview_zombie()
	await choose_card()
	## 虚影要在玩家开始动手之前就在：原版这层是 `Board::DrawBackdrop()` 的一部分
	_spawn_outline(host)
	await init_lawn_mover()
	await ready_set_plant()
	fast_hint(FILL_IN_ADVICE)
	await start_battle()
	await gain()


#region 一关专属：轮廓点 / 限种 / 判胜
## 这一格是不是星星轮廓点（[param lane] 行、[param col] 列，都 0 起）
func is_star_cell(lane: int, col: int) -> bool:
	return STAR_CELLS.has(Vector2i(col, lane))


## 轮廓点限种（原版 `Board::CanPlantAt()` 的 `IsArtChallenge()` 分支）：
## 轮廓点上只收星星果 + 南瓜头 / 莲叶，别的一律挡下并弹 `WRONG_ART_ADVICE`
func get_cell_plant_reject_reason(def: PlantDef, lane: int, col: int) -> String:
	if def == null or not is_star_cell(lane, col):
		return ""
	if def.id == STAR_FRUIT_ID or STAR_CELL_CARRIERS.has(def.id):
		return ""
	## 冰西瓜这类「星星果的升级」不在原版这张表里：原版按 `SEED_TYPE` 判，升级植物是另一套 id，
	## 这里同样只认星星果本体（升级卡在迷你游戏里买不到，不影响）
	return WRONG_ART_ADVICE


## 本关用「种满轮廓点」替代「最后一波清完就赢」
func has_custom_victory() -> bool:
	return true


## 14 个轮廓点是不是都种上了星星果（南瓜头罩着的也算 —— 原版取的是普通位那一株）
func is_custom_victory_met() -> bool:
	if _host == null or not is_instance_valid(_host):
		return false
	var manager: BattleManager = null
	if _host.has_method("get_battle_manager"):
		manager = _host.get_battle_manager()
	if manager == null:
		return false
	for cell: Vector2i in STAR_CELLS:
		if not is_star_cell_planted(manager, cell):
			return false
	return true


## 波次打完还没种满 = 判负（手机版「4 面旗帜内种满」的时限）
func loses_when_waves_cleared() -> bool:
	return true


## 这一格（[param cell] = `Vector2i(x = 列, y = 行)`）上有没有星星果（任意一层，南瓜头不算）
func is_star_cell_planted(manager: BattleManager, cell: Vector2i) -> bool:
	if manager == null:
		return false
	for plant: Plant in manager.get_plants_at(cell.y, cell.x):
		if plant != null and is_instance_valid(plant) and plant.id == STAR_FRUIT_ID:
			return true
	return false


## 还差几个轮廓点（调试 / 日志用）
func get_unplanted_count() -> int:
	if _host == null or not is_instance_valid(_host) or not _host.has_method("get_battle_manager"):
		return STAR_CELLS.size()
	var manager: BattleManager = _host.get_battle_manager()
	if manager == null:
		return STAR_CELLS.size()
	var unplanted := 0
	for cell: Vector2i in STAR_CELLS:
		if not is_star_cell_planted(manager, cell):
			unplanted += 1
	return unplanted
#endregion


#region 内部：把虚影层挂上战场
## 建 / 重建轮廓虚影层（进场一次；重进关时旧的那层会被换掉，不留两叠）
func _spawn_outline(host: Node) -> void:
	if host == null or not host.has_method("get_battle_manager"):
		return
	var manager: BattleManager = host.get_battle_manager()
	if manager == null:
		return
	var battlefield := manager.get_battlefield()
	if battlefield == null:
		Log.error("观星：取不到战场层，星星轮廓没有挂上")
		return
	if _outline != null and is_instance_valid(_outline):
		_outline.queue_free()
	_outline = SeeingStarsOutline.new()
	_outline.name = "SeeingStarsOutline"
	_outline.setup(manager, STAR_CELLS, STAR_FRUIT_ID, func(cell: Vector2i) -> bool:
		return is_star_cell_planted(manager, cell))
	battlefield.add_child(_outline)
#endregion
