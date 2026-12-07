class_name BattleManager
extends Node
## 一场战斗的管理器：**每进一次关 new 一个**（由 `battle_screen` 建、挂在它下面，退出即随场景销毁）。
##
## 它把「这一场战斗」的状态收在一处，表现层与模组只订阅事件、不自己存一份：
##   · 地图：接管宿主摆好的那张 `BattleMap`（一图一个场景），用本关场景数据
##     `activate()` 它 —— 几何 / 每格地形 / 昼夜 / 泳池 / 雾都归 `BattleMap` 一个脚本；
##     本类只问几何（`get_rows()` / `get_cell_at()` / `get_plant_anchor()`…）；
##     植物 / 僵尸挂在地图的 `Lawn` 下（坐标一律用原版 800x600 口径）；
##   · 战斗段：持有一份 `BattleFlow`（波次 / 倒计时 / 胜负），由宿主把器件接出去；
##   · 卡槽：持有一份 `SeedBank`（阳光 / 冷却 / 拿起），**每帧在这里推进冷却**；
##   · 实体：植物按格子、僵尸按行登记，死亡 / 移除后从表里摘掉。
##
## 关键事件（推荐订阅这些，而不是去读内部字段）：
##   `battle_started` / `phase_changed` / `wave_started` / `all_waves_spawned`
##   `sun_changed` / `plant_placed` / `plant_removed` / `zombie_spawned` / `zombie_died`
##   `battle_finished`（分出胜负）/ `battle_ended`（战利品动画播完、真正结束）
##
## 不做的事：关卡流程编排（`BattleLevel.run_flow()` + `timeline/`）、出怪表、
## 僵尸移动 / 攻击、HUD。「本关出哪些僵尸」归 `ZombieWaves`（允许种类写在关卡脚本），
## 「放哪一行」归 `ZombieSpawner`；本类只管 `spawn_zombie()` 建实体 / 入树 / 登记。
## 僵尸进屋调 `notify_house_reached()`；场上僵尸清光由本类自己判（最后一波发完 + 无存活僵尸）。
##
## 时序：`BattleFlow.advance()` 仍由 `BattleEventStartBattle` 每帧调（开战那一段的节奏归流程），
## 本类只推进卡槽冷却与管理实体；`phase_changed` 等信号从流程转发出去。

## 开战（战斗段第一次进入 BATTLE）
signal battle_started()
## 战斗段阶段变化（`BattleFlow.Phase`）
signal phase_changed(phase: int, previous: int)
## 发一波僵尸：wave 从 1 起，is_flag 表示这一波插旗
signal wave_started(wave: int, total: int, is_flag: bool)
## 最后一波已经发完（之后只等清场）
signal all_waves_spawned()
## 阳光余额变化
signal sun_changed(value: int)
## 一株植物种下
signal plant_placed(plant: Plant)
## 一株植物从场上消失（被吃掉 / 铲掉 / 关卡重置）
signal plant_removed(plant: Plant)
## 一只僵尸出场
signal zombie_spawned(zombie: Zombie)
## 一只僵尸倒下（倒地动画开始，实体可能还没释放）
signal zombie_died(zombie: Zombie)
## 僵尸主动请求掉战利品（原版 `DropLoot()`：掉头那一帧 / 魅惑雪人当场 / 倒地兜底）
signal zombie_loot_requested(zombie: Zombie, reason: StringName)
## 我是僵尸：吃掉一颗脑子（lane = 行号，total = 累计吃掉几颗）
signal brain_eaten(lane: int, total: int)
## 我是僵尸：玩家放下一只僵尸（关卡脚本用它收提示条）
signal izombie_zombie_placed(zombie: Zombie)
## 本场战斗分出胜负（只发一次；`won = false` 是僵尸进屋）
signal battle_finished(won: bool)
## 本场战斗真正结束（战利品动画播完、通关进度已写；只发一次）
##
## 宿主在这个事件的回调里决定进哪个**新场景**（颁奖屏 / 下一关 / 主菜单）；
## 同一拍也会转发总线 `battle.level_finished`（payload 就是这里的 `result`）。
signal battle_ended(result: Dictionary)
## 一行的小推车被触发（原版 `LawnMower::StartMower()`）
signal lawn_mower_triggered(lane: int)

## 草坪列数（几何口径归地图，原版 9 列：x = 40 + col * 80，第 9 列右沿 = 760）
const PLANT_COLUMNS := BattleMap.COLUMNS
## 咬咬碑（原版 `SEED_GRAVEBUSTER`）：只能种在墓碑上，是唯一能种在墓碑上的植物
const GRAVE_BUSTER_ID := &"pvz:grave_buster"
## 坚果愈合术（原版 `STORE_ITEM_FIRSTAID`）能修的三类：坚果 / 高坚果 / 南瓜头
## （`Board::CanPlantAt()` 的 `SEED_WALLNUT || SEED_TALLNUT` 分支 + `SEED_PUMPKINSHELL` 分支）
const FIRST_AID_PLANT_IDS: Array[StringName] = [
	&"pvz:wall_nut", &"pvz:tall_nut", &"pvz:pumpkin",
]
## 最后一波之后，墓碑里爬僵尸的延迟（原版 `mRiseFromGraveCounter = 210`）
const GRAVE_RISE_DELAY := 2.1
## 僵尸出生点相对棋盘右沿的偏移（原版 `mPosX = 780 + Rand(40)`，棋盘右沿 800）
const ZOMBIE_SPAWN_OFFSET_X := -20.0
## 一波内每只的入场随机错开（原版 `ZOMBIE_START_RANDOM_OFFSET` = 40）
const ZOMBIE_SPAWN_RANDOM_OFFSET := 40.0
## 撑杆跳的专属出生点（原版 `ZombieInitialize()` 的
## `mPosX = WIDE_BOARD_WIDTH + 70 + Rand(10)` = 870~879，比普通僵尸再远 90）
##
## 它跑得比谁都快，原版靠站位拉开起跳时机；相对上面的 780 基准多 90，随机只有 0~10。
const POLE_VAULTER_SPAWN_EXTRA := 90.0
const POLE_VAULTER_SPAWN_RANDOM := 10.0

## 本关定义（参数 + 流程）
var level: BattleLevel = null
## 本关场景设置（地形 / 昼夜 / 底图 / 地图）
var scene: BattleSceneSetting = null
## 周目（1 = 首周目）
var round_index: int = 1
## 战斗段执行器（波次 / 倒计时 / 胜负）
var flow: BattleFlow = null
## 出战卡槽的逻辑状态（阳光 / 冷却 / 拿起）
var seed_bank: SeedBank = null
## 本关地图（装配失败时为 null，只铺底图）
var map: BattleMap = null
## 实体父节点（地图的 `Lawn`；没有地图时退回本节点）
var battlefield: Node = null
## 注册表集合（建植物 / 僵尸走各自的工厂）
var registries: ModRegistries = null

## 场上的植物（只记本类创建的，移除后摘掉）
var _plants: Array[Plant] = []
## 场上的保龄坚果（坚果保龄球模式；飞出棋盘 / 爆炸后自己摘掉）
var _bowling_nuts: Array[BowlingNut] = []
## 我是僵尸：场上 / 已吃掉的脑子
var _brains: Array[IzombieBrain] = []
var _brains_eaten: int = 0
## 场上的僵尸
var _zombies: Array[Zombie] = []
## 格子占用：`lane * PLANT_COLUMNS + col` → 该格植物栈（下标 0 最底下；叠种往上加）
var _plant_cells: Dictionary = {}
## 场上的墓碑（格子 key → `GraveStone`；原版 `mGridItems` 里的 GRAVESTONE 那一支）
var _graves: Dictionary = {}
## 场上的梯子（格子 key → `Ladder`；原版 `mGridItems` 的 GRIDITEM_LADDER）
var _ladders: Dictionary = {}
## 最后一波发完后、墓碑里爬僵尸的倒计时（原版 `mRiseFromGraveCounter = 210`）
var _grave_rise_left := -1.0
## 墓碑僵尸算在哪一波（写进 `Zombie.from_wave`，供「本波还剩多少血」统计）
var _grave_rise_wave := 0
## 弹坑：格子 key → `{"left": 剩余秒数, "node": Sprite2D}`（末日菇留 180 秒，期间不能种）
var _craters: Dictionary = {}
## 本场累计出过的僵尸数（清场判定的门槛：从没出过怪就不算「打完」）
var _spawned_zombies: int = 0
## `battle_started` 是否已经发过
var _started_emitted := false
## `battle_finished` 是否已经发过（流程的 WIN / LOSE 只应结算一次）
var _finished_emitted := false
## `battle_ended` 是否已经发过（战利品动画只该收尾一次）
var _ended_emitted := false
## 是否已经收尾（退出关卡后不再推进卡槽 / 出怪 / 种植）
var _closing := false
## 出怪入场位置随机（原版 `Rand(ZOMBIE_START_RANDOM_OFFSET)`）
var _spawn_rng := RandomNumberGenerator.new()
## 僵王（`is_final_boss` 关才有；死亡演出由它自己的组件收尾）
var _boss: Zombie = null


#region 装配 / 生命周期
## 配好一场战斗：接管流程 / 卡槽 / 地图；失败返回 false（已打日志）
##
## 三个可选参数留给宿主注入已经装配好的那几件（宿主先建好再交接）；
## 传 null 时本类自己造：流程按 `level.flow_id` 建、卡槽按关卡卡组建、
## 地图按 `scene.map_scene` 实例化（一图一个场景）。
## 无论哪种来源，**地图都经由 `BattleMap.activate()` 激活**：底图 / 几何 / 每格地形 /
## 泳池 / 雾都在那一个脚本里，本类不重复算；装配后的引用都归这里，
## 宿主与表现层只通过本类取用。
func setup(level_def: BattleLevel, scene_setting: BattleSceneSetting,
		round: int = 1, regs: ModRegistries = null,
		flow_instance: BattleFlow = null, seed_bank_instance: SeedBank = null,
		map_instance: BattleMap = null) -> bool:
	if level_def == null:
		Log.error("BattleManager：关卡定义为空，无法建立战斗")
		return false
	level = level_def
	scene = scene_setting
	round_index = maxi(round, 1)
	registries = regs
	_plants.clear()
	_zombies.clear()
	_plant_cells.clear()
	_graves.clear()
	_ladders.clear()
	_brains.clear()
	_brains_eaten = 0
	_grave_rise_left = -1.0
	_grave_rise_wave = 0
	_craters.clear()
	_mowers.clear()
	_mowers_built = false
	_rake = null
	_rake_placed = false
	_mower_wave_by_lane.clear()
	_spawned_zombies = 0
	_boss = null
	_started_emitted = false
	_finished_emitted = false
	_ended_emitted = false
	_closing = false
	_spawn_rng.randomize()
	if flow_instance != null:
		flow = flow_instance
	else:
		flow = BattleFlows.create(registries, level.flow_id)
		if flow == null:
			Log.error("BattleManager：战斗流程取不到（%s）" % String(level.flow_id))
			return false
		level.configure_flow(flow, scene, round_index)
	_connect_flow()
	## 波长逻辑（提前发波）要问「本波还剩多少血」——原版 `Board::TotalZombiesHealthInWave()`
	flow.set_wave_health_provider(Callable(self, &"get_wave_health"))
	if seed_bank_instance != null:
		seed_bank = seed_bank_instance
		_connect_seed_bank()
	else:
		_create_seed_bank()
	if map_instance != null:
		_attach_map(map_instance)
	else:
		_create_map()
	## 小推车不在这里建：原版是「展示僵尸 → 选卡 → 铺草皮」演完之后才把车开进来，
	## 建早了会在预览 / 选卡期间露在视野左边（见 `_ensure_mowers()`）
	set_process(true)
	Log.info("战斗管理器：就绪（%s / 场景 %s / 地图 %d 行）"
		% [String(level.level_id), String(scene.id) if scene != null else "?", get_row_count()])
	return true


## 收尾：停止每帧推进（退出关卡 / 切场景前调；节点随后随场景释放）
func shutdown() -> void:
	set_process(false)
	_closing = true


