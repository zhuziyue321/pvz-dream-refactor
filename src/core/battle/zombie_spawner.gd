class_name ZombieSpawner
extends Node
## 每场一个的**出怪执行器**：把 `ZombieWaves` 算出来的一波清单放进场。
##
## 分工：
##   · 「这一波出哪些僵尸」= `ZombieWaves.build_wave()`（纯数据，允许种类取关卡脚本的
##     `allowed_zombies`）；
##   · 「放在哪一行」= 本类（水面 / 屋顶 / 舞王的行限制，原版
##     `Board::RowCanHaveZombieType()`）；
##   · 「建实体 / 入树 / 登记」= `BattleManager.spawn_zombie()`。
##
## 进场口径（原版 `Zombie::ZombieInitialize()` + `Board::SpawnZombieWave()`）：
## 一波同帧全部生成，位置只在 0~40 像素里随机错开；旗帜波再整体往场外挪 40 像素。
##
## 与原版的差异：
##   · 割草机行保护已接（原版 `mWaveRowGotLawnMowered` 的 0.01 / 0.5 权重）；
##   · 钉耙吸引已接（原版 `RAKE_ATTRACTING → RAKE_WAITING`），其余可用行仍按权重随机。
##
## 泳池行的僵尸不再换类型：类型照旧（路障 / 铁桶 / 旗帜都保留），走进水道由
## `ZombiePoolComponent` 按原版 `CheckForPool()` 挂上 `Zombie_duckytube` 部件
## （`pvz:ducky_tube` 只留给展示僵尸的「鸭子救生圈」那一只）。

## 原版 `ZOMBIE_START_RANDOM_OFFSET`：一波内每只的入场错开（像素）
const SPAWN_RANDOM_OFFSET := 40.0
## 原版旗帜波额外往场外挪的像素（`if (IsFlagWave) mPosX += 40.0f`）
const FLAG_WAVE_EXTRA_OFFSET := 40.0
## 前几波水面只出纯水生僵尸（原版 `RowCanHaveZombieType()` 的 `aCurrentWave < 5`）
const FIRST_POOL_SAFE_WAVES := 5

## 本场管理器（进程内唯一入口；随战斗场景销毁）
var manager: BattleManager = null

## 注册表集合（`ZombieWaves` / 类型替换用）
var _registries: ModRegistries = null
## 本关允许出现的僵尸（`BattleLevel.allowed_zombies` 解析结果）
var _allowed: Array[StringName] = []
## 开战覆盖的首周目波数（-1 = 用关卡字段；`set_battle_overrides()` 写）
var _wave_count_override: int = -1
## 本波放出的僵尸（调试 / 关卡脚本读）
var _wave_zombies: Array[Zombie] = []
## 整关出怪表（setup 时一次性预生成；每项一波）
##
## 原版 `Board::PickZombieWaves()` 在开场就把 `mZombiesInWave` 填满，
## 展示僵尸按这份表统计；本作同样在开战前预生成，波次开始时直接取用。
var _wave_plan: Array[Array] = []
var _rng := RandomNumberGenerator.new()


## 接管一场战斗：取本关允许列表并订阅 `wave_started`
##
## 反过来的装配顺序不行：`BattleManager` 必须在 `setup()` 之后、开打之前就绪，
## 否则第一波的 `wave_started` 会漏掉（宿主的 `_ready()` 里先建管理器再建本类）。
func setup(battle_manager: BattleManager, registries: ModRegistries) -> bool:
	if battle_manager == null or battle_manager.level == null:
		Log.error("出怪系统：战斗管理器或关卡定义为空，无法建立")
		return false
	manager = battle_manager
	_registries = registries
	_rng.randomize()
	_allowed = manager.level.get_allowed_zombies(registries)
	## 打僵尸没有常规出怪表：僵尸由关卡脚本从墓碑里一只只放（见 `WhackAZombieDirector`）
	if manager.is_whack_level():
		_wave_plan.clear()
		Log.info("出怪系统：打僵尸关跳过常规出怪表（墓碑放怪由关卡接管）")
		return true
	_build_wave_plan()
	if not manager.wave_started.is_connected(_on_wave_started):
		manager.wave_started.connect(_on_wave_started)
	Log.info("出怪系统：就绪（%s / 允许 %d 种僵尸 / 共 %d 波）"
		% [String(manager.level.level_id), _allowed.size(),
			manager.level.get_wave_count(manager.round_index)])
	return true


