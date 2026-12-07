class_name SeedPacketWidget
extends Control
## 卡槽里的一张卡：种子包底板 + 植物卡面 + 价格 + 冷却遮罩。
##
## 口径照原版 `../stabledecompile-master/Lawn/SeedPacket.cpp` 的 `SeedPacket::Draw` /
## `DrawSeedPacket()`：
##   · 底板：普通卡是 `IMAGE_SEEDPACKET_LARGER`（100x140 的 2 倍图，缩一半画），
##     升级卡是 `seeds.png` 第 1 帧（原版的 `IMAGE_SEEDPACKETUPGRADE_LARGER` 本 pak 没有）；
##   · 卡面：原版是 `ReanimatorCache` 的**静态缓存图**（轨道由 `MakeCachedPlantFrame()` 逐植物挑，
##     默认 `anim_idle`、土豆地雷 `anim_armed`；豌豆系再叠一层 `anim_head_idle` 的首帧），
##     这里把 R2GA 场景播到 `CardDef.thumbnail_animation` 第 0 帧后**定格**，不播动画；
##   · 卡面缩放 / 落点：照原版 `DrawSeedPacket()` 的 switch 表（默认 0.5、偏移 (5,9)）；
##   · 价格数字：右沿 `x = 32`、基线 `y = 64`（原版 `aTextOffsetX = 32 - StringWidth`、
##     `aTextOffsetY = ascent + 54` 是**基线**，`Pico129.txt` 的 `LayerSetAscent Main 10` →
##     基线 64，字框 54~66；本场景 `CostLabel` 顶对齐 + 13 号字（ascent 12）→ `offset_top = 52`）；
##   · 冷却：`DrawSeedPacket()` 的 `thePercentDark > 0` 一支会给**整卡**先上 128（×0.5），
##     再把顶部 `round(68 * 剩余比例) + 2` 高那一条重画成 colorize(64)（×0.25）。
##     这里用「整卡 modulate ×0.5 + 顶部黑 50% 遮罩」等价实现（0.5 × 0.5 = 0.25）；
##   · 拿在手上：原版 `SeedPacket::MouseDown` 成功那拍 `Deactivate()`（`mActive = false`、
##     `mRefreshTime = 0`），`Draw()` 算出 `aPercentDark = 1.0` → 顶条盖满整卡，净 ×0.25；
##   · 用不起（阳光不足）：整卡按原版 grayness 128 压暗（×0.5）；与冷却中整卡亮度**一样**，
##     差别只在冷却多一条顶部更暗的条。判据里带 `aDrawCost` —— 传送带 / 老虎机不画价格，
##     整条压暗也就不生效；
##   · 刚能点：原版 `SeedPacket::FlashIfReady()` 贴一张 `IMAGE_SEEDPACKETFLASH` 白闪（`SeedPacketFlash.png`），
##     判据是 `CanPickUp()`（冷却完 + 阳光够），见 `flash_ready()`；
##   · 选卡界面里「已被选走」的格子：留一张整卡压暗的暗版卡（原版 grayness 55，见 `set_ghost_mode()`）。
##
## 卡面底板 / 卡面植物都在 `clip_contents` 里，超出卡片的部分会被裁掉（原版靠 ClipRect）。

## 点这张卡（不管能不能用，交给卡槽栏判）
signal clicked(index: int)