## 战斗结束：宿主在**战利品动画播完、通关进度写完**之后调（原版 `CheckForGameEnd()` 那一拍）
##
## 只发一次：`battle_ended` 给宿主注册的回调决定进哪个新场景，同拍转发总线
## `battle.level_finished`（payload = `result`：`won` / `level` / `next_level` / `round` /
## `unlocked` / `coins` / `result`）。中途退出不调这里，结算不会发生。
func end_battle(result: Dictionary) -> void:
	if _ended_emitted:
		return
	_ended_emitted = true
	Log.info("战斗管理器：战斗结束（胜 %s / 下一关 %s）"
		% [str(result.get("won", false)), str(result.get("next_level", 0))])
	battle_ended.emit(result)
	CoreEvents.emit(CoreEvents.BATTLE_LEVEL_FINISHED, result)


## 每帧只推进卡槽冷却（战斗段倒计时归 `BattleEventStartBattle`）
func _process(delta: float) -> void:
	if _closing or delta <= 0.0:
		return
	if seed_bank != null:
		seed_bank.advance(delta)
	if _grave_rise_left > 0.0:
		_grave_rise_left -= delta
		if _grave_rise_left <= 0.0:
			_grave_rise_left = -1.0
			_spawn_zombies_from_graves()
	_advance_craters(delta)
#endregion


#region 取用
## 战斗段执行器（宿主 `get_battle_flow()` 转发这个）
func get_flow() -> BattleFlow:
	return flow


## 卡槽逻辑状态（卡槽栏每帧只读它）
func get_seed_bank() -> SeedBank:
	return seed_bank


## 本关地图；没有地图场景时为 null
func get_map() -> BattleMap:
	return map


## 有没有地图层（没有时宿主自己铺底图）
func has_map() -> bool:
	return map != null


## 实体父节点（植物 / 僵尸实际挂的地方）
func get_battlefield() -> Node:
	return battlefield if battlefield != null else self


## 本关 id（事件 payload 里的稳定标识；还没 setup 时为空）
func get_level_key() -> StringName:
	return level.level_id if level != null else &""


## 本场是不是夜晚（原版 `Board::StageIsNight()`）：影子贴图读它
func is_night_stage() -> bool:
	if map != null:
		return map.is_night()
	return scene != null and scene.is_night()


## 本关行数（地图优先，退回场景数据的逐行地形）
func get_row_count() -> int:
	if map != null:
		return map.rows
	if scene != null:
		return scene.get_rows()
	return 0


## 场上的植物（过滤掉已释放的节点）
func get_plants() -> Array[Plant]:
	var out: Array[Plant] = []
	for plant: Plant in _plants:
		if is_instance_valid(plant):
			out.append(plant)
	return out


## 场上的僵尸（过滤掉已释放的节点）
func get_zombies() -> Array[Zombie]:
	var out: Array[Zombie] = []
	for zombie: Zombie in _zombies:
		if is_instance_valid(zombie):
			out.append(zombie)
	return out


## 本场的小推车（按行索引，没配的行是 null）；首周目 1-1 只有中间一辆
var _mowers: Array[LawnMower] = []
## 车是否已经建过（惰性：关卡流程第一次调 `play_lawn_mower_intro()` 时才建）
var _mowers_built := false
## 是否买过泳池清洁车（`BattleScreen` 在建管理器时按当前用户档写入；
## 泳池行的推车据此换成 `PoolCleaner`，原版 `LawnMowerInitialize()` 同口径）
var pool_cleaner_owned := false
## 是否买过屋顶清洁车（原版 `STORE_ITEM_ROOF_CLEANER`）：**没买过时屋顶关一辆车都不摆**
## （原版 `Board::InitLawnMowers()` 对「屋顶 + 未购买」直接 return），买了才换成 `RoofCleaner`
var roof_cleaner_owned := false
## 是否买过坚果愈合术（`BattleScreen` 在建管理器时按当前用户档写入；原版同名的
## `mPurchases[STORE_ITEM_FIRSTAID]`，决定「裂开的坚果 / 高坚果 / 南瓜头还能再种一次」）
var wall_nut_first_aid_owned := false
## 各行推车触发时所在的波（原版 `mWaveRowGotLawnMowered`，出怪选行读它做丢车保护）
var _mower_wave_by_lane: Dictionary = {}
## 本场的钉耙（买过商店钉耙时每关摆一把；原版 `Board::PlaceRake()`）
var _rake: Rake = null
var _rake_placed := false

## 场上还活着的僵尸数
func get_living_zombie_count() -> int:
	var count := 0
	for zombie: Zombie in _zombies:
		if is_instance_valid(zombie) and zombie.is_alive():
			count += 1
	return count


## 某一波（1 起）现在还剩多少血（原版 `Board::TotalZombiesHealthInWave()`）
##
## 口径：本体 + 头盔 + 护盾 ×0.2（原版对铁网门这类护盾打折）+ 飞行血（本作还没接飞行血，
## 恒为 0）；排除已倒地 / 已死、蹦极（空降的掉下来就算「不在这一波里」）与伴舞小鬼这类
## 「跟着别人出来的」（原版按 `mRelatedZombieID` 排除，本作还没有附属关系）。
## `BattleFlow` 每 tick 拿它判「清得快就提前发下一波」。
func get_wave_health(wave_number: int) -> int:
	if wave_number <= 0:
		return 0
	var total := 0
	for zombie: Zombie in _zombies:
		if not is_instance_valid(zombie):
			continue
		if zombie.from_wave != wave_number or not zombie.is_alive():
			continue
		if zombie.id == &"pvz:bungee":
			continue
		total += zombie.get_health() + zombie.get_helmet_health() \
			+ int(float(zombie.get_shield_health()) * 0.2)
	return total


## 某一格最上面的植物（没有返回 null）
##
## 玉米加农炮占两格（`get_column_span() = 2`），只在左半格登记，所以右半格要回查
## 「有没有一株的跨度盖住这一格」，否则右半格会被当成空格。
func get_plant_at(lane: int, col: int) -> Plant:
	var stack: Array = _plant_cells.get(cell_key(lane, col), [])
	for index in range(stack.size() - 1, -1, -1):
		var plant := stack[index] as Plant
		if plant != null and is_instance_valid(plant):
			return plant
	return get_plant_spanning(lane, col)


## 跨度盖住这一格的植物（只有占两格的玉米加农炮会命中；其它植物跨度为 1，不会走到这里）
func get_plant_spanning(lane: int, col: int) -> Plant:
	for plant: Plant in _plants:
		if plant == null or not is_instance_valid(plant) or plant.lane != lane:
			continue
		if plant.definition == null:
			continue
		var span := plant.definition.get_column_span()
		if span > 1 and col >= plant.col and col < plant.col + span:
			return plant
	return null


## 某一格的全部植物（从下往上；空数组 = 没有）
func get_plants_at(lane: int, col: int) -> Array[Plant]:
	var out: Array[Plant] = []
	var stack: Array = _plant_cells.get(cell_key(lane, col), [])
	for item: Variant in stack:
		var plant := item as Plant
		if plant != null and is_instance_valid(plant):
			out.append(plant)
	return out


#region 梯子
## 这一格有没有已经架好的梯子（梯子僵尸放梯前的「该格无梯」判断也走这里）
func has_ladder_at(lane: int, col: int) -> bool:
	var ladder := _ladders.get(cell_key(lane, col)) as Ladder
	return ladder != null and is_instance_valid(ladder)


## 在格子上架一把梯子（原版 `Board::AddALadder()`）：已经有就返回原来那把
##
## 梯子挂在战场层、只做贴图；爬梯判定由 `ZombieClimbComponent` 读 `has_ladder_at()`。
func add_ladder(lane: int, col: int) -> Ladder:
	var key := cell_key(lane, col)
	var existing := _ladders.get(key) as Ladder
	if existing != null and is_instance_valid(existing):
		return existing
	var at := Vector2(float(col) * 80.0, float(lane) * 100.0 + BattleMap.LAWN_YMIN)
	if map != null:
		at = map.grid_to_pixel(col, lane)
	var ladder := Ladder.new()
	ladder.name = "Ladder_%d_%d" % [lane, col]
	ladder.setup(lane, col, at)
	get_battlefield().add_child(ladder)
	_ladders[key] = ladder
	return ladder
#endregion


#region 蹦极僵尸
## 蹦极选目标格（原版 `Zombie::PickBungeeZombieTarget()`）：
## 有植物的格权重 10000、空格 1；墓碑 / 已解除土地 / 咬咬碑 / 玉米加农炮不选；
## 别的蹦极已经盯上的格不重复选。没格可选返回 `(-1, -1)`。
##
## [param excluded] 调用方额外排除的格（一般不用）。
func pick_bungee_target(excluded: Array = []) -> Vector2i:
	var taken: Dictionary = {}
	for zombie in _zombies:
		if zombie == null or not is_instance_valid(zombie) or not zombie.is_alive():
			continue
		if zombie.bungee != null and zombie.bungee.has_target():
			taken[zombie.bungee.target_cell] = true
	var cells: Array[Vector2i] = []
	var weights: Array[int] = []
	var total := 0
	for lane in get_row_count():
		if map != null and not map.can_use_row(lane):
			continue
		for col in PLANT_COLUMNS:
			var cell := Vector2i(col, lane)
			if taken.has(cell) or excluded.has(cell):
				continue
			if get_grave_at(lane, col) != null:
				continue
			var weight := 1
			var plant := get_plant_at(lane, col)
			if plant != null:
				if plant.definition != null and (plant.definition.id == GRAVE_BUSTER_ID
						or plant.definition.id == &"pvz:cob_cannon"):
					continue
				weight = 10000
			cells.append(cell)
			weights.append(weight)
			total += weight
	if cells.is_empty() or total <= 0:
		return Vector2i(-1, -1)
	var roll := randi() % total
	for index in cells.size():
		roll -= weights[index]
		if roll < 0:
			return cells[index]
	return cells[cells.size() - 1]


## 蹦极把一格最上面的植物抓走（原版 `BungeeStealTarget()` + `BungeeLiftTarget()`）：
## 植物按 `bungee` 死因直接移除，花盆 / 莲叶垫底那一层留下。
func steal_plant_at(lane: int, col: int) -> Plant:
	var plant := get_plant_at(lane, col)
	if plant == null:
		return null
	plant.set_death_cause(&"bungee")
	plant.die()
	Log.info("战斗管理器：蹦极抓走 (%d, %d) 的 %s" % [lane, col, String(plant.id)])
	return plant
#endregion


#region 投石车僵尸
## 投石车选目标（原版 `Zombie::FindCatapultTarget()`）：
## 同行、目标植物整株在车头左侧至少 100 px、能吃、不是地刺 / 缠绕水草 / 载体（莲叶 / 花盆），
## 取**最靠左**那一列最上面的植物。没有返回 null。
func find_catapult_target(lane: int, zombie_x: float) -> Plant:
	var best: Plant = null
	for plant: Plant in get_plants():
		if plant == null or not plant.is_alive():
			continue
		if plant.lane != lane or not plant.can_be_eaten() or plant.is_carrier():
			continue
		if zombie_x < plant.position.x + 100.0:
			continue
		if best == null or plant.col < best.col:
			best = plant
	if best == null:
		return null
	return get_plant_at(lane, best.col)


## 投石车打一发篮球（原版 `Zombie::ZombieCatapultFire()`）：
## 出膛点 = 僵尸 + `(113, -44)`；按目标植物中心反解抛物线（屋顶要带坡度补偿）；
## 篮球归子弹层（`pvz:basketball`，75 伤害、`hits_plants`），撞到植物就收场。
func catapult_fire(zombie: Zombie, target: Plant) -> Bullet:
	if zombie == null or target == null or not zombie.is_alive() or not target.is_alive():
		return null
	var bullet := BulletRegistry.create(registries, &"pvz:basketball",
			Entity.Faction.ZOMBIE, zombie)
	if bullet == null:
		Log.warn("投石车：篮球建不出来")
		return null
	bullet.set_cell(zombie.lane)
	get_battlefield().add_child(bullet)
	var muzzle := zombie.position + Vector2(113.0, -44.0)
	var ground_delta := Callable()
	if map != null:
		var origin_ground := map.get_zombie_y(muzzle.x, zombie.lane)
		ground_delta = func(x: float) -> float:
			return map.get_zombie_y(x, zombie.lane) - origin_ground
	bullet.launch_lobbed(muzzle, target.get_collision_rect(), ground_delta)
	return bullet
