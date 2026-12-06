class_name BattleCamera
extends Camera2D
## 战斗镜头：进关先拍底图最左侧的房子，开场看僵尸时右移到右侧马路，选卡结束 / `camera_back()` 再移回。
##
## 三个停靠点照 `../stabledecompile-master/Lawn/CutScene.cpp` 的 `AnimateBoard()`：
##   · 进关（过场 0 ~ 1500ms）：`IsScrolledLeftAtStart()` 时 `mBoard->Move(BOARD_OFFSET, 0)`，
##     可见区左沿贴住底图左沿 → 拍到房子（Dream `CAM_POS_INIT`）；
##   · 看僵尸（1500 ~ 3500ms 右移）：终点 `BOARD_IMAGE_WIDTH_OFFSET - 800` = 可见区右沿贴住
##     底图右沿 → 右侧僵尸入场的马路（Dream `CAM_POS_LOOK_ZOMBIE`）；
##   · 归位（4500 ~ 6000ms 左移）：`mBoard->Move(0, 0)`，可见区回到棋盘（Dream `CAM_POS_ORI` =
##     底图左沿 + `BOARD_OFFSET`；本作视口比棋盘宽，棋盘居中即画布原点的那个落点）。
##
## Tween 走 `global_position`，SINE + EASE_IN_OUT，互斥 kill 上一个 Tween（与 Dream
## `src/world/camera/main_game_camera.gd` 同口径）；本作视口 1066x600、棋盘原点 133、
## 底图 1400x600 画在棋盘左沿再往左 `BattleMap.BACKGROUND_OFFSET_X`，所以停靠点按
## 「底图左沿 + 视口宽」实时算，不写死 800x600 的魔数。
##
## HUD / Overlay / 手持物在独立 CanvasLayer（不跟随相机；跟手预览本来就是屏幕坐标的
## `CursorObject`，见 `HandSystem`），地图 / 阳光留在默认画布跟着走。

## 右移看僵尸的时长（原版 `TimePanRightStart` 1500 → `TimePanRightEnd` 3500 = 2000 tick）
const MOVE_SECONDS := 2.0
## 归位左移的时长（原版 `TimePanLeftStart` 4500 → `TimePanLeftEnd` 6000 = 1500 tick）：
## 原版回程比去程快，别把两段并成一个时长
const BACK_SECONDS := 1.5
## 底图宽（原版 1400x600 宽屏图，与 `BattleMap.BACKGROUND_OFFSET_X` 配套）
const BACKGROUND_WIDTH := 1400.0

var _map: BattleMap = null
var _move_tween: Tween = null


func _ready() -> void:
	make_current()


## 绑定本场地图；进关落到「拍房子」的停靠点，续玩快照跳过整段过场则直接停在归位点
## （原版 `CutScene::CancelIntro()` 把棋盘归到归位点，不再从左侧开始）
func bind(map: BattleMap, skip_intro: bool = false) -> void:
	_map = map
	global_position = get_home_position() if skip_intro else get_entry_position()


## 进关停靠点：可见区左沿 == 底图左沿（原版过场起点拍到房子，Dream `CAM_POS_INIT`）
func get_entry_position() -> Vector2:
	return Vector2(_background_left(), 0.0)


## 归位停靠点：棋盘在视口里居中（本作 1066x600 下棋盘左沿在 133）；
## 原版是 `mBoard->Move(0, 0)` = 可见区正好是棋盘，本作视口更宽，居中就是它的等价落点
func get_home_position() -> Vector2:
	return Vector2.ZERO


## 看僵尸停靠点：可见区右沿贴住底图右沿（Dream `CAM_POS_LOOK_ZOMBIE`）
func get_look_zombie_position() -> Vector2:
	var view_width := get_viewport_rect().size.x
	var right_edge := _background_left() + BACKGROUND_WIDTH - view_width
	## 视口比底图还宽时右贴会让画面跑出底图左边，退到「拍房子」那个停靠点
	return Vector2(maxf(get_entry_position().x, right_edge), 0.0)


## 看僵尸：事件里摆好预览僵尸、停一会儿再 await 本方法
func move_look_zombie() -> void:
	await move_to(get_look_zombie_position())


## 归位：已在原点就直接返回，1-1 的 CameraBack 事件不会白等一轮；不在就 1.5 秒滑回去
func move_back_ori() -> void:
	await move_to(get_home_position(), BACK_SECONDS)


func move_to(target: Vector2, duration: float = MOVE_SECONDS) -> void:
	if _move_tween != null and _move_tween.is_valid():
		_move_tween.kill()
	if duration <= 0.0 or global_position.is_equal_approx(target):
		global_position = target
		return
	_move_tween = create_tween()
	_move_tween.tween_property(self, "global_position", target, duration)\
		.set_trans(Tween.TRANS_SINE)\
		.set_ease(Tween.EASE_IN_OUT)
	await _move_tween.finished


## 底图左沿（画布坐标）：棋盘左沿再往左 `BACKGROUND_OFFSET_X`（原版 `BOARD_OFFSET`，底图 1:1）
func _background_left() -> float:
	var board_left := -BattleMap.BACKGROUND_OFFSET_X
	if _map != null:
		board_left = _map.get_battle_origin().x - BattleMap.BACKGROUND_OFFSET_X
	return board_left
