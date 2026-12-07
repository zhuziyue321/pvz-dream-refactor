class_name DamageNumber
extends Node2D
## 僵尸受伤时弹出的红色伤害数字（设置「显示僵尸受伤」开启后才生成）。
##
## 行为向阳光的「植物产阳光」看齐（`Sun.begin_pop()`）：在僵尸判定框中心随机向上 / 向两侧弹散，
## 受重力落回，约 0.9 秒后淡出并自毁。数字只是表现，**不参与血量结算**，也不改任何玩法数据。
##
## 挂在与僵尸同一个父节点（草坪层），坐标 = 原版 800x600 口径；`z_index` 由调用方给
## （`DamageNumberLayer` 传「本行僵尸 + 2」，压在僵尸之上、下一行之下）。
##
## 生成入口：`DamageNumber.spawn(parent, at, z, amount)` —— 只负责一次弹出，不做节流；
## 是否显示、哪些伤害不显示（残血流失）由 `DamageNumberLayer` 在 `entity.damaged` 之后判断，
## 僵尸本体不参与（本文件是战斗侧的表现件，不属于 `core/`）。

## 文字颜色：红色（用户要求的「红色伤害文本」）；描边保证在草坪 / 僵尸身上都看得清
const TEXT_COLOR := Color(0.95, 0.12, 0.12, 1.0)
const OUTLINE_COLOR := Color(0.0, 0.0, 0.0, 0.9)
const FONT_SIZE := 22
const OUTLINE_SIZE := 5
## 数字框固定大小 + 居中对齐：文字位数不同也以弹出生点为中心
const LABEL_SIZE := Vector2(200.0, 40.0)

## 一生时长 / 后段淡出 / 开头放大
const LIFETIME := 0.9
const FADE_SECONDS := 0.45
const POP_SECONDS := 0.12
const START_SCALE := 0.55
## 初速：向上 70~130 px/s、左右各 95 px/s（像阳光一样向四周弹散）
const SPEED_UP_MIN := 70.0
const SPEED_UP_MAX := 130.0
const SPEED_SIDE := 95.0
## 下落加速度（比阳光快一点，数字不会飘太久）
const GRAVITY := 260.0
## 同一位置连续命中时的随机散开范围（像素）
const SPREAD_X := 16.0
const SPREAD_Y := 12.0
## 相对调用方给的中心点再往上一点，别糊在僵尸脸上
const CENTER_OFFSET := Vector2(0.0, -18.0)

var _velocity := Vector2.ZERO
var _age := 0.0


## 生成一个伤害数字并自毁；[param parent] 一般传僵尸的父节点（草坪层）
##
## [param at] 是弹出中心（僵尸判定框中心）；[param z] 是相对同一父节点的层级。
## `amount <= 0` 或没有父节点时静默跳过。
static func spawn(parent: Node, at: Vector2, z: int, amount: int) -> void:
	if parent == null or amount <= 0:
		return
	var number := DamageNumber.new()
	number.name = "DamageNumber"
	number._build(amount)
	number.position = at + CENTER_OFFSET + Vector2(
		randf_range(-SPREAD_X, SPREAD_X),
		randf_range(-SPREAD_Y, 0.0))
	number.z_index = z
	parent.add_child(number)


func _build(amount: int) -> void:
	var label := UiStyle.label(str(amount), FONT_SIZE, TEXT_COLOR)
	label.size = LABEL_SIZE
	label.position = -LABEL_SIZE * 0.5
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_color_override("font_outline_color", OUTLINE_COLOR)
	label.add_theme_constant_override("outline_size", OUTLINE_SIZE)
	add_child(label)
	_velocity = Vector2(
		randf_range(-SPEED_SIDE, SPEED_SIDE),
		-randf_range(SPEED_UP_MIN, SPEED_UP_MAX))
	scale = Vector2.ONE * START_SCALE


func _process(delta: float) -> void:
	_age += delta
	_velocity.y += GRAVITY * delta
	position += _velocity * delta
	if _age < POP_SECONDS:
		scale = Vector2.ONE * lerpf(START_SCALE, 1.0, _age / POP_SECONDS)
	var fade_start := LIFETIME - FADE_SECONDS
	if _age >= fade_start:
		modulate.a = clampf((LIFETIME - _age) / FADE_SECONDS, 0.0, 1.0)
	if _age >= LIFETIME:
		queue_free()
