extends BattleLevel
## 冒险 5-5：屋顶·白天，20 波（二周目 30）。**蹦极闪电战**（原版 `LawnApp::IsBungeeBlitzLevel()`）。
##
## 本关不选卡、不花阳光、不掉天降阳光，走传送带：花盆 50 / 大嘴花 25 / 南瓜头 15 /
## 樱桃炸弹 10（原版 `Challenge::UpdateConveyorBelt()` 的 `IsBungeeBlitzLevel()` 分支）。
## 出怪点数 ×2（原版 `Board::PickZombieWaves()` 的同一支），首波 2 秒
## （原版 `Challenge::StartLevel()` 的 `mZombieCountDown = 200`）。
##
## 核心玩法：**僵尸不从场地右沿走进来，全部由蹦极僵尸吊到场上**（原版
## `Board::SpawnZombieWave()` 的 BungeeBlitz 分支 → `BungeeDropZombie()`）。
##   · 空投格照 `Board::SetupBungeeDrop()`：第 5~9 列 × 5 行，每波每格只落一次；
##   · 旗帜波先固定来 5 只**偷植物**的蹦极（原版 `PickZombieWaves()` 的
##     `PutZombieInWave(ZOMBIE_BUNGEE) × 5`），**非最终旗帜波整波只有这 5 只**；
##   · 最终旗帜波在 5 只偷植物蹦极之外，照常空投常规僵尸。
##
## 首通奖励是大蒜种子包（`LootAwards` 按第 45 关算，不写 `complete_loot`）。
## 蹦极的空投模式见 `docs/模块/僵尸.md` §蹦极，本关机制见 `docs/模块/关卡5-5.md`。

## 蹦极僵尸（空投者 / 旗帜波偷植物者）
const BUNGEE_ID := &"pvz:bungee"
## 每个旗帜波固定来几只偷植物的蹦极（原版 `Board.cpp` 的 `for (int _i = 0; _i < 5; _i++)`）
const FLAG_BUNGEE_COUNT := 5
## 空投格：第 5~9 列（原版 `SetupBungeeDrop()` 的 `aGridX = 4 .. MAX_GRID_SIZE_X - 1`）
const DROP_FIRST_COL := 4
const DROP_LAST_COL := 8

## 首周目开场 11 句（原版 `CRAZY_DAVE_1301`~`1311`）
const DAVE_OPENING: Array = [
	{"text": "花园很漂亮，对吧？"},
	{"text": "你随时都可以从主菜单那里来到这个花园。"},
	{"text": "现在是时间保卫你的房子了！"},
	{"text": "我不得不警告你…"},
	{"text": "你会讨厌下一关的。"},
	{"text": "为什么？ 因为接下来是一个接一个的飞贼僵尸。"},
	{"text": "我讨厌这些糊涂的飞贼僵尸!!!"},
	{"text": "我恨他们！！"},
	{"text": "恨它们的那种执着劲！"},
	{"text": "还有那种报复心！"},
	{"text": "啊—啊—啊—那个白痴来啦！"},
]

## 重打 / 二周目只念警告那 8 句（原版 `CutScene` 的 `1304` 起）
const DAVE_REPLAY: Array = [
	{"text": "我不得不警告你…"},
	{"text": "你会讨厌下一关的。"},
	{"text": "为什么？ 因为接下来是一个接一个的飞贼僵尸。"},
	{"text": "我讨厌这些糊涂的飞贼僵尸!!!"},
	{"text": "我恨他们！！"},
	{"text": "恨它们的那种执着劲！"},
	{"text": "还有那种报复心！"},
	{"text": "啊—啊—啊—那个白痴来啦！"},
]

## 本波还能空投的格（`Vector2i(x = 列, y = 行)`）；每波取完就重铺
var _drop_cells: Array[Vector2i] = []


func _init() -> void:
	adventure_level = 45
	display_name = "5-5"
	scene_id = BattleScenes.ROOF
	wave_count = 20
	## 原版 `Challenge::StartLevel()` 的 `mZombieCountDown = 200`：开战 2 秒就来第一波
	first_wave_delay = 2.0
	## 本关允许出怪（原版 `gZombieAllowedLevels` 第 45 关一行）
	allowed_zombies = [&"pvz:normal", &"pvz:flag", &"pvz:cone", &"pvz:bucket", &"pvz:ladder"]
	## 蹦极闪电战出怪点数 ×2（原版 `Board::PickZombieWaves()` 的同一支）
	zombie_points_multiplier = 2.0
	## 蹦极狂欢：出怪预览给每只蹦极在同一行补两只（原版 `IsBungeeBlitzLevel()`）
	is_bungee_blitz = true
	## 传送带关：不选卡、没有阳光账户、不掉天降阳光
	can_choose_cards = false
	starting_sun = 0
	drop_sky_sun = false
	conveyor_mode = true
	## 原版同一支写 `mConveyorBeltCounter = 200`：开转 2 秒后滑进第一张卡
	conveyor_initial_delay = 2.0
	## 卡池与权重照原版 `Challenge.cpp` 的 `IsBungeeBlitzLevel()` 分支
	conveyor_cards = [
		&"pvz:flower_pot",
		&"pvz:chomper",
		&"pvz:pumpkin",
		&"pvz:cherry_bomb",
	]
	conveyor_weights = [
		{"card": &"pvz:flower_pot", "weight": 50},
		{"card": &"pvz:chomper", "weight": 25},
		{"card": &"pvz:pumpkin", "weight": 15},
		{"card": &"pvz:cherry_bomb", "weight": 10},
	]
	## 不写 `complete_loot`：第 45 关按 `LootAwards.award_seed_index(45) = 36`
	## （`SEED_GARLIC`）算成大蒜种子包；重打 / 二周目由宿主改判钱袋