## 原版卡片尺寸（`SEED_PACKET_WIDTH` / `SEED_PACKET_HEIGHT`）
const CARD_SIZE := Vector2(50.0, 70.0)
## 普通 / 升级卡底板图集（9 帧 × 50x70）
const SEEDS_TEXTURE := "res://pak/images/seeds.png"
## 普通卡底板 2 倍图（`IMAGE_SEEDPACKET_LARGER`，100x140，原版按 0.5 缩放画）
const LARGER_TEXTURE := "res://pak/images/SeedPacket_Larger.png"
## `CardDef.get_packet_style()` 的取值（= `seeds.png` 的帧号）
const PACKET_STYLE_UPGRADE := 1
const PACKET_STYLE_NORMAL := 2
## 原版冷却遮罩覆盖卡面顶部的高度（`68 * percentDark`，再 +2）
const MASK_HEIGHT := 68.0
## 冷却遮罩：原版是 colorize(64) 的暗版卡面，等价于 75% 黑（保留下层色彩 ×0.25）
const COOLDOWN_TINT := Color(0.0, 0.0, 0.0, 0.75)
## 用不起时整卡压暗（原版 `aGrayness = 128`，128/255 ≈ 0.5）
const DISABLED_TINT := Color(0.5, 0.5, 0.5, 1.0)
## 选卡里「已经选走」留在格子的暗版卡：原版 `DrawSeedPacket(..., theGrayness = 55, ...)`，
## 55/255 ≈ 0.216，整卡（底板 + 卡面 + 价格）一起压暗
const GHOST_TINT := Color(0.2157, 0.2157, 0.2157, 1.0)
## 教程闪烁一轮的秒数（原版 `GetFlashingColor(mMainCounter, 75)`，75 tick = 0.75 秒）
const TUTORIAL_FLASH_SECONDS := 0.75
## 「刚能点」白闪贴图：原版 `FlashIfReady()` 的 `PARTICLE_SEED_PACKET_FLASH` 用的就是
## `IMAGE_SEEDPACKETFLASH`（`pak/particles/SeedPacketFlash.png`，50x70，与卡面同尺寸）
const FLASH_TEXTURE := "res://pak/particles/SeedPacketFlash.png"
## 白闪淡出时长：原版粒子 `ParticleDuration 25`、`ParticleAlpha 0 1,40 0`
##（轨道时间是百分比 ×0.01，40 即寿命的 40%）→ 25 × 0.4 = 10 tick = 0.1 秒
const READY_FLASH_SECONDS := 0.1
## 卡面植物默认缩放 / 落点（原版 `aScale = 0.5`、`aOffsetX = 5`、`aOffsetY = 8 + 1`）
const THUMBNAIL_DEFAULT_SCALE := 0.5
const THUMBNAIL_DEFAULT_OFFSET := Vector2(5.0, 9.0)
## 卡面植物的缩放 / 落点表：原版 `DrawSeedPacket()` 的 `switch (aSeedType)`
##
## 键 = 植物 id 去掉命名空间（`pvz:tall_nut` → `tall_nut`）；值 = [缩放, 像素偏移]。
## 偏移已经是原版 `aOffsetY + 1` 之后的值，坐标原点 = 植物动画的 (0,0)（R2GA 场景根）。
## 表里没有的植物按默认值（0.5 / (5,9)）——原版同样只有这些特例。
##
## 例外：原版 `MakeCachedPlantFrame()` 还会对个别植物再叠一层「缓存画布」（120x120 画布、
## 额外的缩放与内缩）。只有土豆地雷现在画的是缓存里那条姿势（`card_pose = armed`），
## 所以这一格是两层合成出来的值，不是 switch 表的原数，别照表回填。
const THUMBNAIL_TABLE := {
	&"tall_nut": [0.3, Vector2(12.0, 23.0)],
	&"coffee_bean": [0.55, Vector2(0.0, 10.0)],
	&"cob_cannon": [0.26, Vector2(6.5, 24.0)],
	&"cactus": [0.5, Vector2(9.0, 14.0)],
	## 土豆地雷：原版卡面画 `anim_armed`（出土待爆），这张缓存图是先按 120x120 画布
	## **×0.85**、再把内容与原点各内缩 12px 画好的（`ReanimationLawn.cpp` 的
	## `MakeCachedPlantFrame()`），最后由卡面整体 ×0.4。
	## 这里不经过缓存图，两步合一：缩放 0.4 × 0.85 = **0.34**；
	## 原点 = switch 偏移 (8,13) + 画布多缩的 12px × 0.4 = **(12.8, 17.8)**。
	&"potato_mine": [0.34, Vector2(12.8, 17.8)],
	## 巨型坚果（坚果保龄球2）：原版 `DrawSeedPacket()` 的 `SEED_GIANT_WALLNUT` 分支
	## `aScale *= 0.75` → 0.375，落点 (52, 58+1)
	&"giant_wall_nut": [0.375, Vector2(52.0, 59.0)],
	&"magnet_shroom": [0.5, Vector2(5.0, 13.0)],
	&"pumpkin": [0.4, Vector2(8.0, 13.0)],
	&"chomper": [0.4, Vector2(8.0, 13.0)],
	&"hypno_shroom": [0.4, Vector2(8.0, 13.0)],
	&"spike_rock": [0.4, Vector2(8.0, 13.0)],
	&"fume_shroom": [0.4, Vector2(8.0, 13.0)],
	&"doom_shroom": [0.4, Vector2(8.0, 13.0)],
	&"squash": [0.4, Vector2(8.0, 13.0)],
	&"spikeweed": [0.4, Vector2(8.0, 13.0)],
	&"plantern": [0.4, Vector2(8.0, 13.0)],
	&"torchwood": [0.4, Vector2(8.0, 13.0)],
	&"tangle_kelp": [0.4, Vector2(8.0, 13.0)],
	&"twin_sunflower": [0.45, Vector2(7.0, 15.0)],
	&"gloom_shroom": [0.45, Vector2(7.0, 15.0)],
	&"cattail": [0.45, Vector2(8.0, 14.0)],
	&"umbrella_leaf": [0.5, Vector2(5.0, 11.0)],
	&"kernel_pult": [0.4, Vector2(13.0, 15.0)],
	&"cabbage_pult": [0.4, Vector2(15.0, 15.0)],
	&"melon_pult": [0.35, Vector2(18.0, 20.0)],
	&"winter_melon": [0.35, Vector2(18.0, 20.0)],
	&"grave_buster": [0.4, Vector2(10.0, 16.0)],
	&"split_pea": [0.45, Vector2(12.0, 13.0)],
	&"blover": [0.4, Vector2(8.0, 18.0)],
	&"starfruit": [0.5, Vector2(6.0, 9.0)],
	&"threepeater": [0.5, Vector2(5.0, 11.0)],
	&"gatling_pea": [0.5, Vector2(2.0, 9.0)],
	&"imitater": [0.5, Vector2(5.0, 11.0)],
}