#endregion


## 某一格能不能种：弹坑（末日菇留下的）期间不能种
func is_crater_at(lane: int, col: int) -> bool:
	return _craters.has(cell_key(lane, col))


## 记一个弹坑（末日菇 `mGridItemCounter = 18000`）：同一格重复覆盖计时
##
## 弹坑只挡种植，不挡僵尸；画面用 `crater.png`（水面用 `crater_water_night.png`），
## 最后 5 秒淡出（原版 `crater_fading.png` 的收尾）。
func add_crater(lane: int, col: int, seconds: float) -> void:
	if lane < 0 or col < 0:
		return
	var key := cell_key(lane, col)
	var entry: Variant = _craters.get(key, null)
	if entry is Dictionary:
		(entry as Dictionary)["left"] = seconds
		return
	var sprite := Sprite2D.new()
	sprite.name = "Crater"
	var path := "res://pak/images/crater.png"
	if map != null and map.is_pool_row(lane):
		path = "res://pak/images/crater_water_night.png"
	var texture := AssetRegistry.get_texture(path)
	if texture != null:
		sprite.texture = texture
	if map != null:
		sprite.position = map.get_plant_anchor(col, lane)
	sprite.z_index = lane * 50 + 5
	get_battlefield().add_child(sprite)
	_craters[key] = {"left": seconds, "node": sprite}


## 弹坑计时：到点删节点
func _advance_craters(delta: float) -> void:
	if _craters.is_empty():
		return
	var expired: Array[int] = []
	for key: Variant in _craters.keys():
		var entry: Dictionary = _craters[key]
		entry["left"] = float(entry.get("left", 0.0)) - delta
		var sprite := entry.get("node") as Sprite2D
		if sprite != null and is_instance_valid(sprite):
			var left := float(entry["left"])
			sprite.modulate.a = clampf(left / 5.0, 0.0, 1.0)
		if float(entry["left"]) <= 0.0:
			expired.append(int(key))
	for key: int in expired:
		var entry: Dictionary = _craters[key]
		var sprite := entry.get("node") as Sprite2D
		if sprite != null and is_instance_valid(sprite):
			sprite.queue_free()
		_craters.erase(key)


## 格子 key（暴露给外部做同口径索引）
static func cell_key(lane: int, col: int) -> int:
	return lane * PLANT_COLUMNS + col
#endregion


#region 阳光
## 加 / 减阳光（阳光系统捡到阳光时调；负数就是扣）
func add_sun(amount: int) -> void:
	if seed_bank != null:
		seed_bank.add_sun(amount)


## 阳光被点走、正在飞向卡槽：先记进「在途」，此刻就能拿卡（原版 `CountSunBeingCollected()`）
func add_pending_sun(amount: int) -> void:
	if seed_bank != null:
		seed_bank.add_pending_sun(amount)


## 阳光飞到卡槽：在途转余额，并让刚够买的卡闪一下（原版 `ScoreCoin()` → `FlashIfReady()`）
func collect_sun(amount: int) -> void:
	if seed_bank != null:
		seed_bank.collect_sun(amount)
#endregion


#region 植物
## 本关是不是坚果保龄球（点击草坪 = 发射坚果，不是种植）
func is_bowling_level() -> bool:
	return level != null and level.is_bowling


## 本关是不是打僵尸（空手点击草坪 = 挥锤；锤子光标与挥击演出在 `battle_screen`）
func is_whack_level() -> bool:
	return level != null and level.is_whack_a_zombie


## 本关是不是我是僵尸（点击草坪 = 放僵尸；卡槽里是僵尸卡）
func is_izombie_level() -> bool:
	return level != null and level.is_izombie


## 植物区占几列（我是僵尸的「红线」；僵尸只能放右侧）
func get_izombie_plant_columns() -> int:
	if level == null:
		return 0
	return clampi(level.izombie_plant_columns, 1, PLANT_COLUMNS - 1)


## 坚果保龄球：这一点能不能发射（空串 = 能；否则是给玩家看的原因）
##
## 原版 `Board::CanPlantAt()` 在 `IsWallnutBowlingLevel()` 下只判两件事：
## 行能走、列不超过 `BOWLING_LINE_COL`（第 3 列，红线位置）。
const BOWLING_MAX_COL := 2


func get_bowling_launch_reject_reason(card_index: int, lane: int, col: int) -> String:
	if _closing:
		return "战斗已经结束"
	if not is_bowling_level():
		return "本关不是坚果保龄球"
	## 开战之前（1-5 的铲子教学）只能拿铲子：原版保龄球关这一拍还不收发射
	if flow != null and not flow.is_running():
		return "还没开战"
	if seed_bank == null:
		return "卡槽不可用"
	var reason := seed_bank.get_reject_reason(card_index)
	if not reason.is_empty():
		return reason
	if lane < 0 or lane >= get_row_count():
		return "这里不能发射（行号越界）"
	if map != null and not map.can_use_row(lane):
		return "这一行还没铺草皮"
	if col < 0:
		return "这里不能发射（列号越界）"
	if col > BOWLING_MAX_COL:
		return "只能在前三列发射"
	var card := seed_bank.get_card(card_index)
	if card == null:
		return "卡片数据缺失"
	if PlantRegistry.find(registries, card.plant_id) == null:
		return "这张卡没有对应的坚果"
	return ""


## 坚果保龄球：在 [param lane] 行、[param col] 列放出一颗保龄坚果
##
## 返回场上的坚果实体（已入树、卡已消耗）；发射被拒返回 null。
func launch_bowling(card_index: int, lane: int, col: int) -> BowlingNut:
	var reason := get_bowling_launch_reject_reason(card_index, lane, col)
	if not reason.is_empty():
		Log.warn("战斗管理器：发射保龄坚果被拒（%d, %d）：%s" % [lane, col, reason])
		return null
	var card := seed_bank.get_card(card_index)
	if card == null or map == null:
		return null
	var nut := BowlingNut.new()
	nut.name = "BowlingNut"
	nut.position = map.get_plant_anchor(col, lane)
	nut.z_index = lane * 50 + 35
	get_battlefield().add_child(nut)
	if not nut.setup(self, card.plant_id, lane):
		nut.queue_free()
		return null
	if not seed_bank.try_use(card_index):
		nut.queue_free()
		return null
	_bowling_nuts.append(nut)
	nut.finished.connect(_on_bowling_nut_finished)
	CoreEvents.emit(CoreEvents.CARD_USED, {
		"index": card_index,
		"card_id": card.id,
		"sun_cost": card.sun_cost,
	})
	return nut


## 场上的保龄坚果（测试 / 关卡脚本读）
func get_bowling_nuts() -> Array[BowlingNut]:
	return _bowling_nuts


func _on_bowling_nut_finished(nut: BowlingNut) -> void:
	_bowling_nuts.erase(nut)


#region 我是僵尸
## 摆一颗脑子到某一行（原版 `Challenge::IZombieInitLevel()` 的 `AddGridItem`）
func spawn_brain(lane: int) -> IzombieBrain:
	if map == null or lane < 0 or lane >= get_row_count():
		return null
	var brain := IzombieBrain.new()
	brain.name = "IzombieBrain_%d" % lane
	var anchor := map.get_plant_anchor(0, lane)
	brain.setup(lane, anchor + Vector2(-40.0, 40.0))
	brain.eaten.connect(_on_brain_eaten)
	get_battlefield().add_child(brain)
	_brains.append(brain)
	return brain


## 某一行还活着的脑子（僵尸啃食 / 胜负判定用）
func get_brain_at(lane: int) -> IzombieBrain:
	for brain: IzombieBrain in _brains:
		if brain != null and is_instance_valid(brain) and brain.is_alive() and brain.lane == lane:
			return brain
	return null


## 场上活着的脑子数 / 已经吃掉的脑子数（HUD 进度）
func get_brain_count() -> int:
	var count := 0
	for brain: IzombieBrain in _brains:
		if brain != null and is_instance_valid(brain) and brain.is_alive():
			count += 1
	return count


func get_brains_eaten() -> int:
	return _brains_eaten


func _on_brain_eaten(lane: int) -> void:
	_brains_eaten += 1
	Log.info("我是僵尸：第 %d 行的脑子被吃掉（%d/%d）"
		% [lane, _brains_eaten, get_row_count()])
	brain_eaten.emit(lane, _brains_eaten)


## 清掉所有脑子（换轮 / 退出）
func clear_brains() -> void:
	for brain: IzombieBrain in _brains:
		if brain != null and is_instance_valid(brain):
			brain.queue_free()
	_brains.clear()


## 我是僵尸：这一点能不能放这张僵尸卡（空串 = 能）
##
## 原版 `Challenge::CanPlantAt()` 的我是僵尸分支：
##   · 蹦极只能投到植物区（`col < aColumns`），用来偷植物；
##   · 其余僵尸只能放在红线右侧（`col >= aColumns`），可以叠在别的僵尸身上。
func get_izombie_place_reject_reason(card_index: int, lane: int, col: int) -> String:
	if _closing:
		return "战斗已经结束"
	if seed_bank == null:
		return "卡槽不可用"
	var reason := seed_bank.get_reject_reason(card_index)
	if not reason.is_empty():
		return reason
	if lane < 0 or lane >= get_row_count():
		return "这里不能放（行号越界）"
	if map != null and not map.can_use_row(lane):
		return "这一行还没铺草皮"
	if col < 0 or col >= PLANT_COLUMNS:
		return "这里不能放（列号越界）"
	var card := seed_bank.get_card(card_index)
	if card == null or not card.is_zombie():
		return "这张卡不是僵尸"
	var def := ZombieRegistry.find(registries, card.zombie_id)
	if def == null:
		return "这张卡没有对应的僵尸"
	var limit := get_izombie_plant_columns()
	if def.is_bungee():
		if col >= limit:
			return "蹦极僵尸只能投到植物那边"
	else:
		if col < limit:
			return "僵尸只能放在红线右边"
	return ""


## 我是僵尸：放一只僵尸（成功返回实体，已扣阳光 / 进冷却）
func place_izombie(card_index: int, lane: int, col: int) -> Zombie:
	var reason := get_izombie_place_reject_reason(card_index, lane, col)
	if not reason.is_empty():
		Log.warn("战斗管理器：放僵尸被拒（%d, %d）：%s" % [lane, col, reason])
		return null
	var card := seed_bank.get_card(card_index)
	if card == null or map == null:
		return null
	var def := ZombieRegistry.find(registries, card.zombie_id)
	if def == null:
		return null
	var anchor := map.get_plant_anchor(col, lane)
	## 原版 `mPosX = GridToPixelX(theGridX) - 30`（蹦极不挪，直接落在目标列）
	var x := anchor.x - 30.0 if not def.is_bungee() else anchor.x
	var zombie := spawn_summoned_zombie(card.zombie_id, lane, Vector2(x, 0.0), 0)
	if zombie == null:
		return null
	if def.is_bungee():
		zombie.set_izombie_bungee_target(Vector2i(col, lane))
	if not seed_bank.try_use(card_index):
		zombie.queue_free()
		return null
	CoreEvents.emit(CoreEvents.CARD_USED, {
		"index": card_index,
		"card_id": card.id,
		"sun_cost": card.sun_cost,
	})
	izombie_zombie_placed.emit(zombie)
	return zombie


## 我是僵尸换轮：清掉残余僵尸 / 植物 / 脑子（原版 `PuzzleNextStageClear()`）
##
## 不算击杀、不掉战利品；阳光由宿主自己收（场上的太阳是宿主层）。
func clear_izombie_field() -> void:
	var plants := get_plants()
	var zombies := get_zombies()
	for plant: Plant in plants:
		if plant != null and is_instance_valid(plant):
			plant.set_death_cause(&"izombie_clear")
			plant.die()
	for zombie: Zombie in zombies:
		if zombie != null and is_instance_valid(zombie) and zombie.is_alive():
			zombie.set_death_cause(&"izombie_clear")
			zombie.die()
	clear_brains()
	_brains_eaten = 0
	Log.info("我是僵尸：换轮清场（植物 %d 株 / 僵尸 %d 只）" % [plants.size(), zombies.size()])


