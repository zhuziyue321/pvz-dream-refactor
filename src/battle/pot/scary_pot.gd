class_name ScaryPot
extends Node2D
## 砸罐子关的罐子（原版 `GridItemType::GRIDITEM_SCARY_POT`，冒险 4-5 / 益智「花瓶终结者」）
##
## 一个罐子占一格，**挡种植**、不能踩；玩家空手点它（或用铲子）就砸开：
##   · 里面是植物 → 崩出一张**可用种子包**（`COIN_USABLE_SEED_PACKET`，捡起来自己找地方种）；
##   · 里面是僵尸 → 原地放一只出来（`Challenge::ScaryPotterOpenZombiePot()`）；
##   · 里面是阳光 → 冒 1~3 颗阳光（原版 `SCARYPOT_SUN`，只有无尽关第 3 轮起有）。
##
## 外观照原版 `REANIM_SCARY_POT` 的静态两半：`Scary_Pot.png` 是 3 列 × 2 行
## （列 = 普通 / 绿叶（植物提示罐）/ 僵尸脸，行 = 罐子后半 / 前半），
## 所以整只罐子 = 同一列的 back + front 两层叠起来。冒险 4-5 只用前两列：
## 普通罐一律棕色问号，提示罐换成绿叶（原版 `ScaryPotterChangePotType(..., LEAF, n)`）。
##
## 本作没有 `ScaryPot.reanim` 的逐帧开罐动画，用「锤子从上砸下 → 罐子消失 + 碎陶片」
## 两段近似；碎陶片走 `TodParticle`（参数照 `pak/particles/VaseShatter.xml`，
## 按罐子外观取对应行：普通 0 / 绿叶 1 / 僵尸脸 2）。

## 罐子砸开时发一次（此时节点还没释放，调用方还能读 `lane` / `col` / `plant_id`）
signal opened(pot: ScaryPot)

const POT_TEXTURE := "res://pak/images/Scary_Pot.png"
const SHADOW_TEXTURE := "res://pak/images/Pot_shadow.png"
## 碎陶片（`IMAGE_VASE_CHUNKS`：9 帧 × 3 行，32×32）
const CHUNK_TEXTURE := "res://pak/particles/vase_chunks.png"
const SWING_SFX := "res://pak/sounds/swing.ogg"
const BONK_SFX := "res://pak/sounds/bonk.ogg"
const BREAK_SFX := "res://pak/sounds/vase_breaking.ogg"

## 贴图是 240×202 的 3×2 图集（每帧 80×101）
const ATLAS_COLUMNS := 3
const ATLAS_ROWS := 2
const FRAME_SIZE := Vector2(80.0, 101.0)
## 原版 reanim 的层偏移：罐子底沿落在格子底边
const BACK_OFFSET := Vector2(0.0, -50.5)
const FRONT_OFFSET := Vector2(0.0, -52.0)
const SHADOW_OFFSET := Vector2(0.0, -10.3)
const SHADOW_SCALE := Vector2(1.0, 1.0)

## 外观（= 图集列号）
const LOOK_BROWN := 0
const LOOK_LEAF := 1
const LOOK_ZOMBIE := 2

## 锤子：复用「打僵尸」光标那两张关键贴图（原版第 9 帧的轨道变换）
const HAMMER_HEAD_TEXTURE := "res://pak/reanim/hammer_1.png"
const HAMMER_HANDLE_TEXTURE := "res://pak/reanim/Hammer_2.png"
const HAMMER_HEAD_ROTATION := 1.115
const HAMMER_SCALE := 0.8
const HAMMER_HANDLE_OFFSET := Vector2(-7.4, 26.7)
## 挥击：从罐口右上方压到罐口（本地坐标，罐子原点在格子底边中点）
const HAMMER_START := Vector2(24.0, -168.0)
const HAMMER_END := Vector2(4.0, -86.0)
const HAMMER_WINDUP_SECONDS := 0.08
const HAMMER_SMASH_SECONDS := 0.16
## 罐子砸开比锤子落点晚一点，等锤头真的压到罐口
const SHATTER_SECONDS := 0.22
const SWING_SECONDS := 0.14
const HAMMER_REST_SECONDS := 0.18

