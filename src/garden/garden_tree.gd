class_name GardenTree
extends Node2D
## 智慧树：买下后占满第 4 页，喂树肥料长高，点树听它唠叨。
##
## 外观档位 / 贴图摆放照 `../Dream` 的 `const_tree_of_wisdom.gd`（取自原版
## `treeofWisdom.reanim` 各部件的首帧坐标）；这里没有 51 档生长动画，
## 用 10 档静态贴图 + 长高时的一次缩放脉冲代替（差异写进 docs/模块/禅境花园.md）。
##
## 节点只负责画：高度 / 是否已买在 `GardenSave`，喂食由界面扣库存后调 `grow()`。

signal spoke(text: String)

const BG := "res://pak/reanim/tree_bg.jpg"
const GRASS := "res://assets/reanim/tree/tree_grass.png"
const GRASS_Y := 393.0
const BUBBLE := "res://pak/images/Store_SpeechBubble2.png"
const HEIGHT_TEXT := "%d英尺高"
const MAX_HEIGHT := 1000

## 档位起始高度（下标 = 档位）
const STAGE_MIN_HEIGHT: Array[int] = [0, 1, 3, 6, 11, 21, 41, 101, 501, 1001]

## 每档 trunk / root 的贴图与摆放（root 为空 = 这一档还没有大树根）
const STAGES: Array[Dictionary] = [
	{"trunk": "res://pak/reanim/tree01.png", "trunk_pos": Vector2(385.6, 405.1),
		"trunk_scale": Vector2(1.0, 0.324), "root": "", "root_pos": Vector2.ZERO,
		"root_scale": Vector2.ONE},
	{"trunk": "res://pak/reanim/tree1.png", "trunk_pos": Vector2(381.0, 308.2),
		"trunk_scale": Vector2(1.0, 1.196), "root": "", "root_pos": Vector2.ZERO,
		"root_scale": Vector2.ONE},
	{"trunk": "res://pak/reanim/tree2.png", "trunk_pos": Vector2(372.7, 249.0),
		"trunk_scale": Vector2.ONE, "root": "", "root_pos": Vector2.ZERO,
		"root_scale": Vector2.ONE},
	{"trunk": "res://pak/reanim/tree3.png", "trunk_pos": Vector2(326.7, 160.0),
		"trunk_scale": Vector2(1.032, 1.032), "root": "", "root_pos": Vector2.ZERO,
		"root_scale": Vector2.ONE},
	{"trunk": "res://pak/reanim/tree4.png", "trunk_pos": Vector2(305.0, 74.2),
		"trunk_scale": Vector2.ONE, "root": "res://pak/reanim/tree_overlay4.png",
		"root_pos": Vector2(347.4, 392.2), "root_scale": Vector2.ONE},
	{"trunk": "res://pak/reanim/tree5.png", "trunk_pos": Vector2(261.5, 10.5),
		"trunk_scale": Vector2.ONE, "root": "res://pak/reanim/tree_overlay5.png",
		"root_pos": Vector2(337.6, 385.5), "root_scale": Vector2.ONE},
	{"trunk": "res://assets/reanim/tree/tree6.png", "trunk_pos": Vector2(160.7, -51.4),
		"trunk_scale": Vector2(0.959, 1.0), "root": "res://pak/reanim/tree_overlay6.png",
		"root_pos": Vector2(294.7, 373.6), "root_scale": Vector2(0.959, 1.0)},
	{"trunk": "res://assets/reanim/tree/tree7.png", "trunk_pos": Vector2(45.6, -86.4),
		"trunk_scale": Vector2(0.903, 1.051), "root": "res://pak/reanim/tree_overlay7.png",
		"root_pos": Vector2(242.4, 347.5), "root_scale": Vector2(0.903, 1.051)},
	{"trunk": "res://assets/reanim/tree/tree8.png", "trunk_pos": Vector2(34.0, -100.3),
		"trunk_scale": Vector2(0.906, 1.086), "root": "res://assets/reanim/tree/tree_overlay8.png",
		"root_pos": Vector2(197.3, 335.9), "root_scale": Vector2(0.906, 1.086)},
	{"trunk": "res://assets/reanim/tree/tree9.png", "trunk_pos": Vector2(158.7, -89.9),
		"trunk_scale": Vector2(1.0, 1.063), "root": "res://assets/reanim/tree/tree_overlay9.png",
		"root_pos": Vector2(158.1, 314.8), "root_scale": Vector2(1.0, 1.063)},
]

const WISDOM: Array[String] = [
	"智慧就像阳光，越多越好。",
	"别只盯着草坪，偶尔也抬头看看天空。",
	"慢一点，植物长得比你想的要快。",
	"每一枚金币，都是一次浇水换来的。",
	"我见过最高的树，也见过最笨的僵尸。",
	"想让我长高？给我带点树肥料来。",
	"花园里的每一株植物，都记得你的手。",
	"僵尸不会敲门，但小推车会。",
	"别把水浇在蜗牛身上，它已经够慢了。",
	"一株植物长成什么样，全看照顾它的人。",
]

