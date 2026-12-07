class_name SlotReel
extends Control
## 拉霸的一个卷轴窗：50x70 的窗口里竖着摞两张卡面，靠 `position` 上下滚。
##
## 完全照 `../stabledecompile-master/Lawn/SeedPacket.cpp` 的 `SeedPacket::Draw()` 拉霸分支：
##   · 窗口就是卡面大小（50x70），`clip_contents` 裁掉半张；
##   · 当前面画在 `y = -70 * mSlotMachiningPosition`，下一面画在 `y = 70 - 70 * position`；
##   · 旋转中两面都按 `theGrayness = 128` 压暗（×0.5），停稳后恢复原色。
##
## 卡面本身复用卡槽的 `SeedPacketWidget`（底板 / 卡面植物 / 阳光 / 钻石奖面都在那边画）。

## 拉霸卡面尺寸（原版 `SeedPacket::mWidth / mHeight`）
const CARD_SIZE := Vector2(50.0, 70.0)
## 卡面控件场景（卡槽同款）
const PACKET_SCENE := "res://src/battle/card/seed_packet_ui.tscn"
## 旋转中的压暗色（原版 `DrawSeedPacket(..., 128, ...)` → 128/255）
const SPIN_TINT := Color(0.502, 0.502, 0.502, 1.0)

## 窗口里的两张卡面：`_face_a` 是当前面，`_face_b` 是下面接着滚进来的下一面
var _face_a: SeedPacketWidget = null
var _face_b: SeedPacketWidget = null
## 两张面现在装的是谁（卡 id / `prize:5`），换面时才重建，避免每帧都建植物动画
var _key_a := ""
var _key_b := ""
## 当前滚动位置（原版 `mSlotMachiningPosition`，0 = 上面那张正好占满窗口，1 = 已滚过一整张）
var _position := 0.0
## 这一卷轴还在转（压暗）
var _spinning := false


## 装配窗口与两张空卡面（调用前先 `add_child`，卡面要进树才能拿 `@onready` 子节点）
func setup() -> bool:
	name = "SlotReel"
	clip_contents = true
	size = CARD_SIZE
	custom_minimum_size = CARD_SIZE
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_face_a = _make_face("FaceA")
	_face_b = _make_face("FaceB")
	if _face_a == null or _face_b == null:
		Log.error("拉霸卷轴：卡面控件实例化失败（%s）" % PACKET_SCENE)
		return false
	return true


## 换上下两面（[param current] / [param next] 见 `SlotMachineMode` 的卡面字典）
func set_faces(current: Dictionary, next: Dictionary) -> void:
	_apply_face(_face_a, current, true)
	_apply_face(_face_b, next, false)


## 滚动位置（0..1）；顺带按位置摆两张面
func set_scroll(value: float) -> void:
	_position = value
	_face_a.position = Vector2(0.0, -CARD_SIZE.y * _position)
	_face_b.position = Vector2(0.0, CARD_SIZE.y - CARD_SIZE.y * _position)


func get_scroll() -> float:
	return _position


## 旋转中 / 停稳：两面一起压暗 / 恢复
func set_spinning(spinning: bool) -> void:
	if _spinning == spinning:
		return
	_spinning = spinning
	var tint := SPIN_TINT if spinning else Color.WHITE
	_face_a.modulate = tint
	_face_b.modulate = tint


## 这一卷轴现在停在哪张面上（调试 / 判定用）
func get_face_spec() -> Dictionary:
	if _face_a.card != null:
		return {"card": _face_a.card}
	return {"prize": _face_a.get_slot_prize_style()}


#region 内部
func _make_face(node_name: String) -> SeedPacketWidget:
	var instance := AssetRegistry.instantiate(PACKET_SCENE)
	var face := instance as SeedPacketWidget
	if face == null:
		if instance != null:
			instance.queue_free()
		return null
	face.name = node_name
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(face)
	face.position = Vector2.ZERO
	return face


func _apply_face(face: SeedPacketWidget, spec: Dictionary, is_current: bool) -> void:
	if face == null:
		return
	var key := _spec_key(spec)
	var old_key := _key_a if is_current else _key_b
	if key == old_key:
		return
	if is_current:
		_key_a = key
	else:
		_key_b = key
	var card := _resolve_card(spec)
	if card != null:
		face.apply_card(card)
		face.set_slot_face_mode()
	else:
		face.setup_slot_prize(int(spec.get("prize", 5)))
	face.modulate = SPIN_TINT if _spinning else Color.WHITE
	face.position = Vector2(0.0, -CARD_SIZE.y * _position) if is_current \
		else Vector2(0.0, CARD_SIZE.y - CARD_SIZE.y * _position)


## 卡面字典 → 卡片定义：`{plant_id}` 查登记表，`{card}` 直接用，`{prize}` 不是植物
static func _resolve_card(spec: Dictionary) -> CardDef:
	var card := spec.get("card") as CardDef
	if card != null:
		return card
	var plant_id := StringName(spec.get("plant_id", &""))
	if plant_id == &"":
		return null
	return CardRegistry.find(ModLoader.registries, plant_id)


static func _spec_key(spec: Dictionary) -> String:
	var card := spec.get("card") as CardDef
	if card != null:
		return "card:%s" % String(card.id)
	var plant_id := StringName(spec.get("plant_id", &""))
	if plant_id != &"":
		return "card:%s" % String(plant_id)
	return "prize:%d" % int(spec.get("prize", 5))
#endregion