## 罐子属于哪一格
var lane := -1
var col := -1
## 内容：`&"plant"` / `&"zombie"` / `&"sun"`
var kind: StringName = &"plant"
## 内容 id（`plant` / `zombie` 表）
var plant_id: StringName = &""
var zombie_id: StringName = &""
## 阳光罐里几颗阳光（原版 `ScaryPotterPlacePot()` 的 `mSunCount = Rand(3) + 1`）
var sun_count: int = 1
## 外观列号
var look := LOOK_BROWN
## 已经砸开（防连点）
var is_open := false

var _shadow: Sprite2D
var _back: Sprite2D
var _front: Sprite2D
var _hammer: Node2D
var _shatter_done := false


## 摆一只罐子：内容 + 外观 + 格子（位置由调用方按格子底边中点摆）
func setup(pot_kind: StringName, plant: StringName, zombie: StringName,
		pot_look: int, pot_lane: int, pot_col: int) -> void:
	kind = pot_kind
	plant_id = plant
	zombie_id = zombie
	look = clampi(pot_look, 0, ATLAS_COLUMNS - 1)
	lane = pot_lane
	col = pot_col
	name = "ScaryPot_%d_%d" % [col, lane]
	## 植物层之上、僵尸之下（原版罐子是植物层的格道具，僵尸从前面走过）
	z_index = lane * Entity.Z_INDEX_STEP + 20
	_build_art()


func _build_art() -> void:
	_shadow = _make_sprite(SHADOW_TEXTURE, "Shadow", SHADOW_OFFSET)
	if _shadow != null:
		_shadow.scale = SHADOW_SCALE
	_back = _make_sprite(POT_TEXTURE, "Back", BACK_OFFSET)
	_front = _make_sprite(POT_TEXTURE, "Front", FRONT_OFFSET)
	for sprite in [_back, _front]:
		if sprite == null:
			continue
		sprite.hframes = ATLAS_COLUMNS
		sprite.vframes = ATLAS_ROWS
	## 后层 = 第 0 行，前层 = 第 1 行；列号就是外观
	if _back != null:
		_back.frame = look
	if _front != null:
		_front.frame = ATLAS_COLUMNS + look


func _make_sprite(path: String, node_name: String, at: Vector2) -> Sprite2D:
	var texture := AssetRegistry.get_texture(path)
	if texture == null:
		Log.error("罐子：取不到贴图 %s" % path)
		return null
	var sprite := Sprite2D.new()
	sprite.name = node_name
	sprite.texture = texture
	sprite.position = at
	add_child(sprite)
	return sprite


## 换外观（原版 `ScaryPotterChangePotType()`：把提示罐刷成绿叶）
func set_look(pot_look: int) -> void:
	look = clampi(pot_look, 0, ATLAS_COLUMNS - 1)
	if _back != null:
		_back.frame = look
	if _front != null:
		_front.frame = ATLAS_COLUMNS + look


## 砸罐判定框（棋盘坐标，格子底边中点为原点）
func get_board_rect() -> Rect2:
	return Rect2(position + Vector2(-FRAME_SIZE.x * 0.5, -FRAME_SIZE.y), FRAME_SIZE)


## 罐子占的格子
func get_cell() -> Vector2i:
	return Vector2i(col, lane)


## 砸开：锤子挥下 → 碎陶片 → 发 `opened` → 释放自己
##
## 调用方（`ScaryPotDirector`）不要 await：这里用 Tween 排「锤子落下」那一拍，
## 到点回调 `_finish_open()`；`is_open` 在起手就置上，防连点。
func open() -> void:
	if is_open:
		return
	is_open = true
	_play_hammer()
	var tween := create_tween()
	tween.tween_interval(SHATTER_SECONDS)
	tween.tween_callback(_finish_open)


