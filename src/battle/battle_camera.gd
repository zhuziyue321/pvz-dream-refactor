class_name BattleCamera
extends Camera2D
## 战斗镜头：开场看僵尸时右移到背景右沿，选卡结束 / `camera_back()` 再移回。
##
## 与 Dream `src/world/camera/main_game_camera.gd` 同口径：Tween 走 `global_position`，
## SINE + EASE_IN_OUT，互斥 kill 上一个 Tween；本作视口 1066x600、草坪原点 133，
## 所以停靠点按「底图宽 1400 + 地图当前原点」实时算，不写死 800x600 的魔数。
##
## HUD / Overlay / 手持物在独立 CanvasLayer（不跟随相机；跟手预览本来就是屏幕坐标的
## `CursorObject`，见 `HandSystem`），地图 / 阳光留在默认画布跟着走。

const MOVE_SECONDS := 2.0
## 底图宽（原版 1400x600 宽屏图，与 `BattleMap.BACKGROUND_OFFSET_X` 配套）
const BACKGROUND_WIDTH := 1400.0

var _map: BattleMap = null
var _move_tween: Tween = null


func _ready() -> void:
	make_current()


## 绑定本场地图；进关布局完成后调一次（看僵尸停靠点依赖棋盘原点）
func bind(map: BattleMap) -> void:
	_map = map
	global_position = get_home_position()


## 默认停靠点：当前视口左上角（保留现有居中布局，不动初始画面）
func get_home_position() -> Vector2:
	return Vector2.ZERO


## 看僵尸停靠点：可见区右沿贴住底图右沿（Dream `CAM_POS_LOOK_ZOMBIE`）
func get_look_zombie_position() -> Vector2:
	var bg_left := -BattleMap.BACKGROUND_OFFSET_X
	if _map != null:
		bg_left = _map.get_battle_origin().x - BattleMap.BACKGROUND_OFFSET_X
	var view_width := get_viewport_rect().size.x
	return Vector2(maxf(0.0, bg_left + BACKGROUND_WIDTH - view_width), 0.0)


## 看僵尸：事件里摆好预览僵尸、停一会儿再 await 本方法
func move_look_zombie() -> void:
	await move_to(get_look_zombie_position())


## 归位：已在原点就直接返回，1-1 的 CameraBack 事件不会白等一轮
func move_back_ori() -> void:
	await move_to(get_home_position())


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