## 流程：铺花盆 → 戴夫开场 → 预览僵尸 → 镜头归位 → 卡槽落下 → 小推车 →
## 准备安放植物 → 传送带开转 → 开战 → 结算
##
## 花盆排在最前：屋顶没有盆就无处可种。传送带关没有 `choose_card()`，
## 镜头归位要自己写（`camera_back()`），卡槽用 `show_seed_bank()` 落下。
func run_flow(host: Node) -> void:
	bind_host(host)
	await plant_flower_pot_columns(4)
	if is_cleared():
		await dave_dialog(DAVE_REPLAY)
	else:
		await dave_dialog(DAVE_OPENING)
	await preview_zombie([&"pvz:normal", &"pvz:cone", &"pvz:bucket", &"pvz:ladder"])
	await camera_back()
	await show_seed_bank()
	await init_lawn_mover()
	await ready_set_plant()
	await start_conveyor()
	await start_battle()
	await gain()


## 本波进场：常规僵尸全部由蹦极吊下来；旗帜波另加 5 只偷植物的蹦极
##
## 「出哪些僵尸」仍由 `ZombieWaves` / 预生成表决定，这里只换进场方式；
## 空投的僵尸与蹦极同帧生成，落地才放开（见 `ZombieBungeeComponent.setup_drop()`）。
func spawn_wave_zombies(spawner: ZombieSpawner, zombie_ids: Array[StringName],
		wave: int, is_flag: bool) -> Array[Zombie]:
	var manager := spawner.manager
	if manager == null or not is_instance_valid(manager):
		return spawner.spawn_wave(zombie_ids, wave, is_flag)
	var total := get_wave_count(manager.round_index)
	var spawned: Array[Zombie] = []
	if is_flag:
		var thieves: Array[StringName] = []
		for index in FLAG_BUNGEE_COUNT:
			thieves.append(BUNGEE_ID)
		spawned.append_array(spawner.spawn_wave(thieves, wave, true))
		if wave < total:
			## 非最终旗帜波：原版塞完 5 只就 `continue`，整波没有常规僵尸
			Log.info("5-5：第 %d 波旗帜波只来 %d 只偷植物的蹦极" % [wave, FLAG_BUNGEE_COUNT])
			return spawned
	_drop_cells.clear()
	for zombie_id: StringName in zombie_ids:
		var carried := _drop_zombie(manager, zombie_id, wave)
		if carried != null:
			spawned.append(carried)
		else:
			## 格子耗尽 / 蹦极建不出来：宁可普通进场，也不要本波少一只
			spawned.append_array(spawner.spawn_wave([zombie_id], wave, false))
	return spawned


#region 空投
## 把一只僵尸连同一只空投蹦极放到同一格（原版 `Zombie::BungeeDropZombie()`）
func _drop_zombie(manager: BattleManager, zombie_id: StringName, wave: int) -> Zombie:
	var cell := _take_drop_cell(manager)
	if cell.x < 0:
		Log.warn("5-5：这一波没有空投格了，%s 改为普通进场" % String(zombie_id))
		return null
	var lane: int = cell.y
	var carried := manager.spawn_zombie(zombie_id, lane, 0.0, wave)
	if carried == null:
		return null
	## 落地前不画、不走、不啃（原版 `HEIGHT_GETTING_BUNGEE_DROPPED`）
	carried.visible = false
	carried.set_motion_hold(true)
	carried.set_eat_blocked(true)
	var bungee := manager.spawn_zombie(BUNGEE_ID, lane, 0.0, wave)
	if bungee == null or bungee.bungee == null:
		_release_without_bungee(manager, carried, cell)
		return carried
	bungee.bungee.setup_drop(carried, cell)
	return carried


## 取一个本波还没用过的空投格（原版 `SetupBungeeDrop()` + 权重取后置 1 的口径）
func _take_drop_cell(manager: BattleManager) -> Vector2i:
	if _drop_cells.is_empty():
		_fill_drop_cells(manager)
	if _drop_cells.is_empty():
		return Vector2i(-1, -1)
	return _drop_cells.pop_at(randi() % _drop_cells.size())


## 铺满本波的候选空投格：第 5~9 列 × 全部可用行
func _fill_drop_cells(manager: BattleManager) -> void:
	_drop_cells.clear()
	var map := manager.get_map()
	for col in range(DROP_FIRST_COL, DROP_LAST_COL + 1):
		for lane in manager.get_row_count():
			if map != null and not map.can_use_row(lane):
				continue
			_drop_cells.append(Vector2i(col, lane))


## 蹦极没建出来（模组删了类型 / 场次关闭）时的兜底：僵尸直接落在目标格并开走
func _release_without_bungee(manager: BattleManager, carried: Zombie, cell: Vector2i) -> void:
	var map := manager.get_map()
	if map != null:
		var drop_x := map.get_cell_center(cell.x, cell.y).x - ZombieBungeeComponent.DROP_X_OFFSET
		carried.position = Vector2(drop_x, map.get_zombie_y(drop_x, cell.y))
	carried.set_cell(cell.y)
	carried.visible = true
	carried.set_motion_hold(false)
	carried.set_eat_blocked(false)
	if carried.shadow != null:
		carried.shadow.visible = true
	carried.play_walk(0.0)
#endregion
