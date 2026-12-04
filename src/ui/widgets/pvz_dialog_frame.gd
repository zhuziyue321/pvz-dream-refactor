class_name PvzDialogFrame
extends Control
## 原版 `LawnDialog` 的 9-slice 石框（`Dialog::Draw` 的等价物）
##
## 原版按固定切片平铺：顶部 107+93*n+120、中部 107+93*n+117、底部 107+93*n+120，
## 竖向 45(标题区) + 97 + 54*n + 148(大底)；标题石拱单独盖在顶部。
## 本类只负责画框，内容由 `UserDialog` 叠在上面；尺寸取 413x506 时刚好
## 2 个横向重复、4 个纵向重复，和原版 `CalcSize` 的取整口径一致。
##
## 视觉边界：这是原版素材框，不是 `UiStyle` 面板；设置面板 / MessageBox 才走 UiStyle。

const TOP_LEFT := "res://pak/images/dialog_topleft.png"
const TOP_MIDDLE := "res://pak/images/dialog_topmiddle.png"
const TOP_RIGHT := "res://pak/images/dialog_topright.png"
const CENTER_LEFT := "res://pak/images/dialog_centerleft.png"
const CENTER_MIDDLE := "res://pak/images/dialog_centermiddle.png"
const CENTER_RIGHT := "res://pak/images/dialog_centerright.png"
const BOTTOM_LEFT := "res://pak/images/dialog_bigbottomleft.png"
const BOTTOM_MIDDLE := "res://pak/images/dialog_bigbottommiddle.png"
const BOTTOM_RIGHT := "res://pak/images/dialog_bigbottomright.png"
const HEADER := "res://pak/images/dialog_header.png"

const HEADER_OFFSET := 45.0
const TOP_HEIGHT := 97.0
const CENTER_HEIGHT := 54.0
const BOTTOM_HEIGHT := 148.0
const LEFT_WIDTH := 107.0
const MIDDLE_WIDTH := 93.0
const RIGHT_WIDTH := 120.0
const HEADER_WIDTH := 187.0

var _top_left: Texture2D
var _top_middle: Texture2D
var _top_right: Texture2D
var _center_left: Texture2D
var _center_middle: Texture2D
var _center_right: Texture2D
var _bottom_left: Texture2D
var _bottom_middle: Texture2D
var _bottom_right: Texture2D
var _header: Texture2D


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_top_left = AssetRegistry.get_texture(TOP_LEFT)
	_top_middle = AssetRegistry.get_texture(TOP_MIDDLE)
	_top_right = AssetRegistry.get_texture(TOP_RIGHT)
	_center_left = AssetRegistry.get_texture(CENTER_LEFT)
	_center_middle = AssetRegistry.get_texture(CENTER_MIDDLE)
	_center_right = AssetRegistry.get_texture(CENTER_RIGHT)
	_bottom_left = AssetRegistry.get_texture(BOTTOM_LEFT)
	_bottom_middle = AssetRegistry.get_texture(BOTTOM_MIDDLE)
	_bottom_right = AssetRegistry.get_texture(BOTTOM_RIGHT)
	_header = AssetRegistry.get_texture(HEADER)
	resized.connect(queue_redraw)
	queue_redraw()


func _draw() -> void:
	if _top_left == null or _top_middle == null or _top_right == null:
		return
	var repeat_x := int((size.x - LEFT_WIDTH - RIGHT_WIDTH) / MIDDLE_WIDTH)
	var repeat_y := int((size.y - TOP_HEIGHT - BOTTOM_HEIGHT - HEADER_OFFSET) / CENTER_HEIGHT)
	var y := HEADER_OFFSET

	# 顶部
	var x := 0.0
	draw_texture(_top_left, Vector2(x, y))
	x += LEFT_WIDTH
	for i in repeat_x:
		draw_texture(_top_middle, Vector2(x, y))
		x += MIDDLE_WIDTH
	draw_texture(_top_right, Vector2(x, y))

	# 中部（可重复的左右边 + 中间填充）
	y += TOP_HEIGHT
	for row in repeat_y:
		x = 0.0
		draw_texture(_center_left, Vector2(x, y))
		x += LEFT_WIDTH
		for i in repeat_x:
			draw_texture(_center_middle, Vector2(x, y))
			x += MIDDLE_WIDTH
		draw_texture(_center_right, Vector2(x, y))
		y += CENTER_HEIGHT

	# 底部（UserDialog 用 mTallBottom，所以是大底）
	x = 0.0
	draw_texture(_bottom_left, Vector2(x, y))
	x += LEFT_WIDTH
	for i in repeat_x:
		draw_texture(_bottom_middle, Vector2(x, y))
		x += MIDDLE_WIDTH
	draw_texture(_bottom_right, Vector2(x, y))

	# 标题石拱：原版 `(mWidth - headerWidth) / 2 - 5`
	if _header != null:
		draw_texture(_header, Vector2((size.x - HEADER_WIDTH) * 0.5 - 5.0, 0.0))