## 僵尸咬向日葵时掉阳光（原版 `Challenge::IZombiePlantDropRemainingSun()` 的每 40 血一档）
##
## 由 `ZombieEatComponent` 调；位置 / 面值口径同植物产阳光（60x60 框左上角 → 根节点中心）。
func drop_izombie_plant_sun(plant: Plant, count: int = 1) -> void:
	if plant == null or not is_instance_valid(plant):
		return
	for index in maxi(count, 1):
		CoreEvents.emit(CoreEvents.BATTLE_SUN_SPAWN_REQUESTED, {
			"position": plant.position + Vector2(5.0 * index, 0.0) + Sun.CENTER_OFFSET,
			"value": Sun.DEFAULT_VALUE,
			"scale": 1.0,
			"plant": plant,
		})


## 向日葵被吃死时掉剩余阳光（原版 `Die()` 里的 `IZombiePlantDropRemainingSun()`：
## `health/40 + 1`，啃到死时 health ≤ 0，整数除法得 1）
func _on_izombie_plant_died(plant: Plant) -> void:
	if plant == null or not is_instance_valid(plant):
		return
	if plant.id != &"pvz:sunflower":
		return
	## 换轮清场不算「被吃死」，不掉阳光
	if plant.death_cause == &"izombie_clear":
		return
	drop_izombie_plant_sun(plant, 1)
#endregion


## 这一格是不是「坚果愈合术」的对象：买过 + 同种坚果（坚果 / 高坚果 / 南瓜头）+ 已裂到 2/3 以下
##
## 原版 `Board::CanPlantAt()`：先看 `mPurchases[STORE_ITEM_FIRSTAID]`，再要求
## `mPlantHealth < mPlantMaxHealth * 2 / 3` 且同种（南瓜头另一条分支，口径相同）。
## 整数除法与 `PlantNutComponent._crack_stage()` 一致（4000 血 → 2666 才够第一道裂纹）。
func is_first_aid_target(plant: Plant, plant_id: StringName) -> bool:
	if not wall_nut_first_aid_owned or plant == null or not is_instance_valid(plant):
		return false
	if not plant.is_alive() or not FIRST_AID_PLANT_IDS.has(plant_id):
		return false
	if plant.id != plant_id:
		return false
	if plant.get_max_health() <= 0:
		return false
	@warning_ignore("integer_division")
	var threshold := plant.get_max_health() * 2 / 3
	return plant.get_health() < threshold


## 这一格现在能不能种这张卡：空串 = 能种，否则是给玩家看的原因
func get_place_reject_reason(card_index: int, lane: int, col: int) -> String:
	if _closing:
		return "战斗已经结束"
	if seed_bank == null:
		return "卡槽不可用"
	var reason := seed_bank.get_reject_reason(card_index)
	if not reason.is_empty():
		return reason
	if lane < 0 or lane >= get_row_count():
		return "这里不能种（行号越界）"
	## 本关没铺草皮的行不能种（原版 1-1 首周目只有中间一行，见 `BattleMap.set_playable_rows()`）
	if map != null and not map.can_use_row(lane):
		return "这一行还没铺草皮"
	if col < 0 or col >= PLANT_COLUMNS:
		return "这里不能种（列号越界）"
	if is_crater_at(lane, col):
		return "这里有一个弹坑"
	var card := seed_bank.get_card(card_index)
	if card == null:
		return "卡片数据缺失"
	var def := PlantRegistry.find(registries, card.plant_id)
	if def == null:
		return "这张卡没有对应的植物"
	## 关卡自己的格子限种（观星：星星轮廓点上只收星星果 / 南瓜头）：
	## 系统规则（越界 / 弹坑 / 已占 / 墓碑…）照旧在下面判，关卡只加「这一关特有」的那几条
	if level != null:
		var level_reason := level.get_cell_plant_reject_reason(def, lane, col)
		if not level_reason.is_empty():
			return level_reason
	## 玉米加农炮占两格（原版 `mWidth = 140`）：右邻格也必须空着、不是弹坑 / 墓碑 / 已占
	var span := def.get_column_span()
	if span > 1:
		if col + span > PLANT_COLUMNS:
			return "玉米加农炮要占两格，右边没有地方了"
		for offset in range(1, span):
			var next_col := col + offset
			if is_crater_at(lane, next_col):
				return "玉米加农炮要占两格，右边有弹坑"
			if get_plant_at(lane, next_col) != null:
				return "玉米加农炮要占两格，右边已经有植物"
			if get_grave_at(lane, next_col) != null:
				return "玉米加农炮要占两格，右边有墓碑"
	var top := get_plant_at(lane, col)
	if top != null:
		## 占两格的植物（玉米加农炮）右半格：不能再来一株
		if top.definition != null and top.definition.get_column_span() > 1 and top.col != col:
			return "玉米加农炮占着两格，这一格不能再种"
	if top != null:
		## 咖啡豆可以放在任何植物头上（包括莲叶）；莲叶之上可以再放一株；
		## 其余情况格子已经占了（莲叶本身不能再叠一株莲叶）。
		if def.behavior == PlantDef.BEHAVIOR_WAKE:
			return ""
		## 南瓜头罩在已有植物上（原版 `CanPlantAt(SEED_PUMPKINSHELL)`）：南瓜头不能再套南瓜头
		if def.behavior == PlantDef.BEHAVIOR_PUMPKIN and top.definition != null \
				and top.definition.behavior != PlantDef.BEHAVIOR_PUMPKIN:
			return ""
		## 坚果愈合术：裂开的同种坚果 / 高坚果 / 南瓜头可以再种一次；旧株退场、新株满血顶上
		if is_first_aid_target(top, def.id):
			return ""
		## 花盆是载体，但一格只垫一个（原版 `CanPlantAt(SEED_FLOWERPOT)` 的
		## `aNormalPlant || aUnderPlant || aPumpkinPlant` 一并拒绝）
		if def.id == Plant.FLOWER_POT_ID:
			return "这一格已经有植物了"
		## 水生植物不能种在花盆 / 莲叶这些载体上：花盆在陆地会把它托在干地上，
		## 莲叶本来就占着水面（原版 `CanPlantAt()` 的 `IsAquaticPlant()` 检查在水池分支之前）
		if def.is_aquatic():
			return "水生植物只能种在水里"
		if top.is_carrier() and def.behavior != PlantDef.BEHAVIOR_LILY_PAD:
			return ""
		return "这一格已经有植物了"
	## 墓碑（原版 `Board::CanPlantAt()` 的 SEED_GRAVEBUSTER 分支）：咬咬碑只能种在墓碑上；
	## 反过来，墓碑这一格也只有咬咬碑能种
	var grave := get_grave_at(lane, col)
	if def.id == GRAVE_BUSTER_ID:
		if grave == null:
			return "咬咬碑只能种在墓碑上"
	elif grave != null:
		return "这一格有墓碑，只有咬咬碑能种"
	if map != null:
		var in_pool := map.is_pool_row(lane)
		if in_pool and not def.is_aquatic():
			return "水面只能种水生植物"
		if not in_pool and def.is_aquatic():
			return "水生植物只能种在水里"
		## 屋顶（原版 `Board::CanPlantAt()` 的 `StageHasRoof() && !aHasFlowerPot`）：
		## 花盆自己可以种在裸屋顶上，其它植物必须先有花盆垫底。
		if map.needs_flower_pot() and def.id != Plant.FLOWER_POT_ID:
			return "屋顶上要先放花盆"
	return ""


## 关卡自定义限种要弹给玩家的那句话（原版 `Board::MouseDownWithPlant()` → `DisplayAdvice`）
##
## 只有**关卡自己**拒种时才返回文字：系统原因（这一格已经有植物 / 有墓碑 / 阳光不够…）
## 原版也不弹字幕，所以这里只转问 [method BattleLevel.get_cell_plant_reject_reason]。
## 空串 = 不用弹。
func get_place_advice(card_index: int, lane: int, col: int) -> String:
	if level == null or seed_bank == null or lane < 0 or col < 0:
		return ""
	var card := seed_bank.get_card(card_index)
	if card == null:
		return ""
	var def := PlantRegistry.find(registries, card.plant_id)
	if def == null:
		return ""
	return level.get_cell_plant_reject_reason(def, lane, col)


## 种下一张卡：成功返回植物实体（已入树、已扣阳光、已进冷却），失败返回 null
##
## 落位：`BattleMap.get_plant_anchor()`（原版格子左上，与目标格子幽灵同一个点）；
## 没有地图时保持原点。
func place_plant(card_index: int, lane: int, col: int) -> Plant:
	var reason := get_place_reject_reason(card_index, lane, col)
	if not reason.is_empty():
		Log.warn("战斗管理器：种植物被拒（%d, %d）：%s" % [lane, col, reason])
		return null
	var card := seed_bank.get_card(card_index)
	if card == null:
		return null
	## 可取消 + 可改值：模组据此做「禁种区 / 额外费用 / 换成别的植物」
	var placing := CoreEvents.emit(CoreEvents.BATTLE_PLANT_PLACING, {
		"card_index": card_index,
		"lane": lane,
		"col": col,
		"plant_id": card.plant_id,
		"sun_cost": card.sun_cost,
		"cancelled": false,
	})
	if CoreEvents.is_cancelled(placing):
		Log.info("战斗管理器：种植物被模组取消（%d, %d / %s）"
			% [lane, col, String(card.plant_id)])
		return null
	## 监听可以换植物 / 改费用：换出来的 id 必须先登记，改出来的费用按实际值扣
	var target_plant_id: StringName = StringName(placing.get("plant_id", card.plant_id))
	var sun_cost := int(placing.get("sun_cost", card.sun_cost))
	## 模仿者：卡面带的是被模仿的植物，**种下去的却是模仿者本体**（原版 `mSeedType =
	## SEED_IMITATER` + `mImitaterType`）；约 3 秒后本体播 `explode` 才原地变身成目标
	var body_id := &"pvz:imitater" if card.is_imitater_copy else target_plant_id
	var plant := PlantRegistry.create_plant(registries, body_id)
	if plant == null:
		return null
	if card.is_imitater_copy:
		plant.set_imitater_target(card.imitater_target)
	plant.set_shadow_night(is_night_stage())
	plant.set_stage_night(is_night_stage())
	if not seed_bank.try_use(card_index, sun_cost):
		plant.free()
		return null
	## 坚果愈合术：旧坚果先退场，新株占同一格（原版 `Board::AddPlant()` 先 `Die()` 旧的、
	## 再 `AddPlant()` 建一株满血的；拆下来的旧株不掉战利品、不算「铲掉」）
	var aid_target := get_plant_at(lane, col)
	if is_first_aid_target(aid_target, target_plant_id):
		var repaired_health := aid_target.get_health()
		aid_target.set_death_cause(&"first_aid")
		aid_target.die()
		Log.info("战斗管理器：坚果愈合术修复 (%d, %d) 的 %s（旧株剩 %d 血退场）"
			% [lane, col, String(target_plant_id), repaired_health])
	plant.stack_level = get_plants_at(lane, col).size()
	plant.set_cell(lane, col)
	if map != null:
		plant.position = map.get_plant_anchor(col, lane)
	get_battlefield().add_child(plant)
	_plants.append(plant)
	_register_plant(plant, lane, col)
	plant.removed.connect(_on_plant_removed.bind(plant))
	plant_placed.emit(plant)
	CoreEvents.emit(CoreEvents.BATTLE_PLANT_PLACED, {
		"plant": plant,
		"card_index": card_index,
		"lane": lane,
		"col": col,
		"plant_id": plant.id,
		"imitater_target": plant.imitater_target,
	})
	CoreEvents.emit(CoreEvents.CARD_USED, {
		"index": card_index,
		"card_id": card.id,
		"sun_cost": sun_cost,
	})
	_play_planting_effect(plant, lane, col)
	return plant


