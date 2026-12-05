class_name SeedPacketWidget
extends Control
## 卡槽里的一张卡：种子包底板 + 植物卡面 + 价格 + 冷却遮罩。
##
## 坐标 / 尺寸按原版 `SeedPacket`：50x70，价格中心在 x=32、底部基线 y≈54+ascent；
## 底板从 `pak/images/seeds.png` 取帧（升级卡 1、普通卡 2，都是 50x70）。
##
## 卡面直接实例化植物动画场景（R2GA 产物）并播 idle：原版是静态缓存图，这里会动
## （原因与后续做法见 `docs/模块/卡槽.md`）。整株缩放 0.5、根落在卡面中下部，
## 根 `clip_contents = true` 把超出卡面的部分裁掉。

## 点这张卡（不管能不能用，交给卡槽栏判）
signal clicked(index: int)

## 原版卡片尺寸（`SEED_PACKET_WIDTH` / `SEED_PACKET_HEIGHT`）
const CARD_SIZE := Vector2(50.0, 70.0)
## 普通 / 升级卡底板图集（9 帧 × 50x70）
const SEEDS_TEXTURE := "res://pak/images/seeds.png"
## 原版冷却遮罩覆盖卡面顶部的高度（`68 * percentDark + 2`）
const MASK_HEIGHT := 68.0
## 卡面植物缩放 / 落点（原版会按植物改缩放与偏移，这里统一，见文档差异）
## R2GA 场景的原点在植物左上方，内容向右下展开，所以要往左上挪一截才落在卡中间。
const THUMBNAIL_SCALE := 0.6
const THUMBNAIL_POSITION := Vector2(9.0, 26.0)

## 卡槽下标（`SeedBank.packets` 的下标）
var index: int = -1
## 本卡的定义
var card: CardDef = null

var _animator: PlantAnimator = null

@onready var _background: TextureRect = $CardBg
@onready var _plant_layer: Control = $PlantLayer
@onready var _cooldown_mask: ColorRect = $CooldownMask
@onready var _cost_label: Label = $CostLabel
@onready var _button: Button = $Button


## 装配一张卡：底板帧、价格、卡面动画
func setup(packet_index: int, def: CardDef) -> bool:
	index = packet_index
	card = def
	if def == null:
		Log.error("SeedPacketWidget：卡片定义为空，卡面无法装配")
		return false
	_background.texture = _make_packet_texture(def.get_packet_style())
	_cost_label.text = str(def.sun_cost)
	_spawn_thumbnail(def)
	return true


## 底板帧：`seeds.png` 是 9 帧横排图集，`TextureRect` 不支持区域，套 `AtlasTexture`
func _make_packet_texture(style: int) -> Texture2D:
	var atlas_source := AssetRegistry.get_texture(SEEDS_TEXTURE)
	if atlas_source == null:
		return null
	var atlas := AtlasTexture.new()
	atlas.atlas = atlas_source
	atlas.region = Rect2(style * CARD_SIZE.x, 0.0, CARD_SIZE.x, CARD_SIZE.y)
	return atlas


## 每帧刷新：冷却遮罩高度 / 阳光不足灰化 / 拿起高亮
func refresh(packet: SeedPacketState, sun: int, selected: bool) -> void:
	if packet == null or card == null:
		return
	var dark_ratio := packet.get_dark_ratio()
	if dark_ratio > 0.001:
		_cooldown_mask.visible = true
		_cooldown_mask.size = Vector2(CARD_SIZE.x, MASK_HEIGHT * dark_ratio + 2.0)
	else:
		_cooldown_mask.visible = false
	var usable := packet.is_ready() and sun >= card.sun_cost
	modulate = Color.WHITE if usable else Color(0.55, 0.55, 0.55, 1.0)
	if selected and usable:
		self_modulate = Color(1.2, 1.2, 1.1, 1.0)
		z_index = 1
	else:
		self_modulate = Color.WHITE
		z_index = 0


## 卡面动画的根（测试 / 探针用）
func get_thumbnail() -> PlantAnimator:
	return _animator


func _spawn_thumbnail(def: CardDef) -> void:
	if def.source_scene.is_empty() or def.plant_id == &"":
		return
	_animator = PlantRegistry.create_animator(ModLoader.registries, def.plant_id)
	if _animator == null:
		return
	_animator.name = "Thumbnail"
	_animator.scale = Vector2(THUMBNAIL_SCALE, THUMBNAIL_SCALE)
	_animator.position = THUMBNAIL_POSITION
	_plant_layer.add_child(_animator)
	_animator.play_idle()


func _on_button_pressed() -> void:
	clicked.emit(index)