func _finish_open() -> void:
	if not is_instance_valid(self) or not is_inside_tree():
		return
	_shatter()
	opened.emit(self)
	queue_free()


func _play_hammer() -> void:
	## 罐子已经开了就别再摆锤子（防重复调用）
	if _hammer != null:
		return
	_hammer = Node2D.new()
	_hammer.name = "Hammer"
	_hammer.position = HAMMER_START
	_hammer.rotation = -0.5
	add_child(_hammer)
	var head := _make_hammer_sprite(HAMMER_HEAD_TEXTURE, "Head", Vector2.ZERO)
	var handle := _make_hammer_sprite(HAMMER_HANDLE_TEXTURE, "Handle", HAMMER_HANDLE_OFFSET)
	if head == null or handle == null:
		return
	_safe_sfx(SWING_SFX)
	var tween := create_tween()
	tween.tween_interval(HAMMER_WINDUP_SECONDS)
	tween.tween_property(_hammer, "position", HAMMER_END, 0.06) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.parallel().tween_property(_hammer, "rotation", 0.25, 0.06) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_interval(HAMMER_REST_SECONDS)
	tween.tween_property(_hammer, "modulate:a", 0.0, 0.1)


func _make_hammer_sprite(path: String, node_name: String, at: Vector2) -> Sprite2D:
	var texture := AssetRegistry.get_texture(path)
	if texture == null:
		Log.error("罐子：取不到锤子贴图 %s" % path)
		return null
	var sprite := Sprite2D.new()
	sprite.name = node_name
	sprite.texture = texture
	sprite.position = at
	sprite.rotation = HAMMER_HEAD_ROTATION
	sprite.scale = Vector2(HAMMER_SCALE, HAMMER_SCALE)
	_hammer.add_child(sprite)
	return sprite


## 罐子消失 + 碎陶片（原版 `PARTICLE_VASE_SHATTER` / `VaseShatterLeaf` / `VaseShatterZombie`）
func _shatter() -> void:
	if _shatter_done:
		return
	_shatter_done = true
	if _shadow != null:
		_shadow.visible = false
	if _back != null:
		_back.visible = false
	if _front != null:
		_front.visible = false
	if _hammer != null:
		_hammer.visible = false
	_safe_sfx(BONK_SFX)
	_safe_sfx(BREAK_SFX)
	var parent := get_parent()
	if parent != null:
		## 原版粒子系统落在格子左上 (20, 0)，碎陶片往罐子里侧飞；地面 = 格子底边
		TodParticle.spawn(parent, position + Vector2(20.0, -FRAME_SIZE.y), _shatter_definition())


func _shatter_definition() -> Dictionary:
	var definition := {
		"texture": CHUNK_TEXTURE,
		"cols": 9,
		"rows": 3,
		"frames": 9,
		"row": look,
		"count": 16,
		"duration": 100,
		"system_duration": 100,
		"box_x": [-10.0, 40.0],
		"box_y": [0.0, 70.0],
		"ground_y": FRAME_SIZE.y,
		"speed_min": 40.0,
		"speed_max": 80.0,
		"random_angle": true,
		"scale_min": 0.8,
		"scale_max": 0.9,
		"accel_y": 7.0,
		"bounce": 0.4,
		"collision_spin_min": 0.0,
		"collision_spin_max": 0.0,
		"random_launch_spin": true,
		"spin_min": -1120.0,
		"spin_max": 1120.0,
		"alpha_fade_from": 0.9,
	}
	return definition


func _safe_sfx(path: String) -> void:
	var stream := AssetRegistry.get_audio(path)
	if stream != null:
		SoundManager.play_sfx_with_pool(stream)
