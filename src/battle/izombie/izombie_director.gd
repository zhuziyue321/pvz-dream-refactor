class_name IzombieDirector
extends BattleMode
## 我是僵尸（I, Zombie）解谜关：植物纸板盘 / 5 颗脑子 / 放僵尸吃脑 / 一轮吃完判胜 / 无尽换轮。
##
## 这一整套（含原版 `Challenge::IZombieInitLevel()` / `CanPlantAt()` / `IZombiePlantDropRemainingSun()`）
## 只有益智关会走到，所以按项目规范整体搬成一个模式节点：`battle_screen` 只留
## `run_izombie_battle()` 一行转发，`battle_manager` 不再认识「我是僵尸」的摆放规则，
## `plant` 也不再带纸板剪影字段。
##
## 植物盘条目（`BattleLevel.izombie_layout` / `get_izombie_layout()`）：
##   · 定点：`{"plant": &"pvz:sunflower", "col": 3, "row": 2}`；
##   · 随机：`{"plant": &"pvz:peashooter", "count": 6, "row": 3}`（`row` 省略 = 任意行）；
##   · `"right_only": true`：坚果 / 火炬树桩之类只落最右 3 列（原版 `IZombiePlacePlants()`）。
##
## 原版每关植物总数刚好铺满 `植物列 × 5` 格；这里多退少补：少了用豌豆补，多了丢弃并告警。

const DEFAULT_FILLER := &"pvz:peashooter"
## 坚果 / 火炬树桩的活动范围（原版 `IZombiePlacePlants()` 的 `aColumns - 3` 起）
const RIGHT_ONLY_COLUMNS := 3
## 纸板剪影的棕褐色（原版 `IZombieDrawPlant()` 的四层剪影，这里用 `modulate` 近似）
const PAPER_TINT := Color(0.88, 0.74, 0.56, 1.0)
## 向日葵每掉 40 血掉一颗阳光（原版 `IZombiePlantDropRemainingSun()`）
const SUN_PER_HEALTH := 40
## 死局判定：没僵尸 + 买不起最便宜的卡，持续这么久就按「僵尸进屋」判负
const STUCK_SECONDS := 4.0
## 无尽换轮的停顿（原版 `mNextSurvivalStageCounter = 500` 的一半，留 1 秒看得清）
const ROUND_GAP_SECONDS := 1.0

var _rng := RandomNumberGenerator.new()
## 纸板植物：实例 id → true（伤害 / 死亡回调只认这些）
var _paper: Dictionary = {}


func setup(battle_manager: BattleManager, host_node: Node, level_def: BattleLevel) -> bool:
	if level_def == null:
		Log.error("我是僵尸导演：关卡为空，导演不可用")
		return false
	if not setup_mode(battle_manager, level_def, host_node):
		return false
	_rng.randomize()
	if ModLoader.events != null:
		ModLoader.events.subscribe(CoreEvents.ENTITY_DAMAGED, _on_plant_damaged, 0, self)
	return true


func _exit_tree() -> void:
	if ModLoader.events != null:
		ModLoader.events.unsubscribe_owner(self)


#region 整关流程
## 摆盘 → 放 5 颗脑子 → 玩家放僵尸吃脑 → 普通关吃完判胜 / 无尽关换轮
##
## 原版解谜没有波次、没有小推车：僵尸走进房子不判负，只从场上消失（见
## `BattleManager._on_zombie_reached_house()`），输只有一种可能——阳光花光且一只僵尸都放不出。
func run_battle(endless: bool = false) -> void:
	start_flow_if_idle()
	var stage := 0
	while true:
		if is_battle_over():
			return
		if not start_round(stage):
			return
		if endless and stage > 0:
			hint("第 %d 轮" % (stage + 1))
		else:
			hint("我是僵尸：吃掉所有脑子！")
		await _wait_round()
		if is_battle_over() or flow_is_lost():
			return
		if not endless:
			finish_flow()
			return
		stage += 1
		if level != null:
			level.on_izombie_round_cleared(stage)
		hint("第 %d 轮完成！" % stage)
		await wait(ROUND_GAP_SECONDS)


