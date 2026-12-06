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
## 僵尸出生点相对棋盘右沿的偏移（原版 `mPosX = 780 + Rand(40)`，棋盘右沿 800）
const ZOMBIE_SPAWN_OFFSET_X := -20.0
## 一波内每只的入场随机错开（原版 `ZOMBIE_START_RANDOM_OFFSET` = 40）
const ZOMBIE_SPAWN_RANDOM_OFFSET := 40.0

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
## 场上的僵尸
var _zombies: Array[Zombie] = []
## 格子占用：`lane * PLANT_COLUMNS + col` → Plant
var _plant_cells: Dictionary = {}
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
	_mowers.clear()
	_mowers_built = false
	_mower_wave_by_lane.clear()
	_spawned_zombies = 0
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
## 各行推车触发时所在的波（原版 `mWaveRowGotLawnMowered`，出怪选行读它做丢车保护）
var _mower_wave_by_lane: Dictionary = {}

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


## 某一格上的植物（没有返回 null）
func get_plant_at(lane: int, col: int) -> Plant:
	var plant: Plant = _plant_cells.get(cell_key(lane, col)) as Plant
	return plant if is_instance_valid(plant) else null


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
	if get_plant_at(lane, col) != null:
		return "这一格已经有植物了"
	var card := seed_bank.get_card(card_index)
	if card == null:
		return "卡片数据缺失"
	var def := PlantRegistry.find(registries, card.plant_id)
	if def == null:
		return "这张卡没有对应的植物"
	if map != null:
		var in_pool := map.is_pool_row(lane)
		if in_pool and not def.is_aquatic():
			return "水面只能种水生植物"
		if not in_pool and def.is_aquatic():
			return "水生植物只能种在水里"
	return ""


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
	## 可取消：模组据此做「禁种区 / 额外费用 / 换成别的植物」
	var placing := CoreEvents.emit(CoreEvents.BATTLE_PLANT_PLACING, {
		"card_index": card_index,
		"lane": lane,
		"col": col,
		"plant_id": card.plant_id,
		"sun_cost": card.sun_cost,
		"cancelled": false,
	})
	if bool(placing.get(ModEventBus.CANCEL_KEY, false)):
		Log.info("战斗管理器：种植物被模组取消（%d, %d / %s）"
			% [lane, col, String(card.plant_id)])
		return null
	var plant := PlantRegistry.create_plant(registries, card.plant_id)
	if plant == null:
		return null
	## 夜晚关用夜影（原版 `IMAGE_PLANTSHADOW2`）
	plant.set_shadow_night(is_night_stage())
	if not seed_bank.try_use(card_index):
		plant.free()
		return null
	plant.set_cell(lane, col)
	if map != null:
		plant.position = map.get_plant_anchor(col, lane)
	get_battlefield().add_child(plant)
	_plants.append(plant)
	_plant_cells[cell_key(lane, col)] = plant
	plant.removed.connect(_on_plant_removed.bind(plant))
	plant_placed.emit(plant)
	CoreEvents.emit(CoreEvents.BATTLE_PLANT_PLACED, {
		"plant": plant,
		"card_index": card_index,
		"lane": lane,
		"col": col,
		"plant_id": card.plant_id,
	})
	CoreEvents.emit(CoreEvents.CARD_USED, {
		"index": card_index,
		"card_id": card.id,
		"sun_cost": card.sun_cost,
	})
	_play_planting_effect(plant, lane, col)
	return plant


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
	plant.set_cell(lane, col)
	if map != null:
		plant.position = map.get_plant_anchor(col, lane)
	get_battlefield().add_child(plant)
	_plants.append(plant)
	_plant_cells[cell_key(lane, col)] = plant
	plant.removed.connect(_on_plant_removed.bind(plant))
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
	if lane < 0 or lane >= get_row_count():
		Log.warn("战斗管理器：僵尸行号越界（%d / 共 %d 行）" % [lane, get_row_count()])
		return null
	var zombie := ZombieRegistry.create_zombie(registries, zombie_id)
	if zombie == null:
		return null
	## 夜晚关用夜影（原版 `IMAGE_PLANTSHADOW2`）
	zombie.set_shadow_night(is_night_stage())
	zombie.from_wave = maxi(wave_number, 0)
	zombie.set_cell(lane)
	var offset := _spawn_rng.randf_range(0.0, ZOMBIE_SPAWN_RANDOM_OFFSET) + extra_offset_x
	zombie.position = get_zombie_spawn_position(lane) + Vector2(offset, 0.0)
	get_battlefield().add_child(zombie)
	_zombies.append(zombie)
	_spawned_zombies += 1
	zombie.died.connect(_on_zombie_died.bind(zombie))
	zombie.removed.connect(_on_zombie_removed.bind(zombie))
	zombie.reached_house.connect(_on_zombie_reached_house.bind(zombie))
	zombie_spawned.emit(zombie)
	CoreEvents.emit(CoreEvents.BATTLE_ZOMBIE_SPAWNED, {
		"zombie": zombie,
		"lane": lane,
		"zombie_id": zombie_id,
	})
	return zombie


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