## 整关出怪表（按波次；展示僵尸 / 调试探针读）
func get_wave_plan() -> Array[Array]:
	return _wave_plan


## 展示僵尸用的整关清单（摊平所有波次；预览自己按原版规则过滤旗帜 / 雪人等）
func get_preview_zombie_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	for wave: Array in _wave_plan:
		var wave_ids: Array[StringName] = []
		wave_ids.assign(wave)
		ids.append_array(wave_ids)
	return ids


## 本波已经放出的僵尸（宿主 / 调试探针用；波与波之间会被下一波覆盖）
func get_wave_zombies() -> Array[Zombie]:
	var out: Array[Zombie] = []
	for zombie: Zombie in _wave_zombies:
		if is_instance_valid(zombie):
			out.append(zombie)
	return out


## 手工放一波（关卡脚本做「固定登场」时可以直接调；`is_flag` 只影响入场偏移）
##
## [param wave_number] 同时写进 `Zombie.from_wave`：波次提前发波按它统计「本波还剩多少血」，
## 关卡脚本补放的僵尸也该记在当波，否则会拖住下一波的提前触发。
func spawn_wave(zombie_ids: Array[StringName], wave_number: int,
		is_flag: bool = false) -> Array[Zombie]:
	_wave_zombies.clear()
	if manager == null or not is_instance_valid(manager):
		return _wave_zombies
	var extra := FLAG_WAVE_EXTRA_OFFSET if is_flag else 0.0
	for zombie_id: StringName in zombie_ids:
		var lane := _pick_lane(zombie_id, wave_number)
		var zombie := manager.spawn_zombie(zombie_id, lane, extra, wave_number)
		if zombie != null:
			_wave_zombies.append(zombie)
	Log.info("出怪系统：第 %d 波放出 %d/%d 只（%s）"
		% [wave_number, _wave_zombies.size(), zombie_ids.size(),
			"旗帜波" if is_flag else "普通波"])
	return _wave_zombies


## 开战覆盖（`BattleEventStartBattle` → `battle_screen.apply_battle_overrides()` 调）
##
## 关卡脚本在流程里 `start_battle(wave_count, allowed_zombies)` 显式传数时，波数 / 允许表
## 到开打前一刻才定；这里按覆盖值把整关计划重生成一遍，展示僵尸仍用进关时那份。
## [param wave_count] 首周目波数（-1 = 用关卡字段），换算仍走 `BattleLevel.convert_wave_count()`。
func set_battle_overrides(wave_count: int, allowed: Array[StringName]) -> void:
	_wave_count_override = wave_count
	if not allowed.is_empty():
		_allowed = allowed
	_build_wave_plan()


## 本局实际波数（覆盖优先，其次关卡字段的二周目换算）
func _resolve_wave_count() -> int:
	if manager == null or manager.level == null:
		return 0
	if _wave_count_override > 0:
		return manager.level.convert_wave_count(_wave_count_override, manager.round_index)
	return manager.level.get_wave_count(manager.round_index)


