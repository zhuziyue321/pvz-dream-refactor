extends Node2D
## 观星探针（迷你游戏 7）：真地图里验轮廓点 / 限种 / 虚影层 / 种满判胜。
##
##   godot --headless --path . res://test/seeing_stars_probe.tscn
##
## 不走 BattleScreen（选卡要点击），本节点自己当宿主（只需答 `get_battle_manager()`）：
##   1. 关卡参数：40 波、自定义判胜、波次打完可判负；
##   2. 限种：轮廓点上豌豆 → 拒；轮廓点上星星果 / 南瓜头 → 放行；轮廓点外星星果 → 放行；
##   3. 虚影层：14 棵，种上一格就收一棵；
##   4. 种满 14 格 → `is_custom_victory_met()` 变 true（流程据此结算）。

const LEVEL_ID := &"pvz:minigame_07_seeing_stars"
const PEA := &"pvz:peashooter"
const STAR_FRUIT := &"pvz:starfruit"
const PUMPKIN := &"pvz:pumpkin"

var _manager: BattleManager = null
## 故意不标类型：探针要读关卡脚本里的常量 `STAR_CELLS`，静态类型 `BattleLevel` 上没有它
var _level = null


## 宿主口子：关卡判胜 / 虚影层靠它拿战斗管理器
func get_battle_manager() -> BattleManager:
	return _manager


## 宿主口子：`fast_hint()` 落到这里（headless 不画，只收着）
func show_tutorial_hint_fast(_text: String) -> void:
	pass


## 宿主口子：流程取消判定（本探针不跑流程，恒 false）
func is_flow_cancelled() -> bool:
	return false


func _ready() -> void:
	_level = BattleLevels.create(ModLoader.registries, LEVEL_ID)
	if _level == null:
		Log.error("PROBE 观星关卡取不到")
		get_tree().quit(1)
		return
	var scene := BattleScenes.find(ModLoader.registries, _level.scene_id)
	_manager = BattleManager.new()
	_manager.name = "BattleManager"
	add_child(_manager)
	if not _manager.setup(_level, scene, 1, ModLoader.registries):
		Log.error("PROBE 战斗管理器装配失败")
		get_tree().quit(1)
		return
	_level.bind_host(self)
	Log.info("PROBE level=%s waves=%d custom_win=%s lose_on_clear=%s rows=%d"
		% [String(_level.level_id), _level.get_wave_count(1), str(_level.has_custom_victory()),
			str(_level.loses_when_waves_cleared()), _manager.get_row_count()])
	_check_preselected()
	_check_plant_limits()
	await _check_outline()
	await _check_victory()
	_check_flow()
	Log.info("PROBE done")
	get_tree().quit()


## 选卡预选：星星果必须在
func _check_preselected() -> void:
	var cards: Array[CardDef] = _level.get_preselected_cards(ModLoader.registries)
	var ids: Array[StringName] = []
	for card: CardDef in cards:
		ids.append(card.plant_id)
	Log.info("PROBE preselected=%s ok=%s" % [str(ids), str(ids.has(STAR_FRUIT))])


## 限种：轮廓点只收星星果 / 南瓜头；轮廓点外不挡
func _check_plant_limits() -> void:
	var pea: PlantDef = PlantRegistry.find(ModLoader.registries, PEA)
	var star: PlantDef = PlantRegistry.find(ModLoader.registries, STAR_FRUIT)
	var pumpkin: PlantDef = PlantRegistry.find(ModLoader.registries, PUMPKIN)
	var star_cell: Vector2i = _level.STAR_CELLS[0]
	var star_reason_pea: String = _level.get_cell_plant_reject_reason(pea, star_cell.y, star_cell.x)
	var star_reason_star: String = _level.get_cell_plant_reject_reason(star, star_cell.y, star_cell.x)
	var star_reason_pumpkin: String = _level.get_cell_plant_reject_reason(pumpkin, star_cell.y, star_cell.x)
	## (0, 0) 不在星星上（第 0 行只有第 3 列）
	var outside_reason_star: String = _level.get_cell_plant_reject_reason(star, 0, 0)
	Log.info("PROBE limit star_cell(pea=%s star=%s pumpkin=%s) outside(star=%s)"
		% [star_reason_pea, star_reason_star, star_reason_pumpkin, outside_reason_star])
	var ok: bool = not star_reason_pea.is_empty() and star_reason_star.is_empty() \
		and star_reason_pumpkin.is_empty() and outside_reason_star.is_empty()
	Log.info("PROBE limit ok=%s" % str(ok))