var height := 0

var _trunk: Sprite2D = null
var _root: Sprite2D = null
var _height_label: Label = null
var _bubble: Sprite2D = null
var _bubble_label: Label = null
var _bubble_left := 0.0
var _base_scale := Vector2.ONE
var _pulse := 0.0


func setup(p_height: int) -> void:
	position = Vector2.ZERO
	z_index = 5
	_add_background()
	_add_grass()
	_trunk = Sprite2D.new()
	_trunk.centered = false
	add_child(_trunk)
	_root = Sprite2D.new()
	_root.centered = false
	_root.z_index = 1
	add_child(_root)
	_build_label()
	_build_bubble()
	build_hit()
	set_height(p_height, false)


func _add_background() -> void:
	var bg := Sprite2D.new()
	bg.texture = AssetRegistry.get_texture(BG)
	bg.centered = false
	bg.z_index = -10
	add_child(bg)


func _add_grass() -> void:
	var grass := Sprite2D.new()
	grass.texture = AssetRegistry.get_texture(GRASS)
	grass.centered = false
	grass.position = Vector2(0, GRASS_Y)
	grass.z_index = 2
	add_child(grass)


func _build_label() -> void:
	_height_label = Label.new()
	var rect := Rect2(300, 82, 200, 30)
	_height_label.position = rect.position
	_height_label.size = rect.size
	_height_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_height_label.add_theme_font_override("font", AssetRegistry.get_font("res://assets/fonts/方正少儿_GBK.ttf"))
	_height_label.add_theme_font_size_override("font_size", 24)
	_height_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_height_label.add_theme_constant_override("outline_size", 4)
	_height_label.z_index = 30
	add_child(_height_label)


func _build_bubble() -> void:
	_bubble = Sprite2D.new()
	_bubble.texture = AssetRegistry.get_texture(BUBBLE)
	_bubble.centered = false
	_bubble.position = Vector2(252, 118)
	_bubble.z_index = 40
	_bubble.visible = false
	add_child(_bubble)
	_bubble_label = Label.new()
	_bubble_label.position = Vector2(25, 6)
	_bubble_label.size = Vector2(233, 144)
	_bubble_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_bubble_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bubble_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_bubble_label.add_theme_font_override("font", AssetRegistry.get_font("res://assets/fonts/方正少儿_GBK.ttf"))
	_bubble_label.add_theme_font_size_override("font_size", 16)
	_bubble_label.add_theme_color_override("font_color", Color.BLACK)
	_bubble.add_child(_bubble_label)


## 点树的判定（树干大致区域；树越高，点得越高）
func build_hit() -> void:
	pass


func can_hit(point: Vector2) -> bool:
	return Rect2(40.0, 0.0, 720.0, 580.0).has_point(point)


func set_height(value: int, animate: bool = true) -> void:
	height = clampi(value, 0, MAX_HEIGHT)
	var stage := stage_index(height)
	var info: Dictionary = STAGES[stage]
	var trunk_path: String = info["trunk"]
	_trunk.texture = AssetRegistry.get_texture(trunk_path)
	_trunk.position = info["trunk_pos"]
	_trunk.scale = info["trunk_scale"]
	var root_path: String = info["root"]
	_root.visible = root_path != ""
	if _root.visible:
		_root.texture = AssetRegistry.get_texture(root_path)
		_root.position = info["root_pos"]
		_root.scale = info["root_scale"]
	_height_label.text = HEIGHT_TEXT % height
	if animate:
		_pulse = 1.0
		var tween := create_tween()
		tween.tween_property(self, "_pulse", 0.0, 0.45)\
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _pulse > 0.0:
		var s := 1.0 + _pulse * 0.03
		_trunk.scale = (STAGES[stage_index(height)]["trunk_scale"] as Vector2) * s
	if _bubble_left > 0.0:
		_bubble_left -= delta
		if _bubble_left <= 0.0:
			_bubble.visible = false


func grow() -> void:
	if height >= MAX_HEIGHT:
		say("我已经够高了，再高就要碰到月亮了。")
		return
	var stage_before := stage_index(height)
	set_height(height + 1)
	if stage_index(height) > stage_before:
		say(WISDOM[stage_index(height) % WISDOM.size()] if randf() < 0.5 else "我又长高了一英尺。")


func say(text: String) -> void:
	_bubble_label.text = text
	_bubble.visible = true
	_bubble_left = 6.0
	spoke.emit(text)


func talk() -> void:
	say("我还只是一棵小苗……给我点树肥料吧。" if height <= 0 else WISDOM.pick_random())


## 该高度显示第几档外观
static func stage_index(value: int) -> int:
	var stage := 0
	for i in STAGES.size():
		if value >= STAGE_MIN_HEIGHT[i]:
			stage = i
	return stage