## 卡槽下标（`SeedBank.packets` 的下标）
var index: int = -1
## 本卡的定义
var card: CardDef = null
## 教程是否正指着这张卡：原版 `SeedPacket::Draw()` 在 `TUTORIAL_LEVEL_1_PICK_UP_PEASHOOTER` /
## `TUTORIAL_LEVEL_2_PICK_UP_SUNFLOWER` 状态下把整卡灰度刷成 `GetFlashingColor(mMainCounter, 75)`
##（55..255 之间来回闪）；**状态本身要求 `CanPickUp()`**，冷却中 / 阳光不够时原版停在
## `REFRESH_*` 状态、不闪，见 [method refresh]。
var _tutorial_flash := false
## 上一帧这张卡是不是「能点」（原版 `SeedPacket::CanPickUp()`：冷却完 + 阳光够），
## 用来抓 `FlashIfReady()` 的上升沿
var _pickable := false
## 传送带上的卡（原版 `HasConveyorBeltSeedBank()`）：`Draw()` 里 `aDrawCost = false`，
## 于是「阳光不够就压暗」那一支整条不生效，卡面永远是正常亮度
var _conveyor := false
## 拉霸奖面：0 = 不是奖面，5 = 阳光，6 = 钻石（`seeds.png` 的帧号）
var _slot_prize_style := 0

var _animator: PlantAnimator = null
## 僵尸卡的卡面动画（我是僵尸）
var _zombie_animator: ZombieAnimator = null
## 白闪层：`IMAGE_SEEDPACKETFLASH` 贴图（原版 `FlashIfReady()` 的粒子）
var _flash_overlay: TextureRect = null
var _flash_tween: Tween = null

@onready var _background: TextureRect = $CardBg
@onready var _plant_layer: Control = $PlantLayer
@onready var _cooldown_mask: ColorRect = $CooldownMask
@onready var _cost_label: Label = $CostLabel
@onready var _button: Button = $Button


func _ready() -> void:
	## 原版 `FlashIfReady()` 的白闪粒子是 `IMAGE_SEEDPACKETFLASH`：一张 50x70 的整卡方形白光，
	## 发射器偏移 (25,35) 正好压在卡片中心，所以这里按卡面矩形原尺寸铺一层贴图
	_flash_overlay = TextureRect.new()
	_flash_overlay.name = "ReadyFlash"
	_flash_overlay.texture = AssetRegistry.get_texture(FLASH_TEXTURE)
	_flash_overlay.position = Vector2.ZERO
	_flash_overlay.size = CARD_SIZE
	_flash_overlay.visible = false
	_flash_overlay.modulate = Color.WHITE
	_flash_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_flash_overlay)


