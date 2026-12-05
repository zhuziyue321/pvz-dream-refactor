class_name SeedBankWidget
extends Control
## 出战卡槽栏（原版 `SeedBank`）：左上角一条木条 + 卡槽里的种子包 + 阳光数。
##
## 布局逐项照原版：
##   · 底图 `pak/images/SeedBank.png` 446x87，位置 (0,0)（挂在本控件里，由战斗场景把本控件
##     对齐到底图左沿 —— 800x600 底图在 1066 视口里居中，左沿是 133，见 `模块/战斗.md`）；
##   · 卡片 y = 8，x 按 `Board::GetSeedPacketPositionX()`；
##   · 卡槽 > 6 时底图右端延长（`Board::GetSeedBankExtraWidth()`），右端 12px 复制一段；
##   · 阳光数字画在底图左侧那叠白纸的中央（原版 (34,78) 居中）。
##
## 本控件**只管表现与点击**：状态都在 `SeedBank` 里，点卡交给 `select()`，
## 拿起的结果通过信号告诉战斗场景（种植还没接，见 `docs/模块/卡槽.md`）。

## 拿起一张卡（index, card）
signal packet_selected(index: int, card: CardDef)
## 放下手里的卡
signal packet_deselected
## 点了一张现在不能用的卡（原因已拼好）
signal packet_rejected(index: int, reason: String)

## 卡槽底板原始尺寸（`IMAGE_SEEDBANK`）
const BANK_SIZE := Vector2(446.0, 87.0)
## 底板贴图路径（卡槽 > 6 时右端要复制一段）
const BANK_TEXTURE := "res://pak/images/SeedBank.png"
## 原版右端复制段的宽度（`DrawImage(..., mWidth - 12, ...)`）
const RIGHT_EDGE_WIDTH := 12.0
## 卡片场景（`AssetRegistry.instantiate`）
const PACKET_SCENE := "res://src/battle/card/seed_packet_ui.tscn"

## 本栏显示的逻辑状态
var bank: SeedBank = null
## 已建好的卡片控件（下标 = 卡槽下标）
var _packets: Array[SeedPacketWidget] = []

@onready var _background: TextureRect = $Bg
@onready var _background_extension: TextureRect = $BgExtension
@onready var _sun_label: Label = $SunLabel
@onready var _packet_layer: Control = $PacketLayer


## 装配：按 `bank` 里的卡片建卡槽
func setup(seed_bank: SeedBank) -> void:
	_clear_packets()
	bank = seed_bank
	if bank == null or bank.packets.is_empty():
		Log.warn("SeedBankWidget：卡槽状态为空，本栏只画底板")
		return
	var count := bank.get_count()
	var extra := get_extra_width(count)
	size = Vector2(BANK_SIZE.x + extra, BANK_SIZE.y)
	_background.size = BANK_SIZE
	_background_extension.visible = false
	if extra > 0:
		_background_extension.visible = true
		_background_extension.position = Vector2(BANK_SIZE.x - RIGHT_EDGE_WIDTH, 0.0)
		_background_extension.size = Vector2(extra + RIGHT_EDGE_WIDTH, BANK_SIZE.y)
		_background_extension.texture = _make_extension_texture(extra)
	for i in count:
		var card := bank.get_card(i)
		var widget := AssetRegistry.instantiate(PACKET_SCENE) as SeedPacketWidget
		if widget == null:
			Log.error("SeedBankWidget：第 %d 张卡的卡面场景建不起来" % i)
			continue
		## 先入树再 setup：卡面脚本的 `@onready` 节点在入树后才拿到
		_packet_layer.add_child(widget)
		widget.setup(i, card)
		widget.position = Vector2(get_packet_x(count, i), 8.0)
		widget.clicked.connect(_on_packet_clicked)
		_packets.append(widget)
	_refresh()


## 选卡界面打开时：卡片由选卡界面自己画在卡槽位置上，这里先藏起来（底板 / 阳光数仍显示）
func set_packets_visible(value: bool) -> void:
	_packet_layer.visible = value


## 每帧只刷新显示：冷却由 `BattleManager` 统一推进（卡槽状态只有一个推进口）
func _process(_delta: float) -> void:
	if bank == null:
		return
	_refresh()


## 原版 `Board::GetSeedPacketPositionX()`
static func get_packet_x(packet_count: int, index: int) -> float:
	if packet_count <= 7:
		return index * 59.0 + 85.0
	if packet_count == 8:
		return index * 54.0 + 81.0
	if packet_count == 9:
		return index * 52.0 + 80.0
	return index * 51.0 + 79.0


## 原版 `Board::GetSeedBankExtraWidth()`
static func get_extra_width(packet_count: int) -> float:
	if packet_count <= 6:
		return 0.0
	if packet_count == 7:
		return 60.0
	if packet_count == 8:
		return 76.0
	if packet_count == 9:
		return 112.0
	return 153.0


## 右端复制段：源图从 `W - 12 - extra` 起取 `extra + 12` 宽（照原版再画一次，不是拉伸）
func _make_extension_texture(extra: float) -> Texture2D:
	var source := AssetRegistry.get_texture(BANK_TEXTURE)
	if source == null:
		return null
	var atlas := AtlasTexture.new()
	atlas.atlas = source
	atlas.region = Rect2(BANK_SIZE.x - RIGHT_EDGE_WIDTH - extra, 0.0,
		extra + RIGHT_EDGE_WIDTH, BANK_SIZE.y)
	return atlas


func _refresh() -> void:
	if bank == null:
		return
	var sun_text := str(bank.sun)
	if _sun_label.text != sun_text:
		_sun_label.text = sun_text
	for i in _packets.size():
		if i >= bank.packets.size():
			break
		_packets[i].refresh(bank.packets[i], bank.sun, i == bank.selected_index)


func _on_packet_clicked(index: int) -> void:
	if bank == null:
		return
	if not bank.select(index):
		packet_rejected.emit(index, bank.get_reject_reason(index))
		return
	if bank.selected_index == index:
		packet_selected.emit(index, bank.get_card(index))
	else:
		packet_deselected.emit()


func _clear_packets() -> void:
	for widget: SeedPacketWidget in _packets:
		if is_instance_valid(widget):
			widget.queue_free()
	_packets.clear()
