class_name SeeingStarsOutline
extends Node2D
## 「观星」的星星轮廓虚影层（原版 `Challenge::DrawArtChallenge()`）：
## 给每个还没种上目标植物的轮廓点摆一棵**半透明、不动的植物虚影**，标出「这里要种它」。
##
## 只画、不判（「算不算达标」由关卡脚本的判定函数回答，见 `minigame_07_seeing_stars.gd`），
## 与 Dream 的 `CellStarOverlay` 同分工：一层只认「格子 + 植物 id + 达标判定」三样输入，
## 换图案 / 换植物不用改这里。
##
## 原版是每帧 `Plant::DrawSeedType(SEED_STARFRUIT, x, y, 100)` —— 白色半透明（alpha 100/255），
## 画的是这株植物的**静态姿势**，有植物站在那一格了就先不画。本类照抄这三条：
##   · 虚影 = 该植物的待机动画定格（`PlantAnimator.setup()` 自带，与卡面同一份）；
##   · alpha 0.39 左右（100/255）；
##   · 格子被占（任意一株，不分层）就藏起来。
##
## 增删都由本类自己来：退出场景树时把虚影一起带走，宿主不必记着清。

## 虚影透明度（原版 `DrawSeedType(..., 255, 255, 255, 100)` 的 alpha）
const GHOST_ALPHA := 100.0 / 255.0
## 虚影画的层级：比小推车 / 墓碑高一层、比植物（+10）低一层，压在草皮上
const GHOST_Z_OFFSET := 2
## 多久重算一次「这一格有没有植物」（秒）：虚影只是个提示，0.1 秒的延迟看不出来
const REFRESH_STEP := 0.1

## 本层要标的格子（`Vector2i(x = 列, y = 行)`，与 `BattleMap.get_cell_at()` 同序）
var _cells: Array[Vector2i] = []
## 目标植物 id（虚影画的就是它）
var _plant_id: StringName = &""
## 这一格算不算已经被目标植物占上的判定（由关卡脚本传进来）
var _is_filled := Callable()
## 战斗管理器（取地图落点 / 查格子占用）
var _manager: BattleManager = null
## 每个格子对应的虚影节点（与 `_cells` 同序）
var _ghosts: Array[PlantAnimator] = []
var _refresh_left := 0.0


## 装配：一次给齐格子、植物 id、达标判定（**调用方负责 `add_child()`**）
##
## [param cells] 轮廓点；越界的格子直接丢掉（不猜，宁可少画一格）。
## [param is_filled] `func(cell: Vector2i) -> bool`，true = 这一格已经种好了、虚影该收。
func setup(manager: BattleManager, cells: Array[Vector2i], plant_id: StringName,
		is_filled: Callable) -> void:
	_manager = manager
	_cells = cells.duplicate()
	_plant_id = plant_id
	_is_filled = is_filled
	_build_ghosts()


func _ready() -> void:
	_refresh()


func _process(delta: float) -> void:
	_refresh_left -= delta
	if _refresh_left > 0.0:
		return
	_refresh_left = REFRESH_STEP
	_refresh()


## 按格子建虚影：位置照植物的落点（`BattleMap.get_plant_anchor()`），层级按行
func _build_ghosts() -> void:
	_ghosts.clear()
	if _manager == null or _manager.get_map() == null:
		return
	var map := _manager.get_map()
	var rows := _manager.get_row_count()
	for cell: Vector2i in _cells:
		if cell.x < 0 or cell.x >= BattleManager.PLANT_COLUMNS or cell.y < 0 or cell.y >= rows:
			Log.warn("观星：轮廓点越界，已跳过 %s" % str(cell))
			continue
		var ghost := PlantRegistry.create_animator(ModLoader.registries, _plant_id)
		if ghost == null:
			continue
		ghost.name = "StarGhost_%d_%d" % [cell.y, cell.x]
		ghost.position = map.get_plant_anchor(cell.x, cell.y)
		ghost.z_index = cell.y * Entity.Z_INDEX_STEP + GHOST_Z_OFFSET
		ghost.modulate.a = GHOST_ALPHA
		add_child(ghost)
		_ghosts.append(ghost)


## 重算每个虚影显不显示（有植物站在这一格 = 收起来）
func _refresh() -> void:
	if _manager == null:
		return
	for index in range(mini(_ghosts.size(), _cells.size())):
		var ghost := _ghosts[index]
		if ghost == null or not is_instance_valid(ghost):
			continue
		ghost.visible = not _is_cell_occupied(_cells[index])


## 这一格现在有没有植物（任意一株；原版判的是「这一格有没有东西站着」）
func _is_cell_occupied(cell: Vector2i) -> bool:
	if _manager == null:
		return false
	if _is_filled.is_valid() and bool(_is_filled.call(cell)):
		return true
	return not _manager.get_plants_at(cell.y, cell.x).is_empty()