## 装配一张卡：底板帧、价格、卡面
##
## [param defer_thumbnail] = true 时先不建卡面植物（选卡界面一次开几十张卡，
## 只给真正落在可视区里的那些建），之后由 [method ensure_thumbnail] 补上。
func setup(packet_index: int, def: CardDef, defer_thumbnail: bool = false) -> bool:
	index = packet_index
	card = def
	if def == null:
		Log.error("SeedPacketWidget：卡片定义为空，卡面无法装配")
		return false
	_background.texture = _make_packet_texture(def.get_packet_style())
	_cost_label.text = str(def.sun_cost)
	if not defer_thumbnail:
		_spawn_thumbnail(def)
	return true


## 补建卡面植物（延迟装配用；已经建过就什么也不做）
func ensure_thumbnail() -> void:
	if card == null:
		return
	if (_animator != null and is_instance_valid(_animator)) \
			or (_zombie_animator != null and is_instance_valid(_zombie_animator)):
		return
	_spawn_thumbnail(card)


## 换一张卡定义重画（模仿者在选卡界面定下模仿对象后，把卡面换成对方的灰版）
##
## 旧的卡面植物拆掉重建：底板帧 / 价格 / 卡面一起换，选卡界面的那张卡也就地变了。
func apply_card(def: CardDef) -> bool:
	if def == null:
		return false
	if _animator != null and is_instance_valid(_animator):
		_animator.queue_free()
		_animator = null
	if _zombie_animator != null and is_instance_valid(_zombie_animator):
		_zombie_animator.queue_free()
		_zombie_animator = null
	card = def
	_slot_prize_style = 0
	_background.texture = _make_packet_texture(def.get_packet_style())
	_cost_label.text = str(def.sun_cost)
	_spawn_thumbnail(def)
	return true


## 选卡界面用：静态展示，不显示冷却遮罩 / 阳光不足压暗（选卡时还没有阳光账本）
##
## 卡槽栏的卡每帧走 [method refresh]；选卡界面的卡只调一次本方法，之后不再刷新。
func set_chooser_mode() -> void:
	_cooldown_mask.visible = false
	modulate = Color.WHITE
	_cost_label.modulate = Color.WHITE
	self_modulate = Color.WHITE


## 整张自定义卡面（僵尸迷阵的「刷新盘面 / 填补弹坑」：卡图本身已含卡框，价格照旧叠在上面）
func set_custom_face(texture_path: String) -> void:
	var texture := AssetRegistry.get_texture(texture_path)
	if texture == null:
		Log.error("SeedPacketWidget：自定义卡面缺失（%s）" % texture_path)
		return
	if _plant_layer.get_node_or_null("CustomFace") != null:
		return
	if _animator != null and is_instance_valid(_animator):
		_animator.visible = false
	if _zombie_animator != null and is_instance_valid(_zombie_animator):
		_zombie_animator.visible = false
	var face := TextureRect.new()
	face.name = "CustomFace"
	face.texture = texture
	face.position = Vector2.ZERO
	face.size = CARD_SIZE
	face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	face.stretch_mode = TextureRect.STRETCH_SCALE
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_plant_layer.add_child(face)


## 传送带上的卡：原版 `SeedPacket::Draw()` 的传送带分支 `aDrawCost = false` —— 不画价格，
## 也就不走 `CanTakeSunMoney()` 那条整卡压暗；`CanPickUp()` 同样不看钱。
func set_conveyor_mode() -> void:
	_conveyor = true
	_cost_label.visible = false
	_cooldown_mask.visible = false
	modulate = Color.WHITE
	self_modulate = Color.WHITE
	## 传送带卡没有「刚能点」这一拍（钱那关本来就不判），先记成能点，免得第一帧刷出白闪
	_pickable = true