## 等这一轮 5 颗脑子吃完；输 / 退出也立刻返回，别把流程挂死
##
## 死局兜底：场上没有僵尸、阳光又买不起最便宜的一张卡，且持续 [constant STUCK_SECONDS]
## （留时间捡场上已经掉的太阳），按「僵尸进屋」判负。原版解谜也是这样收场。
func _wait_round() -> void:
	var stuck_since := -1
	while true:
		if is_battle_over():
			return
		if is_round_cleared() or flow_is_lost():
			return
		if flow_is_running() and _is_stuck():
			if stuck_since < 0:
				stuck_since = Time.get_ticks_msec()
			elif Time.get_ticks_msec() - stuck_since >= int(STUCK_SECONDS * 1000.0):
				hint("没有阳光了……")
				get_flow().notify_house_reached()
				return
		else:
			stuck_since = -1
		await get_tree().process_frame


## 死局：没有活僵尸，阳光又买不起卡槽里最便宜的一张
func _is_stuck() -> bool:
	if manager == null:
		return false
	var seed_bank := manager.seed_bank
	if seed_bank == null:
		return false
	if not manager.get_zombies().is_empty():
		return false
	var cheapest := 1 << 30
	for index in seed_bank.get_count():
		var card := seed_bank.get_card(index)
		if card != null:
			cheapest = mini(cheapest, card.sun_cost)
	if cheapest == 1 << 30:
		return true
	return seed_bank.sun < cheapest
#endregion


#region 轮次
## 开一轮：清场 → 摆植物盘 → 五行各放一颗脑子
func start_round(stage: int = 0) -> bool:
	if manager == null or level == null:
		return false
	clear_field()
	_place_layout(level.get_izombie_layout(stage))
	for lane in manager.get_row_count():
		manager.spawn_brain(lane)
	var plants := manager.get_plants().size()
	var brains := manager.get_brain_count()
	Log.info("我是僵尸：第 %d 轮开局（植物 %d 株 / 脑子 %d 颗）" % [stage + 1, plants, brains])
	return brains > 0


## 这一轮是否吃完（脑子全没了）
func is_round_cleared() -> bool:
	return manager == null or manager.get_brain_count() <= 0


## 换轮清场（原版 `PuzzleNextStageClear()`）：不算击杀、不掉战利品
func clear_field() -> void:
	## 换轮清场不算「被吃死」，纸板植物不掉阳光
	for plant: Plant in manager.get_plants():
		if plant != null and is_instance_valid(plant):
			plant.set_death_cause(&"izombie_clear")
			plant.die()
	for zombie: Zombie in manager.get_zombies():
		if zombie != null and is_instance_valid(zombie) and zombie.is_alive():
			zombie.set_death_cause(&"izombie_clear")
			zombie.die()
	_paper.clear()
	manager.clear_brains()
	Log.info("我是僵尸：换轮清场")
#endregion


#region 放僵尸
## 这一点能不能放这张僵尸卡（空串 = 能）
##
## 原版 `Challenge::CanPlantAt()` 的我是僵尸分支：
##   · 蹦极只能投到植物区（`col < aColumns`），用来偷植物；
##   · 其余僵尸只能放在红线右侧（`col >= aColumns`），可以叠在别的僵尸身上。
func reject_reason(card_index: int, lane: int, col: int) -> String:
	if manager == null:
		return "战斗已经结束"
	var seed_bank := manager.seed_bank
	if seed_bank == null:
		return "卡槽不可用"
	var reason := seed_bank.get_reject_reason(card_index)
	if not reason.is_empty():
		return reason
	if lane < 0 or lane >= manager.get_row_count():
		return "这里不能放（行号越界）"
	var map := manager.get_map()
	if map != null and not map.can_use_row(lane):
		return "这一行还没铺草皮"
	if col < 0 or col >= BattleManager.PLANT_COLUMNS:
		return "这里不能放（列号越界）"
	var card := seed_bank.get_card(card_index)
	if card == null or not card.is_zombie():
		return "这张卡不是僵尸"
	var def := ZombieRegistry.find(ModLoader.registries, card.zombie_id)
	if def == null:
		return "这张卡没有对应的僵尸"
	var limit := manager.get_izombie_plant_columns()
	if def.is_bungee():
		if col >= limit:
			return "蹦极僵尸只能投到植物那边"
	else:
		if col < limit:
			return "僵尸只能放在红线右边"
	return ""


