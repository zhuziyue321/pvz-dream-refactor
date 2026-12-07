class_name IceTrail
extends Control
## 冰道：照原版 `Board::mIceMinX` / `Board::mIceTimer` + `Board::DrawIce()`。
##
## 一行一条：`mIceMinX` 是最左端（车头铺到哪），`mIceTimer` 是剩余存活 tick（原版 3000 tick = 30 秒）。
## 冰车每帧把 `min(旧值, x + 118)` 写进来，冰道只往左长、不会往右缩；计时器归零时整行冰
## 直接消失并复位到 800（原版 `UpdateIce()` 同口径）。颜色 alpha 在最后 2.55 秒线性淡出
## （`ClampInt(255 * mIceTimer / 10, 0, 255)`）。
##
## 画法与 `DrawIce()` 一致：从 `min_x + 13` 开始铺 `ice.png`（150x72，右沿对齐），
## 左端压一张 `ice_cap.png`（25x72），纵向贴在行底 `grid_to_pixel(8, row).y + 20`。
##
## 未接：冰面闪光粒子（`PARTICLE_ICE_SPARKLE`）与雪橇车压出的细碎反光，差异见
## `docs/模块/关卡3-6~3-9.md` §4。

## 原版 `IMAGE_ICE` / `IMAGE_ICE_CAP`
const ICE_TEXTURE := "res://pak/images/ice.png"
const CAP_TEXTURE := "res://pak/images/ice_cap.png"
## 原版 `BOARD_ICE_START`：没有冰时 `mIceMinX` 的初值（= 棋盘右沿）
const NO_ICE_X := 800.0
## 原版 `DrawIce()` 的 `aPosY = GridToPixelY(8, gridY) + 20`
const ICE_TOP_OFFSET := 20.0
## 原版 `UpdateZamboni()` 把 `mIceTimer` 顶回 3000 tick（100 tick/s）
const ICE_SECONDS := 30.0
## 最后这一段按 alpha 淡出（`mIceTimer / 10` 夹到 0..255 → 2550 tick）
const FADE_SECONDS := 2.55
## 原版从 `mIceMinX + 13` 起画冰面（左边 13px 留给 `ice_cap`）
const ICE_START_OFFSET := 13.0
## 火爆辣椒把这一行的 `mIceTimer` 压到 20 tick（0.2 秒）就化完
const MELT_SECONDS := 0.2

## 每行最左端的冰（行数由地图给）
var _min_x := PackedFloat32Array()
## 每行剩余秒数（<= 0 = 这行没冰）
var _timer := PackedFloat32Array()
## 地图（取行高 / 行底 y）
var _map: BattleMap = null

var _ice_texture: Texture2D = null
var _cap_texture: Texture2D = null


## 绑定地图：按行数开表，全部复位成「没冰」
func setup(map: BattleMap) -> void:
	_map = map
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	position = Vector2.ZERO
	size = BattleMap.BOARD_SIZE
	var rows := map.rows if map != null else 0
	_min_x.resize(rows)
	_timer.resize(rows)
	for row in range(rows):
		_min_x[row] = NO_ICE_X
		_timer[row] = 0.0
	_ice_texture = AssetRegistry.get_texture(ICE_TEXTURE)
	_cap_texture = AssetRegistry.get_texture(CAP_TEXTURE)
	set_process(false)


## 冰车铺冰：把这一行最左端推到 `min_x`（只往左长），计时器顶回 30 秒
func lay(row: int, min_x: float) -> void:
	if row < 0 or row >= _timer.size():
		return
	_min_x[row] = minf(_min_x[row], maxf(min_x, 0.0))
	_timer[row] = ICE_SECONDS
	if not is_processing():
		set_process(true)
	queue_redraw()


## 这一行最左端有冰的 x（`NO_ICE_X` = 没冰）；雪橇车用 `x + 10 < 它` 判离冰
func get_min_x(row: int) -> float:
	if row < 0 or row >= _min_x.size():
		return NO_ICE_X
	if _timer[row] <= 0.0:
		return NO_ICE_X
	return _min_x[row]


## 某个 x 在不在冰上（原版 `mPosX + 10 >= mIceMinX` 才算踩着冰）
func has_ice(row: int, x: float) -> bool:
	return x + 10.0 >= get_min_x(row)


## 原版火爆辣椒：`mIceTimer[row] = min(mIceTimer[row], 20)`（20 tick 后化完）
func melt(row: int) -> void:
	if row < 0 or row >= _timer.size() or _timer[row] <= 0.0:
		return
	_timer[row] = minf(_timer[row], MELT_SECONDS)
	if not is_processing():
		set_process(true)
	queue_redraw()


## 清掉所有行的冰（重开 / 换关；地图重建时旧节点本来也会被丢，这里给模组留个口）
func clear_all() -> void:
	for row in range(_timer.size()):
		_timer[row] = 0.0
		_min_x[row] = NO_ICE_X
	queue_redraw()


func _process(delta: float) -> void:
	var active := false
	for row in range(_timer.size()):
		if _timer[row] <= 0.0:
			continue
		_timer[row] = maxf(_timer[row] - delta, 0.0)
		if _timer[row] <= 0.0:
			_min_x[row] = NO_ICE_X
		else:
			active = true
	queue_redraw()
	if not active:
		set_process(false)


func _draw() -> void:
	if _ice_texture == null or _cap_texture == null or _map == null:
		return
	var ice_height := float(_ice_texture.get_height())
	var tile_width := float(_ice_texture.get_width())
	for row in range(_timer.size()):
		if _timer[row] <= 0.0:
			continue
		var top := _map.grid_to_pixel(BattleMap.COLUMNS - 1, row).y + ICE_TOP_OFFSET
		var alpha := clampf(_timer[row] / FADE_SECONDS, 0.0, 1.0)
		var color := Color(1.0, 1.0, 1.0, alpha)
		var begin := _min_x[row] + ICE_START_OFFSET
		## 右沿对齐：第一块只画尾巴，之后每块整张铺（原版 `aRepeatSrcRect`）
		var first := fmod(BattleMap.BOARD_SIZE.x - begin, tile_width)
		if first <= 0.0:
			first = tile_width
		var x := begin
		draw_texture_rect_region(_ice_texture,
				Rect2(x, top, first, ice_height),
				Rect2(tile_width - first, 0.0, first, ice_height), color)
		x += first
		while x < BattleMap.BOARD_SIZE.x:
			var width := minf(tile_width, BattleMap.BOARD_SIZE.x - x)
			draw_texture_rect_region(_ice_texture,
					Rect2(x, top, width, ice_height),
					Rect2(0.0, 0.0, width, ice_height), color)
			x += width
		draw_texture(_cap_texture, Vector2(_min_x[row], top), color)