## 僵尸走到棋盘边缘（原版 `Zombie::CheckForBoardEdge()`）：判负 / 丢车都走这一条路
func _on_zombie_reached_house(zombie: Zombie = null) -> void:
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
	if not map.activate(scene):
		Log.warn("BattleManager：地图没有装配（场景 %s）"
			% (String(scene.id) if scene != null else "?"))
	battlefield = map.get_lawn()
	if battlefield == null:
		battlefield = map
		Log.warn("BattleManager：地图没有 Lawn 层，植物 / 僵尸退回挂在地图节点下")


## 惰性建车：本场第一次 `play_lawn_mower_intro()` 时才建（关卡流程在「展示僵尸 → 选卡 →
## 铺草皮」之后才调），开场阶段场上没有车节点
func _ensure_mowers() -> void:
	if _mowers_built:
		return
	_mowers_built = true
	_create_mowers()


## 建本关的小推车：按本周目的可玩行（空 = 全部行），屋顶 / 关闭推车的关不建
##
## 车出生在视野外（`LawnMower.get_offscreen_x()`，按视口左沿算），随后的
## `play_lawn_mower_intro()` 再把它滚到待命位。
##
## 可玩行读地图（关卡流程开头的 `set_playable_rows()` 已经套好，二周目是空表 = 满 5 辆），
## 不读关卡脚本：地形只有地图一份事实。
func _create_mowers() -> void:
	_mowers.clear()
	if scene == null or not scene.has_lawn_mower or level == null:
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
		var y := 0.0
		if map != null:
			y = map.get_zombie_y(LawnMower.STAND_X + 40.0, lane) + 23.0
		else:
			y = float(lane) * 100.0 + BattleMap.LAWN_YMIN + 23.0
		mower.setup(self, lane, y)
		get_battlefield().add_child(mower)
		mower.triggered.connect(_on_mower_triggered)
		_mowers.append(mower)
	Log.info("战斗管理器：小推车就绪（%d 辆 / 行 %s）" % [_mowers.size(), str(lanes)])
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
	_check_battle_cleared()


func _emit_finished(won: bool) -> void:
	if _finished_emitted:
		return
	_finished_emitted = true
	battle_finished.emit(won)
	CoreEvents.emit(CoreEvents.BATTLE_FINISHED, {"won": won, "level_id": get_level_key()})
#endregion


#region 内部：实体事件
func _on_plant_removed(plant: Plant) -> void:
	_plants.erase(plant)
	var key := cell_key(plant.lane, plant.col)
	if _plant_cells.get(key) == plant:
		_plant_cells.erase(key)
	plant_removed.emit(plant)
	CoreEvents.emit(CoreEvents.BATTLE_PLANT_REMOVED, {
		"plant": plant,
		"lane": plant.lane,
		"col": plant.col,
		"cause": plant.death_cause,
	})


func _on_zombie_died(zombie: Zombie) -> void:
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