## 模仿者变身（原版 `Plant::ImitaterMorph()`）：收掉本体，在同一格同一层建被模仿的植物
##
## 只在 `PlantImitaterComponent` 播完 `anim_explode` 时走这条（事件
## `battle.plant_morph_requested`）。口径：
##   · 先 `Die()` 本体再 `AddPlant()`（原版同序），所以本体不进「被铲」计数、也不掉战利品；
##   · 位置 / 叠种层数 / 夜影跟本体一致（莲叶上的模仿者变身后还在莲叶上）；
##   · 新株挂洗淡（原版 `FILTERVARIATION_WASHED_OUT`；迷糊菇 / 窝瓜 / 土豆雷 / 大蒜 / 莲叶
##     走 `LESS_WASHED_OUT`，见 `Plant.IMITATER_LESS_WASHED_IDS`）。
##
## 成功返回新株；本体已经不在 / 目标没登记返回 null（已打日志）。
func morph_plant(plant: Plant, target_id: StringName) -> Plant:
	if plant == null or not is_instance_valid(plant) or not plant.is_alive():
		return null
	if PlantRegistry.find(registries, target_id) == null:
		Log.error("战斗管理器：模仿者要变的 %s 没登记，变身被跳过" % String(target_id))
		return null
	var lane := plant.lane
	var col := plant.col
	var stack := plant.stack_level
	var at := plant.position
	## 原版 `ImitaterMorph()` 先 `Die()` 本体：同步腾空格子（`removed` → `_on_plant_removed`）
	## 节点要到帧末才 `queue_free()`，先藏起来，免得和新株同帧叠着画出一只茄子
	plant.hide()
	plant.set_death_cause(&"morph")
	plant.die()
	var spawned := PlantRegistry.create_plant(registries, target_id)
	if spawned == null:
		return null
	spawned.set_imitater_copy(true, target_id in Plant.IMITATER_LESS_WASHED_IDS)
	spawned.set_shadow_night(is_night_stage())
	spawned.set_stage_night(is_night_stage())
	spawned.stack_level = stack
	spawned.set_cell(lane, col)
	spawned.position = at
	get_battlefield().add_child(spawned)
	_plants.append(spawned)
	_register_plant(spawned, lane, col)
	spawned.removed.connect(_on_plant_removed.bind(spawned))
	## 我是僵尸的纸板植物：模仿者在这一关不该出现，但保持与本关其它植物同一套收场
	if is_izombie_level():
		spawned.set_izombie_paper(true)
		spawned.died.connect(_on_izombie_plant_died.bind(spawned))
	plant_placed.emit(spawned)
	CoreEvents.emit(CoreEvents.BATTLE_PLANT_PLACED, {
		"plant": spawned,
		"card_index": -1,
		"lane": lane,
		"col": col,
		"plant_id": target_id,
		"imitater_target": target_id,
		"morphed_from": &"pvz:imitater",
	})
	Log.info("战斗管理器：模仿者变身 (%d, %d) → %s" % [lane, col, String(target_id)])
	return spawned


## 关卡直接摆一株植物（原版 `Board::NewPlant()` 的开场摆位）：
## 不经过卡槽、不扣阳光、不进冷却，也不出种植特效 —— 1-5 铲子教学那 3 株豌豆射手用它。
##
## 成功返回植物实体（已入树、已占格），失败返回 null（已打日志）。
func spawn_plant_at(plant_id: StringName, lane: int, col: int) -> Plant:
	if _closing:
		return null
	if lane < 0 or lane >= get_row_count():
		Log.warn("战斗管理器：摆植物行号越界（%d）" % lane)
		return null
	if col < 0 or col >= PLANT_COLUMNS:
		Log.warn("战斗管理器：摆植物列号越界（%d）" % col)
		return null
	if map != null and not map.can_use_row(lane):
		Log.warn("战斗管理器：第 %d 行还没铺草皮，摆植物被跳过" % lane)
		return null
	if get_plant_at(lane, col) != null:
		Log.warn("战斗管理器：(%d, %d) 已有植物，摆植物被跳过" % [lane, col])
		return null
	var plant := PlantRegistry.create_plant(registries, plant_id)
	if plant == null:
		return null
	plant.set_shadow_night(is_night_stage())
	plant.set_stage_night(is_night_stage())
	plant.set_cell(lane, col)
	if map != null:
		plant.position = map.get_plant_anchor(col, lane)
	get_battlefield().add_child(plant)
	_plants.append(plant)
	_register_plant(plant, lane, col)
	plant.removed.connect(_on_plant_removed.bind(plant))
	## 我是僵尸：植物是「纸板剪影」——不产阳光、被啃掉血时掉阳光（向日葵）
	if is_izombie_level():
		plant.set_izombie_paper(true)
		plant.died.connect(_on_izombie_plant_died.bind(plant))
	plant_placed.emit(plant)
	CoreEvents.emit(CoreEvents.BATTLE_PLANT_PLACED, {
		"plant": plant,
		"card_index": -1,
		"lane": lane,
		"col": col,
		"plant_id": plant_id,
	})
	return plant


## 种植特效（原版 `Board::AddPlant()` → `DoPlantingEffects()`）：草地撒泥 / 水面溅水 + 对应音效
##
## 落点与「撒泥还是溅水」全归 `PlantingEffect`（原版口径：格子左上 + (41, 74)，睡莲 / 花盆再压低）；
## 本类只给「种在哪一格」。没有地图时按陆地处理，位置仍用植物自己的锚点。
func _play_planting_effect(plant: Plant, lane: int, col: int) -> void:
	if plant == null or not is_instance_valid(plant):
		return
	var in_pool := map != null and map.is_pool_cell(col, lane)
	var on_roof := map != null and map.needs_flower_pot()
	PlantingEffect.spawn(get_battlefield(), plant.position, plant.id, in_pool, on_roof)


## 主动拔掉一株植物（铲子 / 关卡机制）；战斗内的死亡走实体自己的 `die()`
##
## 死亡原因标成 `shovel`：`battle.plant_removed` 的 `cause` 因此能区分「被铲」与「被吃」。
func remove_plant(plant: Plant) -> void:
	if plant == null or not is_instance_valid(plant):
		return
	plant.set_death_cause(&"shovel")
	plant.die()


## 砸罐子换批：清掉场上植物与残余僵尸（原版 `Challenge::PuzzleNextStageClear()`）
##
## 原版这一下不掉战利品（`DieNoLoot`），所以僵尸直接 `die()` 不走金币结算；
## 罐子与草坪上的可用种子包由 `ScaryPotDirector` / 宿主自己收。
func clear_pot_field() -> void:
	var plants := get_plants()
	var zombies := get_zombies()
	for plant: Plant in plants:
		plant.set_death_cause(&"shovel")
		plant.die()
	for zombie: Zombie in zombies:
		if not is_instance_valid(zombie) or not zombie.is_alive():
			continue
		zombie.set_death_cause(&"shovel")
		zombie.die()
	Log.info("砸罐子：换批清场（植物 %d 株 / 僵尸 %d 只）" % [plants.size(), zombies.size()])
#endregion


#region 墓碑（夜晚关）
## 按关卡配置摆墓碑（原版 `Board::AddGraveStones()`）
##
## [param entries] 每项 = `{col, count}`：这一列随机挑 [param count] 个空格立墓碑
## （行由 `_spawn_rng` 挑，同一列不会重叠；行不可用 / 已有墓碑的格子跳过）。
## 摆出来只是**开始升起**（原版 `mEnableGraveStones` 那一拍），升起动画自己走。
## 返回实际立起来的数量。
func spawn_graves(entries: Array[Dictionary]) -> int:
	if _closing or map == null:
		return 0
	var created := 0
	for entry: Dictionary in entries:
		var col := int(entry.get("col", -1))
		var count := int(entry.get("count", 0))
		if col < 0 or col >= PLANT_COLUMNS or count <= 0:
			continue
		var placed := 0
		var attempts := 0
		while placed < count and attempts < 60:
			attempts += 1
			var lane := _spawn_rng.randi_range(0, get_row_count() - 1)
			if not _can_add_grave(lane, col):
				continue
			_create_grave(lane, col)
			placed += 1
			created += 1
	Log.info("墓碑：本关立起 %d 座（%s）" % [created, str(entries)])
	if created > 0:
		_pick_special_grave()
	return created


## 这一格现在能不能立墓碑（原版 `Board::CanAddGraveStoneAt()`：草皮 / 高台 + 没被占）
func _can_add_grave(lane: int, col: int) -> bool:
	if map == null or not map.can_use_row(lane):
		return false
	return get_grave_at(lane, col) == null and get_plant_at(lane, col) == null


## 原版 `Board::PickSpecialGraveStone()`：从已有墓碑里随机挑一座换成第 0 行带字的贴图。
##
## 顶行（`lane == 0`）不参与：原版 `DrawGraveStone()` 先判 `mGridY == 0`，顶行永远画第 1 行。
## 没有可挑的（全在顶行 / 一座都没有）就跳过，只是外观差异，不影响占格与吐僵尸。
func _pick_special_grave() -> void:
	var candidates: Array[GraveStone] = []
	for grave: GraveStone in _graves.values():
		if is_instance_valid(grave) and grave.lane > 0:
			candidates.append(grave)
	if candidates.is_empty():
		return
	candidates[_spawn_rng.randi_range(0, candidates.size() - 1)].make_special()


func _create_grave(lane: int, col: int) -> GraveStone:
	var grave := GraveStone.new()
	grave.name = "GraveStone"
	grave.position = map.get_plant_anchor(col, lane) + GraveStone.DRAW_OFFSET
	## 原版 RenderLayer::RENDER_LAYER_GROUND + 5：压在地面上、垫在植物(10)下面
	grave.z_index = lane * Entity.Z_INDEX_STEP + 5
	get_battlefield().add_child(grave)
	## 原版 `mGridCelLook = Rand(20)`：列 = look % 5，行 = 顶行 1 / 特殊 0 / 其余 2 + look % 2。
	## 特殊碑在立完之后由 `_pick_special_grave()` 换行，这里先按普通碑选。
	var row := 1 if lane == 0 else _spawn_rng.randi_range(2, 3)
	grave.setup(lane, col, _spawn_rng.randi_range(0, GraveStone.LOOK_COLUMNS - 1)
		+ GraveStone.LOOK_COLUMNS * row)
	_graves[cell_key(lane, col)] = grave
	grave.removed.connect(_on_grave_removed.bind(grave))
	return grave


## 某一格的墓碑（没有返回 null）
func get_grave_at(lane: int, col: int) -> GraveStone:
	var grave: GraveStone = _graves.get(cell_key(lane, col)) as GraveStone
	return grave if is_instance_valid(grave) else null


## 场上还立着的墓碑（调试 / 关卡脚本读）
func get_graves() -> Array[GraveStone]:
	var out: Array[GraveStone] = []
	for grave: GraveStone in _graves.values():
		if is_instance_valid(grave) and not grave.is_dying():
			out.append(grave)
	return out


## 立刻清掉一座墓碑（关卡脚本 / 清场用；咬咬碑走 `GraveStone.die()` 自己淡出）
func remove_grave(grave: GraveStone) -> void:
	if grave == null or not is_instance_valid(grave):
		return
	grave.remove_now()


func _on_grave_removed(grave: GraveStone) -> void:
	var key := cell_key(grave.lane, grave.col)
	if _graves.get(key) == grave:
		_graves.erase(key)


## 最后一波之后从墓碑里爬僵尸（原版 `Board::SpawnZombiesFromGraves()`）
##
## 每座**已经立起来**的墓碑冒一只普通 / 路障（按 `pick_weight` 抽），
## 落点 = 墓碑那一格（原版 `GridToPixelX - 25`），并播 `rise` 抬起动画。
func _spawn_zombies_from_graves() -> void:
	var graves := get_graves()
	if graves.is_empty() or _closing:
		return
	var spawned := 0
	for grave: GraveStone in graves:
		if not grave.is_risen():
			continue
		var zombie_id := _pick_grave_zombie_type()
		if zombie_id == &"":
			continue
		if spawn_zombie_from_grave(zombie_id, grave.lane, grave.col, _grave_rise_wave) != null:
			spawned += 1
	Log.info("墓碑：最后一波之后从墓碑里爬出 %d 只僵尸" % spawned)
	_check_battle_cleared()


## 放一只从墓碑里爬出来的僵尸：落点压在墓碑这一格，进场即 `rise`（原版 `Zombie::RiseFromGrave()`）
func spawn_zombie_from_grave(zombie_id: StringName, lane: int, col: int,
		wave_number: int = 0, rise_seconds: float = 0.0) -> Zombie:
	if map == null:
		return null
	## 落点照原版 `mPosX = GridToPixelX(col, row) - 25`；y 由 `spawn_summoned_zombie()` 按行算
	var at := Vector2(map.get_plant_anchor(col, lane).x - 25.0, 0.0)
	var zombie := spawn_summoned_zombie(zombie_id, lane, at, wave_number)
	if zombie == null:
		return null
	zombie.rise_from_grave(zombie.position, rise_seconds)
	return zombie


