extends TextureButton
class_name SelectorButton
## 主菜单按钮：移植原版 `GameButton` 的两条交互表现
##
## 1. 按下时整块往右下挪 `press_offset`（原版 `GameSelector` 里各按钮的
##    `mButtonOffsetX/Y` 是入场时的常驻偏移，这里的 2px 是按下反馈）。
## 2. 命中判定可裁成多边形（原版 `mUsePolygonShape` + `mPolygonShape`）：
##    木牌是斜边梯形，矩形判定会点到相邻木牌的空白角上。
##
## 悬停 / 点击音效不在这里放：由 `start_menu.gd` 统一接线（未解锁的模式按钮不响）。

## 自定义命中多边形（本地坐标，尺寸口径与 `size` 一致）；少于 3 个点 = 整块矩形
@export var hit_polygon := PackedVector2Array()
## 按下时往右下挪的像素
@export var press_offset := Vector2(2.0, 2.0)

var _home_position := Vector2.ZERO
var _press_tween: Tween = null


func _ready() -> void:
	_home_position = position
	button_down.connect(_on_button_down)
	button_up.connect(_on_button_up)


## 原版多边形命中：点在多边形内才算命中；没配多边形就用整块矩形
func _has_point(point: Vector2) -> bool:
	if hit_polygon.size() < 3:
		return Rect2(Vector2.ZERO, size).has_point(point)
	return Geometry2D.is_point_in_polygon(point, hit_polygon)


func _on_button_down() -> void:
	_tween_position(_home_position + press_offset)


func _on_button_up() -> void:
	_tween_position(_home_position)


func _tween_position(target: Vector2) -> void:
	if _press_tween != null and _press_tween.is_valid():
		_press_tween.kill()
	_press_tween = create_tween()
	_press_tween.tween_property(self, "position", target, 0.08)