## 放一只僵尸（成功返回实体，已扣阳光 / 进冷却）
func place_card(card_index: int, lane: int, col: int) -> Zombie:
	var reason := reject_reason(card_index, lane, col)
	if not reason.is_empty():
		Log.warn("我是僵尸：放僵尸被拒（%d, %d）：%s" % [lane, col, reason])
		return null
	var seed_bank := manager.seed_bank
	var map := manager.get_map()
	if seed_bank == null or map == null:
		return null
	var card := seed_bank.get_card(card_index)
	if card == null:
		return null
	var def := ZombieRegistry.find(ModLoader.registries, card.zombie_id)
	if def == null:
		return null
	var anchor := map.get_plant_anchor(col, lane)
	## 原版 `mPosX = GridToPixelX(theGridX) - 30`（蹦极不挪，直接落在目标列）
	var x := anchor.x - 30.0 if not def.is_bungee() else anchor.x
	var zombie := manager.spawn_summoned_zombie(card.zombie_id, lane, Vector2(x, 0.0), 0)
	if zombie == null:
		return null
	if def.is_bungee():
		zombie.set_izombie_bungee_target(Vector2i(col, lane))
	if not seed_bank.try_use(card_index):
		zombie.queue_free()
		return null
	_apply_zombie_rules(zombie)
	CoreEvents.emit(CoreEvents.CARD_USED, {
		"index": card_index,
		"card_id": card.id,
		"sun_cost": card.sun_cost,
	})
	manager.izombie_zombie_placed.emit(zombie)
	return zombie


## 我是僵尸的僵尸口径（原版 `ZombieInitialize()` 的几个分叉 + 接脑子）
func _apply_zombie_rules(zombie: Zombie) -> void:
	zombie.is_izombie_mode = true
	zombie.brain_target = manager.get_brain_at(zombie.lane)
	zombie.plant_sun_drop_service = Callable(self, "drop_plant_sun")
	## 只有 I, Zombie 关的小鬼是 70 血（普通关 270）
	if zombie.definition != null and zombie.definition.id == &"pvz:imp":
		zombie.override_body_health(70)
	if zombie.definition != null and zombie.definition.is_balloon():
		zombie.configure_izombie_balloon(50.0)
#endregion


#region 植物盘
func _place_layout(layout: Array[Dictionary]) -> void:
	var columns := manager.get_izombie_plant_columns()
	var rows := manager.get_row_count()
	var occupied: Dictionary = {}
	## 先落定点，保证关卡作者写死的关键格一定在
	for entry: Dictionary in layout:
		if not entry.has("col") or not entry.has("row"):
			continue
		var plant_id := StringName(entry.get("plant", &""))
		var col := int(entry.get("col", -1))
		var row := int(entry.get("row", -1))
		if not _is_valid_cell(plant_id, col, row, columns, rows):
			continue
		_spawn_paper_plant(plant_id, row, col)
		occupied[Vector2i(col, row)] = true
	## 再落随机条目；`count` 个空格，尽量铺满
	for entry: Dictionary in layout:
		if entry.has("col") and entry.has("row"):
			continue
		var plant_id := StringName(entry.get("plant", &""))
		var count := int(entry.get("count", 1))
		var row := int(entry.get("row", -1))
		var right_only := bool(entry.get("right_only", false))
		for index in count:
			var cell := _pick_free_cell(occupied, columns, rows, row, right_only)
			if cell.x < 0:
				Log.warn("我是僵尸：植物盘放不下 %s（第 %d 株），条目被丢弃" % [String(plant_id), index + 1])
				break
			_spawn_paper_plant(plant_id, cell.y, cell.x)
			occupied[cell] = true
	## 多退少补：原版每关刚好铺满植物列 × 5 格
	var total := columns * rows
	if occupied.size() < total:
		Log.warn("我是僵尸：植物盘只有 %d/%d 格，空位用 %s 补齐"
			% [occupied.size(), total, String(DEFAULT_FILLER)])
		for row in rows:
			for col in columns:
				var cell := Vector2i(col, row)
				if occupied.has(cell):
					continue
				_spawn_paper_plant(DEFAULT_FILLER, row, col)
				occupied[cell] = true


