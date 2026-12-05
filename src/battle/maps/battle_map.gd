class_name BattleMap
extends Control
## 一张战斗地图（原版 `Board` 的「场景」部分）：底图 + 草坪几何 + 专属表现层。
##
## **一图一场景**（`src/battle/maps/` 下六个 `.tscn`）。为什么不是一份数据拼出来的：
## 原版每张地图的草坪几何本来就不同 —— 前院 5 行、格子 80x100；后院 / 浓雾 6 行、
## 格子 80x85（第 3、4 行是水）；屋顶 5 行、格子 80x85 且越往左越高（斜坡）。
## 把差异写进各自的场景，战斗场景只负责实例化，不再按 id 拼分支。
##
## 几何口径照原版 `GameConstants.h` + `Board::GridToPixelX()` / `GridToPixelY()`：
##   x = col * 80 + LAWN_XMIN(40)
##   前院：      y = row * 100 + LAWN_YMIN(80)
##   6 行 / 屋顶：y = row * 85  + LAWN_YMIN(80)（屋顶再 -10）
##   屋顶 col < 5：y += (5 - col) * 20
##
## 四层，从下往上：
##   `Background` 底图（1:1 画在棋盘左沿再往左 [constant BACKGROUND_OFFSET_X]）；
##   `Terrain`    地形表现（泳池水面这类画在实体下面的东西），坐标 = 原版 800x600 棋盘；
##   `Lawn`       战场层（植物 / 僵尸 / 小推车 / 掉落物），坐标同上，由后续战场层生成；
##   `Effects`    天气层（浓雾 / 雨雪），盖满整个视口。
## 内部一律用原版 800x600 坐标，不要去量拉伸后的像素。
##
## 视口尺寸变化（改屏幕比例 / 全屏）→ `relayout()` 重算底图居中偏移，
## HUD 侧由宿主监听同一个信号再摆一次（见 `docs/模块/战斗.md`）。

## 原版棋盘尺寸（`GameConstants.h` 的 `BOARD_WIDTH` / `BOARD_HEIGHT`）
const BOARD_SIZE := Vector2(800.0, 600.0)
## 草坪左上角起点（原版 `LAWN_XMIN` / `LAWN_YMIN`）
const LAWN_XMIN := 40.0
const LAWN_YMIN := 80.0
## 底图相对棋盘左沿的偏移（参数仓库里的底图是 1400x600 宽屏图 = 棋盘 800 + 左右各 300 场景）
##
## 原版 `Board::Draw` 把底图 `DrawImageF(aBgImage, -BOARD_OFFSET + WIDESCREEN_OFFSETX, ...)` 画，
## `BOARD_OFFSET = 220`。实测底图 `background1.jpg` 草坪左沿在像素 253、棋盘 `LAWN_XMIN = 40`，
## 差 213 —— 与 220 相差 7px（草叶装饰的边缘），取原版 220。
const BACKGROUND_OFFSET_X := 220.0
## 屋顶斜面：向左每列抬高 20（原版 `GridToPixelY()` 的 `aSlopeOffset`）
const ROOF_SLOPE_STEP := 20.0
## 屋顶整行上移（原版 `theGridY * 85 + aSlopeOffset + LAWN_YMIN - 10`）
const ROOF_Y_OFFSET := -10.0
## 原版 `HIGH_GROUND_HEIGHT`：坡道格（屋顶第 6~9 列）整格上移 30
const HIGH_GROUND_HEIGHT := 30.0
## 草坪列数（原版 9 列：x = 40 + col * 80，第 9 列右沿 = 760）
const COLUMNS := 9

## 行数（前院 / 屋顶 5，后院 / 浓雾 6）
@export var rows: int = 5
## 格子宽（原版固定 80）
@export var cell_width: float = 80.0
## 格子高（前院 100；6 行场景与屋顶 85）
@export var cell_height: float = 100.0
## 屋顶是否走斜坡公式（只有两张屋顶地图为 true）
@export var roof_slope: bool = false
## 水道行号（泳池 / 浓雾是 [2, 3]；其余空）
@export var pool_rows: Array[int] = []