## 墓碑僵尸的类型：只在「本关允许 + 有权重」的普通 / 路障里按权重抽
## （原版 `PickGraveRisingZombieType()`：有墓碑就不放铁桶）
func _pick_grave_zombie_type() -> StringName:
	var candidates: Array[StringName] = []
	var weights: Array[int] = []
	var total := 0
	for zombie_id: StringName in [&"pvz:normal", &"pvz:cone"]:
		if not level.get_allowed_zombies(registries).has(zombie_id):
			continue
		var def := ZombieRegistry.find(registries, zombie_id)
		if def == null or def.pick_weight <= 0:
			continue
		candidates.append(zombie_id)
		weights.append(def.pick_weight)
		total += def.pick_weight
	if candidates.is_empty() or total <= 0:
		return &""
	var roll := _spawn_rng.randi_range(0, total - 1)
	for index in candidates.size():
		roll -= weights[index]
		if roll < 0:
			return candidates[index]
	return candidates[candidates.size() - 1]
#endregion


#region 锤子（打僵尸）
## 锤子落点判定（原版 `Challenge::WhackAZombieMouseDown()`）：圆心 = 鼠标上方 20 px，半径 45
##
## 从场上所有活僵尸里挑**画得最靠上**的一只（原版按 render order 从后往前找）：
## 命中后调 `Zombie.take_hammer_hit()`（有头盔先吃 900，没有直接死），返回被砸的那只。
func whack_zombie_at(point: Vector2, radius: float = 45.0) -> Zombie:
	if _closing:
		return null
	var center := point + Vector2(0.0, -20.0)
	var best: Zombie = null
	for zombie: Zombie in _zombies:
		if zombie == null or not is_instance_valid(zombie) or not zombie.is_alive():
			continue
		if not _circle_hits_rect(center, radius, zombie.get_hit_rect()):
			continue
		if best == null or zombie.z_index >= best.z_index:
			best = zombie
	if best == null:
		return null
	best.take_hammer_hit()
	return best


## 圆与矩形是否相交（点到矩形最近点 ≤ 半径）
static func _circle_hits_rect(center: Vector2, radius: float, rect: Rect2) -> bool:
	var nearest := center.clamp(rect.position, rect.position + rect.size)
	return center.distance_to(nearest) <= radius
#endregion


#region 僵尸
## 放一只僵尸到某一行：成功返回实体（已入树），失败返回 null
##
## 出生点在棋盘右沿之外（原版 `mPosX = 780 + Rand(40)`）：一波同帧生成时靠
## [param extra_offset_x] 再整体往场外挪（旗帜波 +40），本类自己叠 0~40 的随机错开。
## [param wave_number] 是这只属于第几波（1 起，写进 `Zombie.from_wave`）：波次提前发波的
## 「本波还剩多少血」按它统计，非波次生成（关卡固定登场）可以留 0。
## 之后的行走 / 啃食由僵尸自己的组件推进，走到棋盘边缘时它会发 `reached_house`，本类据此判负。
func spawn_zombie(zombie_id: StringName, lane: int, extra_offset_x: float = 0.0,
		wave_number: int = 0) -> Zombie:
	if _closing:
		return null
	## 可取消 + 可改值：模组可以禁掉这一只，或换成别的僵尸 / 换行
	var spawning := CoreEvents.emit(CoreEvents.BATTLE_ZOMBIE_SPAWNING, {
		"zombie_id": zombie_id,
		"lane": lane,
		"wave": maxi(wave_number, 0),
		"summoned": false,
		"cancelled": false,
	})
	if CoreEvents.is_cancelled(spawning):
		Log.info("战斗管理器：僵尸出场被模组取消（%s / 第 %d 行）"
			% [String(zombie_id), lane])
		return null
	var spawn_id := StringName(spawning.get("zombie_id", zombie_id))
	var spawn_lane := int(spawning.get("lane", lane))
	if spawn_lane < 0 or spawn_lane >= get_row_count():
		Log.warn("战斗管理器：僵尸行号越界（%d / 共 %d 行）" % [spawn_lane, get_row_count()])
		return null
	var zombie := ZombieRegistry.create_zombie(registries, spawn_id)
	if zombie == null:
		return null
	## 夜晚关用夜影（原版 `IMAGE_PLANTSHADOW2`）
	zombie.set_shadow_night(is_night_stage())
	_apply_level_zombie_scale(zombie)
	zombie.from_wave = maxi(wave_number, 0)
	zombie.set_cell(spawn_lane)
	var offset := _spawn_offset_x(spawn_id) + extra_offset_x
	zombie.position = get_zombie_spawn_position(spawn_lane) + Vector2(offset, 0.0)
	_register_zombie(zombie)
	zombie_spawned.emit(zombie)
	CoreEvents.emit(CoreEvents.BATTLE_ZOMBIE_SPAWNED, {
		"zombie": zombie,
		"lane": spawn_lane,
		"zombie_id": spawn_id,
	})
	return zombie


## 定点召唤一只僵尸（舞王叫伴舞）：位置由召唤者给，不走出场随机错开，但仍进存活表
##
## 与 [method spawn_zombie] 共用 [method _register_zombie]：召唤出来的伴舞会参与清场判定，
## 不会出现「舞王死了、伴舞还活着却已经判胜」。
func spawn_summoned_zombie(zombie_id: StringName, lane: int, at: Vector2,
		wave_number: int = 0) -> Zombie:
	if _closing:
		return null
	var spawning := CoreEvents.emit(CoreEvents.BATTLE_ZOMBIE_SPAWNING, {
		"zombie_id": zombie_id,
		"lane": lane,
		"wave": maxi(wave_number, 0),
		"summoned": true,
		"cancelled": false,
	})
	if CoreEvents.is_cancelled(spawning):
		Log.info("战斗管理器：召唤僵尸被模组取消（%s / 第 %d 行）" % [String(zombie_id), lane])
		return null
	var spawn_id := StringName(spawning.get("zombie_id", zombie_id))
	if lane < 0 or lane >= get_row_count():
		Log.warn("战斗管理器：召唤僵尸行号越界（%d / 共 %d 行）" % [lane, get_row_count()])
		return null
	var zombie := ZombieRegistry.create_zombie(registries, spawn_id)
	if zombie == null:
		return null
	zombie.set_shadow_night(is_night_stage())
	_apply_level_zombie_scale(zombie)
	zombie.from_wave = maxi(wave_number, 0)
	zombie.set_cell(lane)
	var y := at.y
	if map != null:
		y = map.get_zombie_y(at.x, lane)
	zombie.position = Vector2(at.x, y)
	_register_zombie(zombie)
	zombie_spawned.emit(zombie)
	CoreEvents.emit(CoreEvents.BATTLE_ZOMBIE_SPAWNED, {
		"zombie": zombie,
		"lane": lane,
		"zombie_id": spawn_id,
		"summoned": true,
	})
	return zombie


## 入树 + 记账 + 接事件 + 注入召唤服务（普通出场与召唤共用）
func _register_zombie(zombie: Zombie) -> void:
	get_battlefield().add_child(zombie)
	_zombies.append(zombie)
	_spawned_zombies += 1
	zombie.died.connect(_on_zombie_died.bind(zombie))
	zombie.removed.connect(_on_zombie_removed.bind(zombie))
	zombie.reached_house.connect(_on_zombie_reached_house.bind(zombie))
	## 业务组件（舞王）只拿一个 Callable，不反向 import BattleManager
	zombie.summon_service = Callable(self, "spawn_summoned_zombie")
	## 蹦极同样只拿两个口子：选目标格 / 抓走一格最上面的植物
	zombie.bungee_target_service = Callable(self, "pick_bungee_target")
	zombie.bungee_steal_service = Callable(self, "steal_plant_at")
	## 梯子：某格有没有梯子 / 在某格架梯（梯子僵尸与所有爬梯僵尸共用）
	zombie.ladder_service = Callable(self, "has_ladder_at")
	zombie.ladder_add_service = Callable(self, "add_ladder")
	## 投石车：选目标 / 打一发篮球
	zombie.catapult_target_service = Callable(self, "find_catapult_target")
	zombie.catapult_fire_service = Callable(self, "catapult_fire")
	## 战利品：掉头 / 魅惑雪人 / 倒地三处共用，真正生成金币在战斗界面
	zombie.loot_service = Callable(self, "request_zombie_loot")
	## 巨人投小鬼的距离按原版 `StageHasRoof()` 缩 180 px
	zombie.stage_has_roof = map != null and map.is_roof_stage()
	## 我是僵尸：接脑子 / 向日葵掉阳光 / 气球到左沿自动爆
	if is_izombie_level():
		zombie.is_izombie_mode = true
		zombie.brain_target = get_brain_at(zombie.lane)
		zombie.plant_sun_drop_service = Callable(self, "drop_izombie_plant_sun")
		## 原版 `ZombieInitialize()`：只有 I, Zombie 关的小鬼是 70 血（普通关 270）
		if zombie.definition != null and zombie.definition.id == &"pvz:imp":
			zombie.override_body_health(70)
		if zombie.definition != null and zombie.definition.is_balloon():
			zombie.configure_izombie_balloon(50.0)


## 僵尸请求掉战利品（原版 `DropLoot()`）：在这里转成信号，由战斗界面生成金币 / 钻石
func request_zombie_loot(zombie: Zombie, reason: StringName = &"death") -> void:
	if zombie == null or not is_instance_valid(zombie):
		return
	zombie_loot_requested.emit(zombie, reason)


## 僵尸出生点（原版 `mPosX = 780 + Rand(40)`、`mPosY = GetPosYBasedOnRow(row)`）
##
## y 由 `BattleMap.get_zombie_y()` 按原版公式算：非屋顶 = 行顶 - 30，屋顶还要按 x 补斜坡。
## 没有地图时退回前院格高 100 的兜底；别用格子中心，那会把整只往下压半格。
func get_zombie_spawn_position(lane: int) -> Vector2:
	var x := BattleMap.BOARD_SIZE.x + ZOMBIE_SPAWN_OFFSET_X
	var y := float(lane) * 100.0 + BattleMap.LAWN_YMIN - BattleMap.ZOMBIE_Y_OFFSET
	if map != null:
		y = map.get_zombie_y(x, lane)
	return Vector2(x, y)


## 入场时相对出生点的横向错开（原版 `ZombieInitialize()` 的 `mPosX` 口径）
##
## 撑杆跳单独一支：`WIDE_BOARD_WIDTH + 70 + Rand(10)`，比普通僵尸多站 90px、随机只有 10px。
func _spawn_offset_x(zombie_id: StringName) -> float:
	if zombie_id == &"pvz:pole_vaulter":
		return POLE_VAULTER_SPAWN_EXTRA \
			+ _spawn_rng.randf_range(0.0, POLE_VAULTER_SPAWN_RANDOM)
	return _spawn_rng.randf_range(0.0, ZOMBIE_SPAWN_RANDOM_OFFSET)


## 关卡整只缩放（原版 `mScaleZombie`）：小小大僵尸全关 0.5，其余关不动
func _apply_level_zombie_scale(zombie: Zombie) -> void:
	if level == null or is_equal_approx(level.zombie_scale, 1.0):
		return
	zombie.set_body_scale(level.zombie_scale)


#region 僵王（冒险 5-10）
## 僵王出生点：原版 `mPosX = mPosY = 0`，活动框在 `Rect(700, 80, 90, 430)`
const BOSS_POSITION := Vector2.ZERO
## 僵王吐球的起点（原版 `x = 455`，y 再往上抬 90 px）
const BOSS_BALL_X := 455.0
const BOSS_BALL_Y_OFFSET := -90.0