func _is_valid_cell(plant_id: StringName, col: int, row: int, columns: int, rows: int) -> bool:
	if plant_id == &"" or col < 0 or col >= columns or row < 0 or row >= rows:
		return false
	return manager.get_plant_at(row, col) == null


func _pick_free_cell(occupied: Dictionary, columns: int, rows: int,
		row: int, right_only: bool) -> Vector2i:
	var candidates: Array[Vector2i] = []
	var start_col := maxi(columns - RIGHT_ONLY_COLUMNS, 0) if right_only else 0
	var row_start := row if row >= 0 else 0
	var row_end := row + 1 if row >= 0 else rows
	for lane in range(row_start, mini(row_end, rows)):
		for col in range(start_col, columns):
			var cell := Vector2i(col, lane)
			if occupied.has(cell):
				continue
			if manager.get_plant_at(lane, col) != null:
				continue
			candidates.append(cell)
	if candidates.is_empty():
		return Vector2i(-1, -1)
	return candidates[_rng.randi_range(0, candidates.size() - 1)]


## 摆一株「纸板植物」：原版 `IZombieDrawPlant()` 的棕褐剪影，不产阳光
func _spawn_paper_plant(plant_id: StringName, lane: int, col: int) -> Plant:
	var plant := manager.spawn_plant_at(plant_id, lane, col)
	if plant == null:
		return null
	if plant.animator != null:
		plant.animator.modulate = PAPER_TINT
	_paper[plant.get_instance_id()] = true
	plant.died.connect(_on_paper_plant_died.bind(plant))
	return plant
#endregion


#region 纸板植物掉阳光
## 向日葵每掉 40 血掉一颗阳光（原版 `Zombie::EatPlant()` 的 `IZombiePlantDropRemainingSun()`）
func _on_plant_damaged(damage: Dictionary) -> void:
	var plant := damage.get(DamageKeys.ENTITY) as Plant
	if plant == null or not _paper.has(plant.get_instance_id()):
		return
	if plant.id != &"pvz:sunflower":
		return
	var applied := int(damage.get(DamageKeys.APPLIED, 0))
	if applied <= 0:
		return
	var after := int(damage.get(DamageKeys.HEALTH, plant.get_health()))
	var before := after + applied
	@warning_ignore("integer_division")
	var drops := maxi(before / SUN_PER_HEALTH - maxi(after, 0) / SUN_PER_HEALTH, 0)
	if drops > 0:
		drop_plant_sun(plant, drops)


## 向日葵被吃死时掉剩余阳光（原版 `Die()` 里啃到死那一档 = 1 颗）
func _on_paper_plant_died(plant: Plant) -> void:
	if plant == null or not is_instance_valid(plant):
		return
	_paper.erase(plant.get_instance_id())
	if plant.id != &"pvz:sunflower" or plant.death_cause == &"izombie_clear":
		return
	drop_plant_sun(plant, 1)


## 由 `ZombieEatComponent` 调；位置 / 面值口径同植物产阳光（60x60 框左上角 → 根节点中心）
func drop_plant_sun(plant: Plant, count: int = 1) -> void:
	if plant == null or not is_instance_valid(plant):
		return
	for index in maxi(count, 1):
		CoreEvents.emit(CoreEvents.BATTLE_SUN_SPAWN_REQUESTED, {
			"position": plant.position + Vector2(5.0 * index, 0.0) + Sun.CENTER_OFFSET,
			"value": Sun.DEFAULT_VALUE,
			"scale": 1.0,
			"plant": plant,
		})
#endregion