@onready var background: TextureRect = $Background
@onready var terrain: Control = $Terrain
@onready var lawn: Control = $Lawn
@onready var effects: Control = $Effects

## 底图左上角在视口里的位置（800x600 底图在 1066x600 视口里是 (133, 0)）
var _origin := Vector2.ZERO


func _ready() -> void:
	relayout()
	get_viewport().size_changed.connect(relayout)


#region 布局
## 重算棋盘原点：800x600 在视口里居中（4:3 = (0,0)，16:9 的 1066x600 = (133,0)），
## 底图按 1:1 画在棋盘左沿再往左 [constant BACKGROUND_OFFSET_X]
func relayout() -> void:
	var view := size
	if view.x <= 0.0 or view.y <= 0.0:
		view = get_viewport_rect().size
	_origin = Vector2((view.x - BOARD_SIZE.x) * 0.5, (view.y - BOARD_SIZE.y) * 0.5)
	if background != null:
		background.position = _origin - Vector2(BACKGROUND_OFFSET_X, 0.0)
		var texture := background.texture
		if texture != null:
			background.size = texture.get_size()
	_place_layer(terrain)
	_place_layer(lawn)
	## 天气层盖满整个视口（浓雾要罩住两侧的场景，不只棋盘）
	if effects != null:
		effects.position = Vector2.ZERO
		effects.size = view


## 把草坪层摆到原版棋盘的位置上（内部坐标 = 原版 800x600）
func _place_layer(layer: Control) -> void:
	if layer == null:
		return
	layer.position = _origin
	layer.size = BOARD_SIZE


## 底图左上角在视口里的位置（HUD 与后续战场层按它对齐）
func get_battle_origin() -> Vector2:
	return _origin


## 原版棋盘矩形（视口坐标）
func get_board_rect() -> Rect2:
	return Rect2(_origin, BOARD_SIZE)
#endregion


#region 几何（原版 `GridToPixelX()` / `GridToPixelY()`）
## 格子左上角（`Lawn` 内坐标，与底图同一套 800x600 坐标）
func grid_to_pixel(grid_col: int, grid_row: int) -> Vector2:
	var x := float(grid_col) * cell_width + LAWN_XMIN
	var y := float(grid_row) * cell_height + LAWN_YMIN
	if roof_slope:
		y += ROOF_Y_OFFSET
		if grid_col < 5:
			y += float(5 - grid_col) * ROOF_SLOPE_STEP
	return Vector2(x, y)


## 整格矩形（种植 / 命中判定用）
func get_cell_rect(grid_col: int, grid_row: int) -> Rect2:
	return Rect2(grid_to_pixel(grid_col, grid_row), Vector2(cell_width, cell_height))


## 这一行是不是水道（原版 `Plant::IsAquatic()` 的落位判据）
func is_pool_row(grid_row: int) -> bool:
	return pool_rows.has(grid_row)


## 这一格的「格子中心」（植物落位常用）
func get_cell_center(grid_col: int, grid_row: int) -> Vector2:
	var cell := get_cell_rect(grid_col, grid_row)
	return cell.position + cell.size * 0.5


## 鼠标点（视口 / 画布坐标）落在哪一格：返回 (列, 行)，点不在草坪上返回 (-1, -1)
##
## 逐格判矩形而不是套公式反推：屋顶斜面每列的高度不同，反推要分情况；
## 9×6 格最多 54 次判矩形，点在草坪之外的点击本来就该走这条慢路径。
func get_cell_at(point: Vector2) -> Vector2i:
	var local := point - get_battle_origin()
	for row in rows:
		for col in COLUMNS:
			if get_cell_rect(col, row).has_point(local):
				return Vector2i(col, row)
	return Vector2i(-1, -1)
#endregion


#region 装配
## 套一份场景数据：目前只取整张底图的染色（月夜屋顶用「屋顶底图 + 压暗偏蓝」顶上）
func apply(setting: BattleSceneSetting) -> void:
	if setting == null:
		return
	if background != null:
		background.modulate = setting.color_tint
#endregion