## 老虎机（拉霸）的卷轴面：不画价格、不画冷却，点击穿透（卡面由 `SlotMachineMode` 驱动）
##
## 原版 `SeedPacket::Draw()` 的拉霸分支：`aDrawCost = false`，画卡时 `theGrayness = 128`
## （旋转中整面压暗，停稳后才恢复原色；压暗由 `SlotReel` 每帧给 `modulate`）。
func set_slot_face_mode() -> void:
	_conveyor = true
	_slot_prize_style = 0
	_cost_label.visible = false
	_cooldown_mask.visible = false
	_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modulate = Color.WHITE
	self_modulate = Color.WHITE
	_pickable = true


## 把这张卡换成老虎机的「阳光 / 钻石」奖面（原版 `SEED_SLOT_MACHINE_SUN` / `_DIAMOND`）
##
## 两种奖面没有植物卡面：底板直接取 `seeds.png` 的第 5 / 6 帧（原版
## `DrawSeedPacket()` 里 `aPacketBackground = 5 / 6` 那两支），价格与冷却都不画。
func setup_slot_prize(style: int) -> void:
	_clear_thumbnail()
	_slot_prize_style = style
	card = null
	_background.texture = _make_packet_texture(style)
	_cost_label.visible = false
	_cooldown_mask.visible = false
	_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modulate = Color.WHITE
	self_modulate = Color.WHITE
	_pickable = true


## 选卡界面用：留在候选格里的暗版卡（原版 `DrawSeedPacket(..., theGrayness = 55, theDrawCost = true)`）。
## 只当背景板用：整卡压暗，点击穿过（原版这张不是可点控件，选中 / 退回都判 `mChosenSeeds` 的状态）。
func set_ghost_mode() -> void:
	set_chooser_mode()
	modulate = GHOST_TINT
	_button.mouse_filter = Control.MOUSE_FILTER_IGNORE


## 底板贴图：普通卡返回 2 倍图（`TextureRect` 会把它拉到 50x70，等于原版 0.5 缩放）；
## 升级卡的 2 倍图本 pak 没有，退回 `seeds.png` 第 1 帧（同样是 50x70）
func _make_packet_texture(style: int) -> Texture2D:
	if style == PACKET_STYLE_NORMAL:
		var larger := AssetRegistry.get_texture(LARGER_TEXTURE)
		if larger != null:
			return larger
	var source := AssetRegistry.get_texture(SEEDS_TEXTURE)
	if source == null:
		return null
	## `seeds.png` 是 9 帧横排图集，`TextureRect` 不支持区域，套 `AtlasTexture`
	var atlas := AtlasTexture.new()
	atlas.atlas = source
	atlas.region = Rect2(style * CARD_SIZE.x, 0.0, CARD_SIZE.x, CARD_SIZE.y)
	return atlas


## 教程指着这张卡时打开 / 关掉闪烁：真正闪不闪由 [method refresh] 按「这张卡现在能不能点」
## （原版 `CanPickUp()`）判 —— 冷却中 / 阳光不够时原版停在 `REFRESH_*` 状态，不闪
func set_tutorial_flash(active: bool) -> void:
	_tutorial_flash = active


