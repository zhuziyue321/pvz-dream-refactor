class_name OperationHintOverlay
extends Node2D
## 手持物的「可操作位置」提示：在每一格上画四个绿色 L 形角，围成一个会呼吸的方框。
##
## 只在手持 [HeldItem] 且设置里打开「操作提示」（`GameplaySettings.is_operation_hint()`）时出现。
## 拿 / 放自己订阅 `HandSystem.item_taken` / `item_cleared`，宿主不用在每个入口喊一遍。
## 哪些格子画框由 [member HeldItem.hint_filter] 决定（留空 = 不画）：
##   · 植物卡 → `BattleManager.get_place_reject_reason()` 为空（坚果保龄球关走
##     `get_bowling_launch_reject_reason()`，此时能点的是一整行，框就落在前三列）；
##   · 铲子   → 这一格有植物。
## 判定直接复用点击时的只读校验，所以「框在的地方点了真能操作」，提示和结果不会打架。
##
## 层级：挂 `BattleMap.get_terrain()`（地形层）的末尾 —— 压在泳池水面上，但让给
## `Lawn` 里的植物 / 僵尸 / 小推车（框线画在格子边缘，被叶片盖住一点也不影响判断）。
## 坐标 = 原版 800x600 棋盘坐标，与 `BattleMap.get_cell_rect()` 同一套。
##
## 呼吸：`_phase` 累加秒数，方框按 `1 + PULSE_SCALE * sin()` 以格子中心缩放，
## 一个周期「扩大 → 缩小」一次。可操作格子每 `REFRESH_INTERVAL` 秒重算一次
## （铲子关里植物被吃掉、太阳变化都会让结果变），不必每帧跑 54 次判定。

## 框线颜色（亮绿，压在草坪上仍看得清）
const HINT_COLOR := Color(0.35, 0.95, 0.3, 0.95)
## 线宽（棋盘 800x600 口径；草坪上要够厚才看得清）
const LINE_WIDTH := 5.0
## 每个角的边长
const CORNER_LENGTH := 20.0
## 框相对格子矩形的内缩（不压到相邻格）
const INSET := 5.0
## 呼吸幅度（± 比例）与周期（秒）
const PULSE_SCALE := 0.06
const PULSE_PERIOD := 1.4
## 重算可操作格子的间隔（秒）
const REFRESH_INTERVAL := 0.2

## 本场战斗的管理器（问它格子能不能操作）
var _manager: BattleManager = null
## 手持物系统（订阅拿 / 放；任何手持物进来都按它自己的 `hint_filter` 画）
var _hand: HandSystem = null
## 本关地图（格子几何直接问它）
var _map: BattleMap = null
## 当前手持物（null = 收起）
var _item: HeldItem = null
## 要画框的格子（`Vector2i(col, row)`）
var _cells: Array[Vector2i] = []
## 呼吸相位（秒）
var _phase := 0.0
## 距下次重算格子的秒数
var _refresh_accum := 0.0


## 装配：接上管理器与手持物系统（要求管理器的地图已就绪）；失败返回 false（已打日志）
func setup(manager: BattleManager, hand: HandSystem) -> bool:
	if manager == null or manager.get_map() == null:
		Log.error("操作提示：管理器或地图为空，提示不可用")
		return false
	if hand == null:
		Log.error("操作提示：手持物系统为空，提示不可用")
		return false
	_manager = manager
	_hand = hand
	_map = manager.get_map()
	## 订阅拿 / 放：宿主（含模组）建的任何 `HeldItem` 都自动纳入，不用每个入口再喊一遍
	_hand.item_taken.connect(_on_item_taken)
	_hand.item_cleared.connect(_on_item_cleared)
	visible = false
	set_process(false)
	return true


## 换成某件手持物（`null` 等于收起）；没有 `hint_filter` 的东西不画
func show_for(item: HeldItem) -> void:
	_item = item
	_phase = 0.0
	_refresh_accum = 0.0
	_refresh_cells()
	set_process(item != null)
	_apply_visibility()


## 收起提示（放下手持物 / 换手 / 离开战斗）
func clear() -> void:
	_item = null
	_cells.clear()
	visible = false
	set_process(false)


## 现在是不是真的画着框（测试 / 探针用）
func is_showing() -> bool:
	return visible and not _cells.is_empty()


func _on_item_taken(item: HeldItem) -> void:
	show_for(item)


func _on_item_cleared(_previous: HeldItem) -> void:
	clear()


func _process(delta: float) -> void:
	if _item == null:
		return
	## 设置关掉时立刻收框；再打开会从当前手持物继续画（不必重新拿起）
	if not GameplaySettings.is_operation_hint():
		visible = false
		return
	_phase += delta
	_refresh_accum += delta
	if _refresh_accum >= REFRESH_INTERVAL:
		_refresh_accum = 0.0
		_refresh_cells()
	_apply_visibility()
	if visible:
		queue_redraw()


## 每个 L 角都画成「缺口框」：两条边在格角处相接，另外两端各留一段空
func _draw() -> void:
	if _map == null:
		return
	var pulse := 1.0 + PULSE_SCALE * sin(_phase * TAU / PULSE_PERIOD)
	for cell: Vector2i in _cells:
		_draw_cell_frame(_map.get_cell_rect(cell.x, cell.y), pulse)


## 一格：内缩 + 呼吸缩放后画四个 L 角
func _draw_cell_frame(cell_rect: Rect2, pulse: float) -> void:
	var inner := cell_rect.grow(-INSET)
	var center := inner.get_center()
	var half := inner.size * 0.5 * pulse
	var x0 := center.x - half.x
	var x1 := center.x + half.x
	var y0 := center.y - half.y
	var y1 := center.y + half.y
	## 角不能长过半格，屋顶 / 窄格上也不会连成一整条边
	var arm := minf(CORNER_LENGTH, minf(half.x, half.y) * 0.9)
	_draw_corner(Vector2(x0, y0 + arm), Vector2(x0, y0), Vector2(x0 + arm, y0))
	_draw_corner(Vector2(x1 - arm, y0), Vector2(x1, y0), Vector2(x1, y0 + arm))
	_draw_corner(Vector2(x1, y1 - arm), Vector2(x1, y1), Vector2(x1 - arm, y1))
	_draw_corner(Vector2(x0 + arm, y1), Vector2(x0, y1), Vector2(x0, y1 - arm))


func _draw_corner(a: Vector2, corner: Vector2, b: Vector2) -> void:
	draw_polyline(PackedVector2Array([a, corner, b]), HINT_COLOR, LINE_WIDTH, true)


## 按当前手持物 / 设置决定显不显示（格子为空时也不显示）
func _apply_visibility() -> void:
	visible = not _cells.is_empty() and GameplaySettings.is_operation_hint()


## 重算可操作格子：逐格问手持物自己的判定（只读，不改任何战斗状态）
func _refresh_cells() -> void:
	_cells.clear()
	if _item == null or _map == null or not _item.hint_filter.is_valid():
		return
	for row in _map.rows:
		for col in BattleMap.COLUMNS:
			var cell := Vector2i(col, row)
			if bool(_item.hint_filter.call(cell)):
				_cells.append(cell)