## 开战即让僵王登场（`battle_event_start_battle` 在 `flow.start_battle()` 之后调）
##
## 生成位置 / 层级 / 服务注入都在这里定：组件只拿 Callable，不反向 import 本类。
func spawn_final_boss() -> Zombie:
	if _closing or level == null or not level.is_final_boss:
		return null
	if _boss != null and is_instance_valid(_boss) and _boss.is_alive():
		return _boss
	var zombie := ZombieRegistry.create_zombie(registries, &"pvz:boss")
	if zombie == null:
		Log.error("战斗管理器：僵王建不出来（`pvz:boss` 缺失）")
		return null
	zombie.set_shadow_night(is_night_stage())
	zombie.set_cell(0)
	zombie.position = BOSS_POSITION
	zombie.z_index = ZombieBossComponent.TOP_Z_INDEX
	if zombie.boss == null:
		Log.error("战斗管理器：僵王没挂上行为组件")
		zombie.free()
		return null
	zombie.boss.configure(_boss_services(), level.boss_zombie_pool)
	_register_zombie(zombie)
	_boss = zombie
	Log.info("战斗管理器：僵王登场（血量 %d）" % zombie.get_health())
	return zombie


## 场上的僵王（死掉 / 没出生为 null）
func get_boss() -> Zombie:
	if _boss != null and is_instance_valid(_boss) and _boss.is_alive():
		return _boss
	return null


## 僵王血量（0 = 没出生）
func get_boss_health() -> int:
	var zombie := get_boss()
	return zombie.get_health() if zombie != null else 0


## 僵王血量上限（HUD 画比例用）
func get_boss_max_health() -> int:
	var zombie := get_boss()
	if zombie == null:
		return 0
	return zombie.get_max_health()


func _boss_services() -> Dictionary:
	return {
		&"has_plants": Callable(self, "boss_has_plants"),
		&"squish_plants": Callable(self, "boss_squish_plants"),
		&"spawn_zombie": Callable(self, "spawn_boss_zombie"),
		&"spawn_bungee": Callable(self, "spawn_boss_bungee"),
		&"spawn_ball": Callable(self, "spawn_boss_ball"),
		&"kill_all": Callable(self, "burn_all_zombies_except_boss"),
		&"boss_defeated": Callable(self, "_on_boss_defeated"),
	}


## 场上空花盆数（格子里只有花盆一株；5-10 传送带调权重用）
func count_empty_flower_pots() -> int:
	var count := 0
	for stack: Array in _plant_cells.values():
		if stack.size() != 1:
			continue
		var plant := stack[0] as Plant
		if plant != null and is_instance_valid(plant) and plant.is_alive() \
				and plant.id == &"pvz:flower_pot":
			count += 1
	return count


## 一段矩形范围内还有没有活植物（原版 `BossCanStompRow()` 的 `HasPlant`）
func boss_has_plants(lane_from: int, lane_to: int, col_from: int, col_to: int) -> bool:
	for lane in range(lane_from, lane_to + 1):
		for col in range(col_from, col_to + 1):
			for plant: Plant in get_plants_at(lane, col):
				if is_instance_valid(plant) and plant.is_alive():
					return true
	return false


## 踩踏 / 砸车：把矩形范围内的植物连带花盆一起压死（原版 `KillAllPlantsNearMissile` 同类）
func boss_squish_plants(lane_from: int, lane_to: int, col_from: int, col_to: int) -> void:
	for lane in range(lane_from, lane_to + 1):
		for col in range(col_from, col_to + 1):
			for plant: Plant in get_plants_at(lane, col):
				if is_instance_valid(plant) and plant.is_alive():
					plant.die()


## 僵王召唤：落点是固定 `x`（原版 `mPosX = 600`），走召唤通道（不随机错开、计入存活表）
func spawn_boss_zombie(zombie_id: StringName, lane: int, x: float) -> Zombie:
	return spawn_summoned_zombie(zombie_id, lane, Vector2(x, 0.0))


## 僵王蹦极：三只分别吊到 `col` / `col+1` / `col+2`，行优先挑这一列有植物的
func spawn_boss_bungee(col: int) -> Zombie:
	if _closing:
		return null
	var row := _boss_bungee_row(col)
	if row < 0:
		row = _spawn_rng.randi_range(0, maxi(get_row_count() - 1, 0))
	var zombie := ZombieRegistry.create_zombie(registries, &"pvz:bungee")
	if zombie == null or zombie.bungee == null:
		return null
	zombie.set_shadow_night(is_night_stage())
	zombie.from_wave = 0
	zombie.set_cell(row)
	zombie.bungee.target_cell = Vector2i(col, row)
	var x := 700.0
	var y := float(row) * 100.0
	if map != null:
		y = map.get_zombie_y(x, row)
	zombie.position = Vector2(x, y)
	_register_zombie(zombie)
	return zombie


## 这一列最靠前的一株植物在哪一行（没有植物返回 -1）
func _boss_bungee_row(col: int) -> int:
	for row in get_row_count():
		for plant: Plant in get_plants_at(row, col):
			if is_instance_valid(plant) and plant.is_alive():
				return row
	return -1


## 吐球：火 / 冰各半由组件决定，这里只管建球、摆起点
func spawn_boss_ball(fire: bool, lane: int) -> BossBall:
	if _closing or lane < 0 or lane >= get_row_count():
		return null
	var ball := BossBall.new()
	ball.setup(fire, lane)
	ball.squish_service = Callable(self, "squish_plants_at_ball")
	var y := float(lane) * 100.0
	if map != null:
		y = map.get_zombie_y(BOSS_BALL_X, lane)
	ball.position = Vector2(BOSS_BALL_X, y + BOSS_BALL_Y_OFFSET)
	get_battlefield().add_child(ball)
	return ball


## 火 / 冰球压植物：球心与本行植物框中心横向差 ≤ `BossBall.SQUISH_HALF_WIDTH`
func squish_plants_at_ball(lane: int, x: float) -> void:
	for plant: Plant in _plants:
		if not is_instance_valid(plant) or not plant.is_alive():
			continue
		var rect := plant.get_collision_rect()
		if absf(rect.get_center().x - x) <= BossBall.SQUISH_HALF_WIDTH \
				and x >= rect.position.x - 20.0 and x <= rect.position.x + rect.size.x + 20.0:
			plant.die()


## 僵王开死亡演出时清场（原版 `BossStartDeath()` 烧掉除自己以外的所有僵尸）
func burn_all_zombies_except_boss() -> void:
	## 复制一份再遍历：`die()` 会走 `_zombies` 的摘除回调，直接遍历会漏掉后面的
	for zombie: Zombie in _zombies.duplicate():
		if zombie == _boss or not is_instance_valid(zombie) or not zombie.is_alive():
			continue
		zombie.die(DeathMethods.ASH)


## 僵王头收回完毕：本关判胜（胜负不再看波次）
func _on_boss_defeated() -> void:
	if flow != null and flow.is_running():
		flow.finish_battle()
#endregion


## 让本场小推车从屏幕外依次滚进来（按行从下到上发车，间隔 0.05 秒）
##
## 由关卡流程的 `init_lawn_mover()` 调 —— 那一刻「展示僵尸 → 选卡 → 铺草皮」已经演完，
## 车在这里才第一次被建出来（原版 `CutScene` 也是到 `TimeRollSodEnd` 才生车），
## 所以开场预览 / 选卡阶段场上根本没有车。没有小推车的关只留一条日志。
func play_lawn_mower_intro() -> void:
	_ensure_mowers()
	if _mowers.is_empty():
		return
	var pending := _mowers.duplicate()
	pending.sort_custom(func(a: LawnMower, b: LawnMower) -> bool: return a.lane > b.lane)
	for i in range(pending.size()):
		pending[i].play_intro(float(i) * 0.05)
	Log.info("战斗管理器：小推车入场（%d 辆）" % pending.size())


## 有僵尸进屋（原版 `ZombiesWon()`）：这一行还有车就触发推车，否则判负
func notify_house_reached(zombie: Zombie = null) -> void:
	var lane := zombie.lane if zombie != null else -1
	var mower := get_mower_for_lane(lane)
	if mower != null and mower.can_save():
		## 进屋这只已经在 BOARD_EDGE 左侧、出了车头攻击框，直接结算；
		## `mow_zombie()` 自己会先 `_begin_trigger()`（原版 `MowZombie()` 同一条路，第一只按 25 减速）
		if zombie != null:
			mower.mow_zombie(zombie)
		else:
			mower.trigger()
		return
	if flow != null:
		flow.notify_house_reached()


## 某一行的小推车（已用掉 / 没配车的行返回 null）
func get_mower_for_lane(lane: int) -> LawnMower:
	for mower: LawnMower in _mowers:
		if mower != null and is_instance_valid(mower) and mower.lane == lane:
			return mower
	return null


## 场上还停在待命位的小推车（从上行往下找；原版 `GetBottomLawnMower()`）
##
## 过关后逐辆折金币用它：已触发 / 已报废 / 还在滚进来的车不算。
func get_bottom_mower() -> LawnMower:
	for mower: LawnMower in _mowers:
		if mower == null or not is_instance_valid(mower):
			continue
		if mower.state == LawnMower.State.READY:
			return mower
	return null


## 这一行在哪一波丢了车（原版 `mWaveRowGotLawnMowered`；没丢过返回 -100）
func get_mower_triggered_wave(lane: int) -> int:
	return int(_mower_wave_by_lane.get(lane, -100))


## 生存换阶：把「这一行刚丢过车」的波次记忆清掉
##
## 原版 `Board::InitSurvivalStage()` 把 `mWaveRowGotLawnMowered` 全刷成 -100 ——
## 每阶的第一波不该因为上一阶最后几波丢了车就把那条行的权重压到 0.01。
## 推车本身不会回来（原版也不补），这里只清选行权重读的那份记录。
func reset_mower_wave_history() -> void:
	_mower_wave_by_lane.clear()


## 僵尸走到棋盘边缘（原版 `Zombie::CheckForBoardEdge()`）：判负 / 丢车都走这一条路
func _on_zombie_reached_house(zombie: Zombie = null) -> void:
	## 我是僵尸：走出左沿 = 从场上消失，不判负（原版 `CheckForBoardEdge()` 的
	## `IsIZombieLevel()` 分支走 `DieNoLoot()`）
	if is_izombie_level():
		if zombie != null and is_instance_valid(zombie) and zombie.is_alive():
			zombie.set_death_cause(&"izombie_exit")
			zombie.die()
		return
	CoreEvents.emit(CoreEvents.BATTLE_ZOMBIE_HOUSE_REACHED, {
		"zombie": zombie,
		"lane": zombie.lane if zombie != null else -1,
	})
	notify_house_reached(zombie)


func _on_mower_triggered(lane: int) -> void:
	_mower_wave_by_lane[lane] = flow.wave if flow != null else 0
	lawn_mower_triggered.emit(lane)
	CoreEvents.emit(CoreEvents.BATTLE_LAWN_MOWER_TRIGGERED, {"lane": lane})
#endregion


#region 内部：装配
## 接管流程后接信号（宿主注入的流程也一样；重复连接由 Godot 去重）
func _connect_flow() -> void:
	flow.phase_changed.connect(_on_flow_phase_changed)
	flow.wave_started.connect(_on_flow_wave_started)
	flow.all_waves_spawned.connect(_on_flow_all_waves_spawned)


func _create_seed_bank() -> void:
	var cards := level.get_starting_cards(registries)
	if cards.is_empty():
		Log.warn("BattleManager：本关没有可用卡片，卡槽为空")
		return
	seed_bank = SeedBank.new()
	if not seed_bank.setup(cards, level.starting_sun):
		seed_bank = null
		return
	_connect_seed_bank()


## 接卡槽信号（注入 / 自建两条路都走这里；重复连接由 `is_connected` 挡住）
##
## 卡槽是纯逻辑类（不认事件总线），转发集中在本类：阳光 / 冷却 / 拿起都从这里出总线。
func _connect_seed_bank() -> void:
	if seed_bank == null:
		return
	if not seed_bank.sun_changed.is_connected(_on_sun_changed):
		seed_bank.sun_changed.connect(_on_sun_changed)
	if not seed_bank.packet_ready.is_connected(_on_card_ready):
		seed_bank.packet_ready.connect(_on_card_ready)
	if not seed_bank.selection_changed.is_connected(_on_card_selection_changed):
		seed_bank.selection_changed.connect(_on_card_selection_changed)