#region 内部：订流程
## 开场预生成整关出怪表（原版 `PickZombieWaves()` 在进关时就填好 `mZombiesInWave`）
##
## 提前算好有两个好处：展示僵尸统计的就是真正会出的僵尸；波次开始时不再掷骰，
## 重开同一局也走同一份表。
func _build_wave_plan() -> void:
	_wave_plan.clear()
	if manager == null or manager.level == null:
		return
	## 生存：整关计划按「一阶一份」算，第 1 阶由这里建，后面每阶由 `rebuild_survival_stage()`
	if manager.level.is_survival:
		_build_survival_plan(0)
		return
	var total := _resolve_wave_count()
	if total <= 0:
		return
	var flow := manager.get_flow()
	for wave in range(1, total + 1):
		## `BattleFlow.is_flag_wave()` 是 1 起口径（`_spawn_next_wave()` 直接传 wave）
		var is_flag := flow != null and flow.is_flag_wave(wave)
		## 关卡脚本的「固定客串」钩子（4-10 中段的雪人）：生成规则仍在 `ZombieWaves`，
		## 这里只让关卡在成表之后加 / 减一只，别把点数重算一遍
		_wave_plan.append(manager.level.decorate_wave(
			ZombieWaves.build_wave(_registries, _allowed,
				manager.level.adventure_level, manager.round_index,
				wave, is_flag, total, _rng,
				manager.level.zombie_points_multiplier,
				manager.level.respect_zombie_first_wave,
				{"mini_boss": manager.level.is_mini_boss, "final_boss": manager.level.is_final_boss,
					"flag_wave_plain": manager.level.flag_wave_spawns_plain_zombies}),
			wave, total, manager.round_index))


## 生存换阶：按新一阶的允许表重生成整阶计划（原版 `InitSurvivalStage() → InitZombieWaves()`）
##
## 计划只覆盖「这一阶的 10 / 20 波」，波号 1 起；跨阶的波号只喂给点数公式，
## 所以第 2 阶第 1 波的点数 = `(10) * 2 / 5 + 1`（普通），与原版一致。
func rebuild_survival_stage(stage: int) -> void:
	if manager == null or manager.level == null or not manager.level.is_survival:
		return
	_build_survival_plan(stage)
	Log.info("出怪系统：生存第 %d 阶计划就绪（允许 %d 种 / %d 波）"
		% [stage + 1, _allowed.size(), _wave_plan.size()])


## 建某一阶的整阶计划
func _build_survival_plan(stage: int) -> void:
	_wave_plan.clear()
	_wave_zombies.clear()
	var total := _resolve_wave_count()
	if total <= 0:
		return
	_allowed = manager.level.get_survival_allowed_zombies(_registries, stage)
	var flow := manager.get_flow()
	var endless := flow is BattleFlowSurvival and (flow as BattleFlowSurvival).endless
	for wave in range(1, total + 1):
		var is_flag := flow != null and flow.is_flag_wave(wave)
		_wave_plan.append(manager.level.decorate_wave(
			ZombieWaves.build_wave(_registries, _allowed,
				manager.level.adventure_level, manager.round_index,
				wave, is_flag, total, _rng,
				manager.level.zombie_points_multiplier,
				manager.level.respect_zombie_first_wave,
				{
					"absolute_wave_index": stage * total + wave,
					"survival_points": true,
					"allow_missing_fill": not endless,
					"mini_boss": manager.level.is_mini_boss,
					"final_boss": manager.level.is_final_boss,
					"flag_wave_plain": manager.level.flag_wave_spawns_plain_zombies,
				}),
			wave, total, manager.round_index))


func _on_wave_started(wave: int, total: int, is_flag: bool) -> void:
	if manager == null or not is_instance_valid(manager):
		return
	var ids: Array[StringName] = []
	if wave >= 1 and wave <= _wave_plan.size():
		ids.assign(_wave_plan[wave - 1])
	else:
		## 预生成失败 / 外部手工加波时退回现算，宁可出怪也不要静默少一波
		ids = ZombieWaves.build_wave(_registries, _allowed,
			manager.level.adventure_level, manager.round_index,
			wave, is_flag, total, _rng,
			manager.level.zombie_points_multiplier,
			manager.level.respect_zombie_first_wave,
			{"mini_boss": manager.level.is_mini_boss, "final_boss": manager.level.is_final_boss,
				"flag_wave_plain": manager.level.flag_wave_spawns_plain_zombies})
		ids = manager.level.decorate_wave(ids, wave, total, manager.round_index)
	manager.level.spawn_wave_zombies(self, ids, wave, is_flag)
#endregion