## 虚影层：14 棵；种上一格就收一棵
func _check_outline() -> void:
	_level._spawn_outline(self)
	var outline: Node = _manager.get_battlefield().get_node_or_null("SeeingStarsOutline")
	if outline == null:
		Log.error("PROBE 虚影层没有挂上")
		return
	var ghosts := 0
	var visible := 0
	for child: Node in outline.get_children():
		if child is PlantAnimator:
			ghosts += 1
			if (child as PlantAnimator).visible:
				visible += 1
	Log.info("PROBE outline ghosts=%d visible=%d" % [ghosts, visible])
	var planted: Plant = _manager.spawn_plant_at(STAR_FRUIT, _level.STAR_CELLS[0].y, _level.STAR_CELLS[0].x)
	await get_tree().create_timer(0.3).timeout
	var hidden := 0
	for child: Node in outline.get_children():
		if child is PlantAnimator and not (child as PlantAnimator).visible:
			hidden += 1
	Log.info("PROBE outline planted=%s hidden=%d/%d"
		% [str(planted != null), hidden, ghosts])


## 种满：`is_custom_victory_met()` 前 false 后 true
func _check_victory() -> void:
	var before: bool = _level.is_custom_victory_met()
	for cell: Vector2i in _level.STAR_CELLS:
		if _level.is_star_cell_planted(_manager, cell):
			continue
		_manager.spawn_plant_at(STAR_FRUIT, cell.y, cell.x)
	await get_tree().create_timer(0.3).timeout
	var after: bool = _level.is_custom_victory_met()
	Log.info("PROBE victory before=%s after=%s unplanted=%d"
		% [str(before), str(after), _level.get_unplanted_count()])


## 流程接线：`configure_flow()` 把自定义判胜灌进 `BattleFlow`，达标那一刻 `advance()` 就判胜
func _check_flow() -> void:
	var scene := BattleScenes.find(ModLoader.registries, _level.scene_id)
	var flow: BattleFlow = BattleFlows.create(ModLoader.registries, _level.flow_id)
	_level.configure_flow(flow, scene, 1)
	Log.info("PROBE flow wired provider=%s lose_on_clear=%s waves=%d"
		% [str(flow.victory_provider.is_valid()), str(flow.lose_on_waves_cleared), flow.wave_count])
	flow.start_battle()
	flow.advance(0.2)
	Log.info("PROBE flow phase=%d (WIN=%d LOSE=%d)"
		% [int(flow.phase), int(BattleFlow.Phase.WIN), int(BattleFlow.Phase.LOSE)])
	_check_lose_flow()


## 流程判负接线：波次打完、自定义目标没达成 → LOSE（观星 40 波没种满）
func _check_lose_flow() -> void:
	var scene := BattleScenes.find(ModLoader.registries, _level.scene_id)
	var flow: BattleFlow = BattleFlows.create(ModLoader.registries, _level.flow_id)
	flow.setup(scene, 0, 1, 40, 1.0)
	flow.victory_provider = func() -> bool: return false
	flow.lose_on_waves_cleared = true
	flow.start_battle()
	flow.all_waves_are_spawned = true
	flow.notify_battle_cleared()
	Log.info("PROBE lose-flow phase=%d (LOSE=%d)"
		% [int(flow.phase), int(BattleFlow.Phase.LOSE)])