func _create_map() -> void:
	if scene == null or scene.map_scene.is_empty():
		return
	var instance := AssetRegistry.instantiate(scene.map_scene)
	map = instance as BattleMap
	if map == null:
		Log.error("BattleManager：地图场景建不起来（%s）" % scene.map_scene)
		if instance != null:
			instance.free()
		return
	map.name = "Map"
	add_child(map)
	_attach_map(map)


## 接管宿主已经摆好的地图（不重复实例化、不改它的父节点），并调它自己的 `activate()`
##
## 地图逻辑（几何 / 每格地形 / 昼夜 / 泳池 / 雾）全在 `BattleMap` 一个脚本里；
## 本类只管「把场景数据交给它」，然后问它要 `Lawn` 层。宿主只负责把地图实例
## 摆进 `MapSlot`（层序：地图 < HUD < 手持物）。
func _attach_map(map_instance: BattleMap) -> void:
	map = map_instance
	if map == null:
		return
	## 浓雾的左沿按冒险关号分档（原版 `LeftFogColumn()`）：4-1 / 4-2~4-6 / 4-7 起各不同
	map.set_fog_stage_level(level.adventure_level if level != null else 0)
	if not map.activate(scene):
		Log.warn("BattleManager：地图没有装配（场景 %s）"
			% (String(scene.id) if scene != null else "?"))
	battlefield = map.get_lawn()
	if battlefield == null:
		battlefield = map
		Log.warn("BattleManager：地图没有 Lawn 层，植物 / 僵尸退回挂在地图节点下")


#region 钉耙
## 摆一把钉耙（原版 `Board::PlaceRake()`）：随机一条普通行（第 7 列），泳池行 / 第 5 行不摆。
##
## 只负责摆；库存扣减与落盘由宿主（`BattleScreen`）在返回 true 之后做，
## 这样「本关没地方摆」时不会白扣一把。返回是否真的摆出来。
func place_rake() -> bool:
	if _closing or map == null or _rake_placed:
		return false
	## 原版 `StageHasZombieWalkInFromRight()` 为假的关不摆：打僵尸是墓碑放怪，不是从右边走进来
	if level != null and level.is_whack_a_zombie:
		return false
	var candidates: Array[int] = []
	for lane in get_row_count():
		if lane == 5 or map.is_pool_row(lane) or not map.can_use_row(lane):
			continue
		candidates.append(lane)
	if candidates.is_empty():
		return false
	var lane := candidates[_spawn_rng.randi_range(0, candidates.size() - 1)]
	var rake := Rake.new()
	rake.name = "Rake"
	rake.setup(self, lane)
	get_battlefield().add_child(rake)
	rake.removed.connect(_on_rake_removed.bind(rake))
	_rake = rake
	_rake_placed = true
	Log.info("战斗管理器：钉耙就位（行 %d / 列 %d）" % [lane, Rake.COL])
	return true


## 本场还摆着的钉耙（没摆 / 已消失返回 null）
func get_rake() -> Rake:
	return _rake if is_instance_valid(_rake) else null


func _on_rake_removed(rake: Rake) -> void:
	if _rake == rake:
		_rake = null
#endregion


## 惰性建车：本场第一次 `play_lawn_mower_intro()` 时才建（关卡流程在「展示僵尸 → 选卡 →
## 铺草皮」之后才调），开场阶段场上没有车节点
func _ensure_mowers() -> void:
	if _mowers_built:
		return
	_mowers_built = true
	_create_mowers()


## 建本关的小推车：按本周目的可玩行（空 = 全部行），关闭推车的关不建
##
## 屋顶关额外一档：**没买屋顶清洁车就一辆都不摆**（原版 `Board::InitLawnMowers()` 的
## `StageHasRoof() && !mPurchases[STORE_ITEM_ROOF_CLEANER]` 直接 return），
## 买了一律换成 `RoofCleaner`（原版 `LawnMowerInitialize()` 先判 `StageHasRoof()`）。
## 车出生在视野外（`LawnMower.get_offscreen_x()`，按视口左沿算），随后的
## `play_lawn_mower_intro()` 再把它滚到待命位。
##
## 可玩行读地图（关卡流程开头的 `set_playable_rows()` 已经套好，二周目是空表 = 满 5 辆），
## 不读关卡脚本：地形只有地图一份事实。
func _create_mowers() -> void:
	_mowers.clear()
	if scene == null or not scene.has_lawn_mower or level == null:
		return
	## 非冒险的砸罐子关不摆车（原版 `Board::InitLawnMowers()`：僵尸进屋直接判负）
	if not level.has_lawn_mowers:
		Log.info("小推车：本关不摆（砸罐子解谜关）")
		return
	var roof_stage := scene.is_roof_stage()
	if roof_stage and not roof_cleaner_owned:
		Log.info("小推车：屋顶关还没买屋顶清洁车，本关不摆")
		return
	var rows := get_row_count()
	if rows <= 0:
		return
	var lanes: Array[int] = []
	var playable: Array[int] = []
	if map != null:
		playable = map.get_playable_rows()
	if playable.is_empty():
		for row in range(rows):
			lanes.append(row)
	else:
		for row: int in playable:
			if row >= 0 and row < rows:
				lanes.append(row)
	for lane: int in lanes:
		var instance := AssetRegistry.instantiate("res://src/battle/lawn/lawn_mower.tscn")
		var mower := instance as LawnMower
		if mower == null:
			Log.error("BattleManager：小推车场景建不起来（行 %d）" % lane)
			if instance != null:
				instance.free()
			continue
		## 屋顶优先（原版先判 `StageHasRoof()`）；其次泳池行且买过清洁车 → `PoolCleaner`
		var kind: LawnMower.Kind = LawnMower.Kind.LAWN
		if roof_stage:
			kind = LawnMower.Kind.ROOF
		elif pool_cleaner_owned and map != null and map.is_pool_row(lane):
			kind = LawnMower.Kind.POOL
		var y := 0.0
		if map != null:
			y = map.get_zombie_y(LawnMower.STAND_X + 40.0, lane) + 23.0
		else:
			y = float(lane) * 100.0 + BattleMap.LAWN_YMIN + 23.0
		mower.setup(self, lane, y, kind)
		get_battlefield().add_child(mower)
		mower.triggered.connect(_on_mower_triggered)
		_mowers.append(mower)
	Log.info("战斗管理器：小推车就绪（%d 辆 / 行 %s / 清洁车 泳池 %s·屋顶 %s）" % [
		_mowers.size(), str(lanes), str(pool_cleaner_owned), str(roof_cleaner_owned),
	])
#endregion


#region 内部：流程事件转发
func _on_flow_phase_changed(phase: int, previous: int) -> void:
	phase_changed.emit(phase, previous)
	CoreEvents.emit(CoreEvents.BATTLE_PHASE_CHANGED, {"phase": phase, "previous": previous})
	if phase == BattleFlow.Phase.BATTLE and not _started_emitted:
		_started_emitted = true
		## 传送带什么时候开始走由流程决定（`BattleLevel.start_conveyor()` → `SeedBank.set_conveyor_paused(false)`），
		## 这里只报「开战了」；否则会绕过流程里的「弹出 / 装配 / 滚动」三步
		battle_started.emit()
		CoreEvents.emit(CoreEvents.BATTLE_STARTED, {"level_id": get_level_key()})
	if phase == BattleFlow.Phase.WIN:
		_emit_finished(true)
	elif phase == BattleFlow.Phase.LOSE:
		_emit_finished(false)


func _on_flow_wave_started(wave: int, total: int, is_flag: bool) -> void:
	wave_started.emit(wave, total, is_flag)
	CoreEvents.emit(CoreEvents.BATTLE_WAVE_STARTED, {
		"wave": wave,
		"total": total,
		"is_flag": is_flag,
	})
	## 订阅方（出怪系统）可能在本信号里同步放僵尸，放完再判一次清场
	_check_battle_cleared()


func _on_flow_all_waves_spawned() -> void:
	all_waves_spawned.emit()
	CoreEvents.emit(CoreEvents.BATTLE_ALL_WAVES_SPAWNED, {})
	## 夜晚关：最后一波之后 2.1 秒，剩下的墓碑各爬一只僵尸（原版 `mRiseFromGraveCounter`）
	if _is_night_stage_with_graves():
		_grave_rise_left = GRAVE_RISE_DELAY
		_grave_rise_wave = flow.wave if flow != null else 0
	_check_battle_cleared()


## 本场是夜晚关且立着墓碑（原版 `StageHasGraveStones()`）
##
## 打僵尸自己排「最后一波 = 墓碑齐出」，不能再套这一支（否则 12 波后会凭空多出一轮）。
func _is_night_stage_with_graves() -> bool:
	if level != null and not level.rise_zombies_from_graves:
		return false
	return not _graves.is_empty() and is_night_stage()


func _emit_finished(won: bool) -> void:
	if _finished_emitted:
		return
	_finished_emitted = true
	battle_finished.emit(won)
	CoreEvents.emit(CoreEvents.BATTLE_FINISHED, {"won": won, "level_id": get_level_key()})
#endregion


#region 内部：实体事件
## 登记一株植物到格子的栈里（`stack_level` 由调用方按现有层数先写好）
func _register_plant(plant: Plant, lane: int, col: int) -> void:
	var key := cell_key(lane, col)
	var stack: Array = _plant_cells.get(key, [])
	stack.append(plant)
	_plant_cells[key] = stack
	plant.update_z_index()


func _on_plant_removed(plant: Plant) -> void:
	_plants.erase(plant)
	var key := cell_key(plant.lane, plant.col)
	var stack: Array = _plant_cells.get(key, [])
	stack.erase(plant)
	if stack.is_empty():
		_plant_cells.erase(key)
	else:
		_plant_cells[key] = stack
	plant_removed.emit(plant)
	CoreEvents.emit(CoreEvents.BATTLE_PLANT_REMOVED, {
		"plant": plant,
		"lane": plant.lane,
		"col": plant.col,
		"cause": plant.death_cause,
	})


func _on_zombie_died(zombie: Zombie) -> void:
	## 图鉴：记下「击败过这种僵尸」（原版 `AlmanacPlayerDefeatedZombie()`）。
	## 只改内存档，落盘跟着关卡结算的 `save_users()` 走，不在每只僵尸死时写盘。
	var profile := UserManager.get_current_profile()
	if profile != null:
		profile.mark_zombie_defeated(zombie.id)
	zombie_died.emit(zombie)
	CoreEvents.emit(CoreEvents.BATTLE_ZOMBIE_DIED, {"zombie": zombie, "lane": zombie.lane})


func _on_zombie_removed(zombie: Zombie) -> void:
	_zombies.erase(zombie)
	_check_battle_cleared()


## 清场判定：最后一波已发完 + 本场确实出过怪 + 场上没有存活僵尸 → 判胜
##
## 「出过怪」这个门槛是故意的：出怪系统没接时场上永远没有僵尸，
## 不能因此把每一关都自动判成通关。
func _check_battle_cleared() -> void:
	if flow == null or not flow.is_running():
		return
	if not flow.all_waves_are_spawned:
		return
	## 墓碑里还有僵尸没爬出来（原版 `AreAnyZombiesOnScreen()` 把 `mRiseFromGraveCounter` 也算在场）
	if _grave_rise_left > 0.0:
		return
	if _spawned_zombies <= 0:
		return
	if get_living_zombie_count() > 0:
		return
	flow.notify_battle_cleared()


func _on_sun_changed(value: int) -> void:
	sun_changed.emit(value)
	CoreEvents.emit(CoreEvents.BATTLE_SUN_CHANGED, {"value": value})


func _on_card_ready(index: int) -> void:
	var card := seed_bank.get_card(index) if seed_bank != null else null
	CoreEvents.emit(CoreEvents.CARD_READY, {
		"index": index,
		"card_id": card.id if card != null else &"",
	})


## 卡槽选中态变化：`-1` 是放下，收到 `card.deselected`；否则带卡的 id
func _on_card_selection_changed(index: int) -> void:
	if index < 0:
		CoreEvents.emit(CoreEvents.CARD_DESELECTED, {})
		return
	var card := seed_bank.get_card(index) if seed_bank != null else null
	CoreEvents.emit(CoreEvents.CARD_SELECTED, {
		"index": index,
		"card_id": card.id if card != null else &"",
	})
#endregion