## 每帧刷新：冷却遮罩高度 / 阳光不足灰化 / 拿在手上时的整卡压暗 / 教程闪烁
##
## [param available_sun] = 可支配阳光（余额 + 飞行途中的，原版 `CanTakeSunMoney()` 的口径）；
## [param clock_seconds] 本栏自己的计时（秒），只给教程闪烁取相位用（`GetFlashingColor(..., 75)`）；
## [param ignore_limits] = true 时这张卡的冷却 / 阳光已被模组放行（`card.use_check`，调试页
## 「创造模式」就是这条）：卡面按「能点」画 —— 不画冷却遮罩、不压暗，底下的冷却照常走、
## 阳光照常扣。拿在手上（[param selected]）那层整卡暗版属于原版 `Deactivate()`，照旧保留。
func refresh(packet: SeedPacketState, available_sun: int, selected: bool,
		clock_seconds: float = 0.0, ignore_limits: bool = false) -> void:
	if packet == null or card == null:
		return
	var dark_ratio := packet.get_dark_ratio()
	## 拿在手上 = 原版 `SeedPacket::MouseDown` 成功那拍调了 `Deactivate()`：
	## `mActive = false` 且 `mRefreshTime = 0`，`Draw()` 里 `aPercentDark = 1.0` → 整卡压暗，
	## 直到种下（`WasPlanted()`）或放下（`Activate()`）才恢复成正常卡面。
	if selected:
		dark_ratio = 1.0
	elif ignore_limits:
		dark_ratio = 0.0
	var cooling := dark_ratio > 0.0
	if cooling:
		_cooldown_mask.visible = true
		## 原版 `int aDarknessHeight = FloatRoundToInt(68.0f * thePercentDark) + 2`
		## 遮罩是黑 50%（见 `seed_packet_ui.tscn`）：叠在整卡那层 ×0.5 上正好是原版重画的 64
		_cooldown_mask.size = Vector2(CARD_SIZE.x, float(roundi(MASK_HEIGHT * dark_ratio)) + 2.0)
	else:
		_cooldown_mask.visible = false
	## 原版 `SeedPacket::Draw()`：`(!CanTakeSunMoney(aCost) && aDrawCost) || ...` —— 传送带
	## （`aDrawCost = false`）不参与这一支，卡面保持正常亮度；被模组放行的卡同理（本来就能点）
	var affordable := _conveyor or ignore_limits or available_sun >= card.sun_cost
	## 原版 `SeedPacket::CanPickUp()`：冷却完 + 阳光够（拿在手上 = `Deactivate()` 后不算）
	var pickable := not cooling and affordable
	## 原版 `SeedPacket::FlashIfReady()`：卡从「不能点」变成「能点」那一拍贴一张白闪。
	## `FlashIfReady()` 头一句就是 `if (!CanPickUp()) return;` —— 冷却中 / 阳光不足都不闪，
	## 所以这里只看 `pickable` 的上升沿。
	if pickable and not _pickable:
		flash_ready()
	_pickable = pickable
	## 原版分支顺序：教程闪烁排在「阳光不足压暗」之前，而且闪烁时价格数字一起刷同一个灰度。
	## 教程那张卡只在 `PICK_UP_*` 状态才闪；这个状态是 `FlashIfReady()` / `AddPlant()` 按
	## `CanPickUp()` 切进来的（`TUTORIAL_LEVEL_2_REFRESH_SUNFLOWER` 期间不闪），所以这里同样要求 `pickable`。
	if _tutorial_flash and pickable:
		modulate = GlobalUtils.flashing_color_at(clock_seconds, TUTORIAL_FLASH_SECONDS)
		_cost_label.modulate = Color.WHITE
		return
	## 原版 `DrawSeedPacket()` 的取色顺序：
	##   · `theGrayness != 255`（阳光不够 / 拿在手上被 `Board` 判灰）→ 整卡先按 128 画；
	##   · 否则 `thePercentDark > 0`（冷却中 / 拿在手上）→ **整卡也先按 128 画**；
	##   · 之后不论哪一支，只要 `thePercentDark > 0`，再在顶部
	##     `round(68 * 剩余比例) + 2` 那一条里把底板 + 卡面植物重画成 64。
	## 所以「整卡 ×0.5」= 阳光不够 **或** 冷却中（两者整卡亮度一样，冷却只多那条更暗的顶条）；
	## 顶条由 `CooldownMask`（黑 50%）叠在这层 ×0.5 上 → 净 ×0.25。
	modulate = DISABLED_TINT if (not affordable or cooling) else Color.WHITE
	## 原版冷却中价格数字也按 128 压暗（`else if (aPercentDark > 0)` 那一支）；
	## 阳光不足时整卡已经压暗过，别叠第二次
	_cost_label.modulate = DISABLED_TINT if (cooling and affordable) else Color.WHITE


## 清掉卡面植物（奖面 / 切卡时用）
func _clear_thumbnail() -> void:
	if _animator != null and is_instance_valid(_animator):
		_animator.queue_free()
	_animator = null
	if _zombie_animator != null and is_instance_valid(_zombie_animator):
		_zombie_animator.queue_free()
		_zombie_animator = null


## 卡面动画的根（测试 / 探针用）
func get_thumbnail() -> PlantAnimator:
	return _animator


## 拉霸奖面帧号（0 = 植物面，5 = 阳光，6 = 钻石；调试 / 判定用）
func get_slot_prize_style() -> int:
	return _slot_prize_style