#region 内部：选行
## 挑一条这一只僵尸能走的行（原版 `Board::PickRowForNewZombie()`）
##
## 可用行按「丢车保护」加权随机：刚丢车的行权重降到 0.01，下一波 0.5，
## 再往后恢复 1.0（原版 `mWaveRowGotLawnMowered` 的口径）。
## 一行都挑不出来时退回全部行 —— 宁可放在不合地形的行，
## 也不要「本波少了一只」把清场判定拖住。
func _pick_lane(zombie_id: StringName, wave_number: int) -> int:
	var rows := manager.get_row_count()
	if rows <= 0:
		return 0
	var map := manager.get_map()
	var wave_index := maxi(wave_number - 1, 0)
	## 钉耙拉客：还空着的耙子优先拉一只「这一行放得下」的僵尸过去
	## （原版 `PickRowForNewZombie()` 先判 `GRIDITEM_STATE_RAKE_ATTRACTING`）
	var rake := manager.get_rake()
	if rake != null and rake.state == Rake.State.ATTRACTING \
			and _row_allows(zombie_id, rake.lane, wave_index, map, rows) and rake.attract():
		return rake.lane
	var candidates: Array[int] = []
	for row in range(rows):
		## 1-1 首周目只有中间一行铺了草皮，僵尸也只能从这一行来
		if map != null and not map.can_use_row(row):
			continue
		if _row_allows(zombie_id, row, wave_index, map, rows):
			candidates.append(row)
	if candidates.is_empty():
		for row in range(rows):
			if map == null or map.can_use_row(row):
				candidates.append(row)
	if candidates.is_empty():
		candidates.append(0)
	return _weighted_pick(candidates, wave_number)


## 原版 `PickRowForNewZombie()` 的丢车保护：
## `waves_mowered = theWave - mWaveRowGotLawnMowered[row]`，≤1 → 0.01、==2 → 0.5、其余 1.0
func _mower_row_weight(row: int, wave_number: int) -> float:
	var triggered_wave := manager.get_mower_triggered_wave(row)
	if triggered_wave < 0:
		return 1.0
	var waves_since := wave_number - triggered_wave
	if waves_since <= 1:
		return 0.01
	if waves_since == 2:
		return 0.5
	return 1.0


func _weighted_pick(candidates: Array[int], wave_number: int) -> int:
	var weights: Array[float] = []
	var total := 0.0
	for row: int in candidates:
		var weight := _mower_row_weight(row, wave_number)
		weights.append(weight)
		total += weight
	if total <= 0.0:
		return candidates[_rng.randi_range(0, candidates.size() - 1)]
	var pick := _rng.randf_range(0.0, total)
	var accumulated := 0.0
	for i in range(candidates.size()):
		accumulated += weights[i]
		if pick <= accumulated:
			return candidates[i]
	return candidates[candidates.size() - 1]


## 这一行放不放得下这种僵尸（原版 `Board::RowCanHaveZombieType()`）
func _row_allows(zombie_id: StringName, row: int, wave_index: int,
		map: BattleMap, rows: int) -> bool:
	var in_pool := map != null and map.is_pool_row(row)
	if in_pool:
		## 泳池行只收能进水的；前 5 波只收潜水 / 海豚这类纯水生
		if not ZombieWaves.can_enter_pool(zombie_id):
			return false
		if wave_index < FIRST_POOL_SAFE_WAVES and not ZombieWaves.is_pool_only(zombie_id):
			return false
	elif ZombieWaves.is_pool_only(zombie_id):
		return false
	## 原版 `Board::RowCanHaveZombieType()`：雪橇车只出在已经有冰道的行
	if zombie_id == &"pvz:bobsled" \
			and (map == null or map.get_ice_min_x(row) >= IceTrail.NO_ICE_X):
		return false
	if map != null and map.is_roof_stage() and not ZombieWaves.can_walk_roof(zombie_id):
		return false
	## 非泳池关的舞王要保证上下两行能站伴舞，只落中间行
	if zombie_id == &"pvz:dancer" and (map == null or not map.is_pool_stage()):
		return row > 0 and row < rows - 1
	return true
#endregion