## 僵尸卡的卡面动画根（我是僵尸；测试 / 探针用）
func get_zombie_thumbnail() -> ZombieAnimator:
	return _zombie_animator


## 卡面缩放 / 落点：原版按植物查表（返回值只读：`[缩放, 像素偏移]`）
static func get_thumbnail_transform(plant_id: StringName) -> Array:
	var local := StringName(String(plant_id).get_slice(":", 1))
	if THUMBNAIL_TABLE.has(local):
		return THUMBNAIL_TABLE[local]
	return [THUMBNAIL_DEFAULT_SCALE, THUMBNAIL_DEFAULT_OFFSET]


func _spawn_thumbnail(def: CardDef) -> void:
	if def.source_scene.is_empty():
		return
	## 我是僵尸：僵尸卡的卡面是僵尸 idle 首帧，缩放 / 落点来自原版 DrawSeedPacket 的僵尸表
	if def.is_zombie():
		_zombie_animator = ZombieRegistry.create_animator(ModLoader.registries, def.zombie_id)
		if _zombie_animator == null:
			return
		_zombie_animator.name = "ZombieThumbnail"
		_zombie_animator.scale = Vector2(def.zombie_thumbnail_scale, def.zombie_thumbnail_scale)
		_zombie_animator.position = def.zombie_thumbnail_offset
		_plant_layer.add_child(_zombie_animator)
		_zombie_animator.play_static(def.thumbnail_animation)
		return
	if def.plant_id == &"":
		return
	_animator = PlantRegistry.create_animator(ModLoader.registries, def.plant_id)
	if _animator == null:
		return
	var transform := get_thumbnail_transform(def.plant_id)
	var thumbnail_scale := float(transform[0])
	var thumbnail_offset: Vector2 = transform[1]
	_animator.name = "Thumbnail"
	_animator.scale = Vector2(thumbnail_scale, thumbnail_scale)
	_animator.position = thumbnail_offset
	## 坚果保龄球的爆炸坚果：原版是 Wallnut 叠一层红色滤镜，卡面同样要红
	if def.plant_id == &"pvz:explode_o_nut":
		_animator.modulate = Color(1.0, 0.42, 0.42)
	## 模仿者的复制卡：原版卡面按 `FILTERVARIATION_WASHED_OUT` 洗淡
	## （迷糊菇 / 窝瓜 / 土豆雷 / 大蒜 / 莲叶按 `LESS_WASHED_OUT` 轻一档）
	if def.is_imitater_copy:
		_animator.modulate = Plant.IMITATER_WASHED_TINT
		if def.plant_id in Plant.IMITATER_LESS_WASHED_IDS:
			_animator.modulate = Plant.IMITATER_LESS_WASHED_TINT
	_plant_layer.add_child(_animator)
	## 原版卡面是静态缓存图：播到该动作首帧后定格（默认 `anim_idle`；
	## 土豆地雷是 `anim_armed`；豌豆系要 head_idle 一起，`def.thumbnail_animation` 已经优先取 `full_idle`）
	_animator.play_static(def.thumbnail_animation)


## 原版 `SeedPacket::FlashIfReady()`：卡刚变成「能点」时贴一张白闪
##
## 原版是 `PARTICLE_SEED_PACKET_FLASH` 粒子（`SeedPacketFlash.xml` 只有一个发射器：
## `Image = IMAGE_SEEDPACKETFLASH`、`EmitterOffset (25,35)`、`ParticleDuration 25`、
## `ParticleAlpha 0 1,40 0`）。本工程没有粒子系统，用同一张 `SeedPacketFlash.png`
## 原尺寸盖在卡面上、按原版 alpha 轨道淡出（0.1 秒）。
func flash_ready() -> void:
	if _flash_overlay == null or not is_instance_valid(_flash_overlay):
		return
	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()
	_flash_overlay.visible = true
	_flash_overlay.modulate = Color.WHITE
	_flash_tween = create_tween()
	_flash_tween.tween_property(_flash_overlay, "modulate:a", 0.0, READY_FLASH_SECONDS)
	_flash_tween.tween_callback(_hide_flash)


func _hide_flash() -> void:
	if _flash_overlay != null and is_instance_valid(_flash_overlay):
		_flash_overlay.visible = false


func _on_button_pressed() -> void:
	clicked.emit(index)

