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
##
## 点卡反馈照原版 `SeedPacket::MouseDown` / `Board::TakeSunMoney`：
##   · 拿起成功 → `SOUND_SEEDLIFT`；点不动 → `SOUND_BUZZER`，不出文字；
##   · 点不动的原因如果是**阳光不足** → 阳光数红闪 70 tick（`% 20 < 10` 那几拍画 `Color(255,0,0)`）；
##   · 再点一次同一张（放下）→ `FOLEY_DROP`（= `SOUND_TAP2`）；
##   · 原版没有卡面抖动，冷却只压顶部遮罩、不可用只压整卡，见 `SeedPacketWidget`。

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
## 拉霸关的底板 / 尺寸（原版 `IMAGE_SUNBANK`：78x87 的白纸片，只显示阳光数）
const SUN_BANK_TEXTURE := "res://pak/images/SunBank.png"
const SUN_BANK_SIZE := Vector2(78.0, 87.0)
## 原版右端复制段的宽度（`DrawImage(..., mWidth - 12, ...)`）
const RIGHT_EDGE_WIDTH := 12.0
## 卡片场景（`AssetRegistry.instantiate`）
const PACKET_SCENE := "res://src/battle/card/seed_packet_ui.tscn"
## 拿起卡的音效（原版 `SeedPacket::MouseDown` 成功时 `PlaySample(SOUND_SEEDLIFT)`）
const SEEDLIFT_SOUND := "res://pak/sounds/seedlift.ogg"
## 点不动的蜂鸣（原版冷却中 / 阳光不足 / 种植条件不满足都 `PlaySample(SOUND_BUZZER)`）
const BUZZER_SOUND := "res://pak/sounds/buzzer.ogg"
## 放下手里的卡（原版 `PlayFoley(FOLEY_DROP)`；`TodFoley.cpp` 把它映射到 `SOUND_TAP2` = tap2.ogg）
const DROP_SOUND := "res://pak/sounds/tap2.ogg"
## 阳光不足时原版把 `Board::mOutOfMoneyCounter` 置 70 tick，让阳光数红闪（0.7 秒）
const OUT_OF_MONEY_SECONDS := 0.7
## 红闪节拍：`mOutOfMoneyCounter % 20 < 10` 画红，折成秒是「0.2 秒一周期、前半红」
const OUT_OF_MONEY_BLINK_PERIOD := 0.2
const OUT_OF_MONEY_BLINK_RED := 0.1
## 阳光数颜色：平时黑（原版 `Color(0,0,0)`）/ 不足时红（原版 `Color(255,0,0)`）
const SUN_NORMAL_COLOR := Color(0.0, 0.0, 0.0, 1.0)
const SUN_ALERT_COLOR := Color(1.0, 0.0, 0.0, 1.0)

#region 传送带（原版 `SeedBank::DrawConveyorBelt`）
## 传送带整条宽度（原版 `IMAGE_SEEDBANK` 446 + extra 153）
const CONVEYOR_WIDTH := 599.0
## 传送带底板 / 滚动皮带贴图
const CONVEYOR_BACKDROP := "res://pak/images/ConveyorBelt_backdrop.png"
const CONVEYOR_BELT := "res://pak/images/ConveyorBelt.png"
## 皮带单帧尺寸与帧数：原版 `IMAGE_CONVEYORBELT` 是 502x96、6 帧竖排
## （`DrawImageCel(..., mConveyorBeltCounter / 4 % 6)` → 每帧 502x16，0.04 秒换一帧）
const BELT_FRAME_SIZE := Vector2(502.0, 16.0)
const BELT_FRAME_COUNT := 6
const BELT_FRAME_TIME := 0.04
## 皮带贴图落点（原版 `DrawImage(IMAGE_CONVEYORBELT_backdrop, 83, 0)`、
## `DrawImageCel(IMAGE_CONVEYORBELT, 90, 63, ...)`）
const BELT_BACKDROP_POS := Vector2(83.0, 0.0)
const BELT_POS := Vector2(90.0, 63.0)
## 卡片裁剪区（原版 `SeedBank::Draw()`：画完底板 / 皮带后 `SetClipRect(90, 0, 501, BOARD_HEIGHT)`，
## 画完卡再 `ClearClipRect()`）。新卡从 x≈600 滑进来，不裁就会飘在右边草坪上。
const CONVEYOR_CLIP_POS := Vector2(90.0, 0.0)
const CONVEYOR_CLIP_SIZE := Vector2(501.0, 87.0)
#endregion

## 本栏显示的逻辑状态
var bank: SeedBank = null
## 已建好的卡片控件（下标 = 卡槽下标）
var _packets: Array[SeedPacketWidget] = []
## 阳光数红闪还剩多少秒（`Board::mOutOfMoneyCounter`）
var _out_of_money_seconds: float = 0.0
## 本栏自己的计时（秒）：教程闪烁的相位
var _clock_seconds: float = 0.0
## 教程正指着哪张卡（-1 = 没有）；那张卡按原版 `GetFlashingColor()` 刷灰度
var _tutorial_flash_index: int = -1
## 阳光数当前是否画红（只在变化时改主题色覆盖）
var _sun_alert: bool = false

## 传送带视觉层（底板 + 皮带）
var _conveyor_layer: Control = null
## 传送带卡片裁剪层（`clip_contents`；卡面挂这里面，x 以裁剪区左沿为 0）
var _conveyor_clip: Control = null
## 皮带图集（每帧只改 `region.y`，6 帧竖排）
var _belt_texture: AtlasTexture = null
var _belt_time := 0.0
## 当前 UI 是按哪一版名单建的
var _built_conveyor_version: int = -1
## 已经订阅过「刚够买」信号的账本（换卡组时是同一个 `SeedBank`，别重复连）
var _flash_bank: SeedBank = null

@onready var _background: TextureRect = $Bg
@onready var _background_extension: TextureRect = $BgExtension
@onready var _sun_label: Label = $SunLabel
@onready var _packet_layer: Control = $PacketLayer


## 装配：按 `bank` 里的卡片建卡槽
func setup(seed_bank: SeedBank) -> void:
	_clear_packets()
	bank = seed_bank
	_bind_flash_signal(seed_bank)
	## 换一批卡（选卡写回）后旧的教程下标不再有效，由宿主需要时重新指
	_tutorial_flash_index = -1
	if bank != null and bank.is_conveyor:
		_setup_conveyor()
		return
	## 拉霸：底板换 SunBank（78x87），三张固定卡不画成静态卡面 —— 卷轴 / 拉杆 / 机身
	## 由 `SlotMachineMode` 建成 `SlotMachineView` 挂在本栏上（见 `attach_slot_view()`）
	if bank != null and bank.is_slot_machine:
		_setup_slot_machine()
		return
	_clear_conveyor_ui()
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


## 传送带：藏掉木条 / 阳光数，换 ConveyorBelt 底板 + 滚动皮带，再按名单建卡
func _setup_conveyor() -> void:
	_clear_conveyor_ui()
	_background.visible = false
	_background_extension.visible = false
	_sun_label.visible = false
	size = Vector2(CONVEYOR_WIDTH, BANK_SIZE.y)
	_packet_layer.size = size

	_conveyor_layer = Control.new()
	_conveyor_layer.name = "ConveyorLayer"
	_conveyor_layer.size = size
	_conveyor_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_conveyor_layer)
	move_child(_conveyor_layer, 0)

	var backdrop := TextureRect.new()
	backdrop.name = "Backdrop"
	backdrop.texture = AssetRegistry.get_texture(CONVEYOR_BACKDROP)
	backdrop.position = BELT_BACKDROP_POS
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if backdrop.texture != null:
		backdrop.size = backdrop.texture.get_size()
	_conveyor_layer.add_child(backdrop)

	var belt := TextureRect.new()
	belt.name = "Belt"
	belt.position = BELT_POS
	belt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sheet := AssetRegistry.get_texture(CONVEYOR_BELT)
	if sheet != null:
		_belt_texture = AtlasTexture.new()
		_belt_texture.atlas = sheet
		_belt_texture.region = Rect2(0.0, 0.0, BELT_FRAME_SIZE.x, BELT_FRAME_SIZE.y)
		belt.texture = _belt_texture
		belt.size = BELT_FRAME_SIZE
	_conveyor_layer.add_child(belt)
	_belt_time = 0.0

	## 卡面单独放一层裁掉右半边：原版在画卡之前 SetClipRect(90, 0, 501, ...)，
	## 还没滑到皮带上的新卡只露已进入区域的那条，不会整张悬在草坪上
	_conveyor_clip = Control.new()
	_conveyor_clip.name = "ConveyorClip"
	_conveyor_clip.position = CONVEYOR_CLIP_POS
	_conveyor_clip.size = CONVEYOR_CLIP_SIZE
	_conveyor_clip.clip_contents = true
	_conveyor_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_conveyor_clip)

	_rebuild_conveyor_packets()
	_refresh()


## 拉霸：只换底板，卡面 / 机身由 `SlotMachineView` 盖在上面画
##
## 原版 `SeedBank::Draw()` 拉霸分支（`SeedPacket.cpp:1015`）：先画 `IMAGE_SUNBANK`（78x87），
## 再把三张卡按 `x = 247 + 59i` 摆好，最后把 `IMAGE_SLOT_MACHINE` 压上去。
## 本作把「卡 + 机身」整包交给 `SlotMachineView`，这里只负责底板与尺寸。
func _setup_slot_machine() -> void:
	_clear_conveyor_ui()
	_background.texture = AssetRegistry.get_texture(SUN_BANK_TEXTURE)
	_background.size = SUN_BANK_SIZE
	_background_extension.visible = false
	_packet_layer.visible = false
	_sun_label.visible = true
	## 整条仍按 446 占位：HUD 的铲子 / 菜单 / 卡槽点击区都按这条宽度算，拉霸关了铲子但别挪木牌
	size = BANK_SIZE
	_refresh()


## 把拉霸视图挂到本栏上（`SlotMachineMode` 建好后调一次；同栏重复调只保留最新一层）
func attach_slot_view(view: Control) -> void:
	if view == null:
		return
	view.name = "SlotMachineView"
	var old := get_node_or_null("SlotMachineView")
	if old != null and old != view:
		old.queue_free()
	if view.get_parent() != self:
		add_child(view)
	view.position = Vector2.ZERO


## 名单变了（抽到 / 用掉一张）就整排重建；传送带位置由每帧从 `SeedBank` 读取
func _rebuild_conveyor_packets() -> void:
	_clear_packets()
	if bank == null:
		return
	for i in bank.get_count():
		var card := bank.get_card(i)
		var widget := AssetRegistry.instantiate(PACKET_SCENE) as SeedPacketWidget
		if widget == null:
			Log.error("SeedBankWidget：传送带第 %d 张卡的卡面场景建不起来" % i)
			continue
		_conveyor_clip.add_child(widget)
		widget.setup(i, card)
		widget.set_conveyor_mode()
		widget.position = Vector2(bank.get_conveyor_offset(i) - CONVEYOR_CLIP_POS.x, 8.0)
		widget.clicked.connect(_on_packet_clicked)
		_packets.append(widget)
	_built_conveyor_version = bank.conveyor_version


## 每帧把卡面挪到传送带上的当前 x，并滚动皮带
func _process_conveyor(delta: float) -> void:
	if _belt_texture != null:
		_belt_time += delta
		var frame := int(_belt_time / BELT_FRAME_TIME) % BELT_FRAME_COUNT
		_belt_texture.region = Rect2(0.0, BELT_FRAME_SIZE.y * float(frame),
			BELT_FRAME_SIZE.x, BELT_FRAME_SIZE.y)
	if bank == null:
		return
	if bank.conveyor_version != _built_conveyor_version:
		_rebuild_conveyor_packets()
	for i in _packets.size():
		if i >= bank.get_count():
			break
		_packets[i].position.x = bank.get_conveyor_offset(i) - CONVEYOR_CLIP_POS.x


func _clear_conveyor_ui() -> void:
	if _conveyor_clip != null and is_instance_valid(_conveyor_clip):
		_conveyor_clip.queue_free()
	_conveyor_clip = null
	if _conveyor_layer != null and is_instance_valid(_conveyor_layer):
		_conveyor_layer.queue_free()
	_conveyor_layer = null
	_belt_texture = null
	_belt_time = 0.0
	_built_conveyor_version = -1
	_background.visible = true
	_sun_label.visible = true


## 选卡界面打开时：卡片由选卡界面自己画在卡槽位置上，这里先藏起来（底板 / 阳光数仍显示）
func set_packets_visible(value: bool) -> void:
	## 拉霸：卡面层永远藏（三根卷轴由 `SlotMachineView` 自己画），选卡模式切换也不许把它翻出来
	if bank != null and bank.is_slot_machine:
		value = false
	_packet_layer.visible = value
	if _conveyor_clip != null and is_instance_valid(_conveyor_clip):
		_conveyor_clip.visible = value


## 只藏 / 只露某一张卡（僵尸迷阵：开局三张升级 + 刷新不出现，第一次配对后才露出来；
## 填坑卡要等第一个弹坑出现才露）。底板与阳光数不受影响。
func set_packet_visible(index: int, value: bool) -> void:
	if index < 0 or index >= _packets.size():
		return
	var widget := _packets[index] as Control
	if widget != null:
		widget.visible = value


## 把某一张卡整张换成自定义卡面（僵尸迷阵的「刷新盘面 / 填补弹坑」）
func set_packet_face(index: int, texture_path: String) -> void:
	if index < 0 or index >= _packets.size():
		return
	var widget := _packets[index] as SeedPacketWidget
	if widget != null:
		widget.set_custom_face(texture_path)


## 键盘选卡（默认数字 1~0）：走和点卡**完全相同**的一条路 ——
## 能拿就拿起（`SOUND_SEEDLIFT`）、再按一次放下（`FOLEY_DROP`）、不能用就蜂鸣 + 阳光数红闪。
##
## 越界 / 卡槽还没建时静默忽略；「现在能不能选」由宿主把关（选卡界面 / 暂停 / 未放开操作）。
func activate_packet(index: int) -> void:
	if bank == null or index < 0 or index >= _packets.size():
		return
	_on_packet_clicked(index)


## 每帧只刷新显示：冷却由 `BattleManager` 统一推进（卡槽状态只有一个推进口）
func _process(delta: float) -> void:
	if bank == null:
		return
	_advance_clock(delta)
	if bank.is_conveyor:
		_process_conveyor(delta)
	_refresh()


#region 教程闪烁（原版 `SeedPacket::Draw()` 的 PICK_UP 状态）
## 让某张卡按原版 `GetFlashingColor(mMainCounter, 75)` 闪（灰度 55..255 来回）；
## [param plant_id] 传空 = 全部不闪
func set_tutorial_flash(plant_id: StringName) -> void:
	_tutorial_flash_index = find_packet_index(plant_id)


## 某张植物卡在屏幕上的矩形（教程箭头按它摆位）；卡槽里没有这张卡返回空矩形
func get_card_rect(plant_id: StringName) -> Rect2:
	return get_packet_rect(find_packet_index(plant_id))


## 卡槽里某个植物 id 的下标（-1 = 没有）
func find_packet_index(plant_id: StringName) -> int:
	if bank == null or plant_id == &"":
		return -1
	for i in bank.packets.size():
		var card := bank.get_card(i)
		if card != null and card.plant_id == plant_id:
			return i
	return -1


## 第 [param index] 张卡在屏幕上的矩形（箭头跟着卡槽栏滑入 / 滑出）
func get_packet_rect(index: int) -> Rect2:
	if index < 0 or index >= _packets.size():
		return Rect2()
	var widget := _packets[index]
	if widget == null or not is_instance_valid(widget):
		return Rect2()
	return widget.get_global_rect()
#endregion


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
	_refresh_sun_alert()
	## 卡面灰不灰看「可支配」（含飞行途中的阳光），数字仍只显示到账的余额 ——
	## 原版 `Draw()` 判 `CanTakeSunMoney()`，`mSunMoney` 那条数字是另一处
	var available := bank.get_available_sun()
	for i in _packets.size():
		if i >= bank.packets.size():
			break
		_packets[i].set_tutorial_flash(i == _tutorial_flash_index)
		## 冷却 / 阳光被模组放行（`card.use_check`）的卡照常亮度画：不压暗、不画冷却遮罩
		_packets[i].refresh(bank.packets[i], available, i == bank.selected_index,
			_clock_seconds, bank.is_use_ignored(i))


## 点卡：能够就拿起（`SOUND_SEEDLIFT`），点不动就蜂鸣（`SOUND_BUZZER`），
## 阳光不足再让阳光数红闪；再点同一张 = 放下（`FOLEY_DROP`）。
##
## 判定顺序照原版 `SeedPacket::MouseDown`：先看冷却（`!mActive`），再看钱
## （`CanTakeSunMoney`，这一支才置 `mOutOfMoneyCounter`），最后才是种植条件。
func _on_packet_clicked(index: int) -> void:
	if bank == null:
		return
	if not bank.select(index):
		_play_sfx(BUZZER_SOUND)
		var packet := bank.packets[index] if index >= 0 and index < bank.packets.size() else null
		var card := bank.get_card(index)
		if packet != null and packet.is_ready() and card != null \
				and bank.get_available_sun() < card.sun_cost:
			_start_out_of_money_blink()
		packet_rejected.emit(index, bank.get_reject_reason(index))
		return
	if bank.selected_index == index:
		_play_sfx(SEEDLIFT_SOUND)
		packet_selected.emit(index, bank.get_card(index))
	else:
		_play_sfx(DROP_SOUND)
		packet_deselected.emit()


## 阳光不足：原版 `Board::mOutOfMoneyCounter = 70`，0.7 秒内阳光数按「0.2 秒一周期、前半红」闪
func _start_out_of_money_blink() -> void:
	_out_of_money_seconds = OUT_OF_MONEY_SECONDS


## 拉霸拉不动时让阳光数红闪（与点卡点不动同一条 `mOutOfMoneyCounter`）
func flash_out_of_money() -> void:
	_start_out_of_money_blink()


## 订阅账本的「刚够买」信号：收一颗阳光把某几张卡送进可购买区间时，那几张白闪一下
func _bind_flash_signal(seed_bank: SeedBank) -> void:
	if _flash_bank == seed_bank:
		return
	if _flash_bank != null and _flash_bank.packets_now_affordable.is_connected(_on_packets_affordable):
		_flash_bank.packets_now_affordable.disconnect(_on_packets_affordable)
	_flash_bank = seed_bank
	if _flash_bank != null:
		_flash_bank.packets_now_affordable.connect(_on_packets_affordable)


func _on_packets_affordable(indices: Array[int]) -> void:
	for i in indices:
		if i < 0 or i >= _packets.size():
			continue
		var widget := _packets[i]
		if widget != null and is_instance_valid(widget):
			widget.flash_ready()


## 推进计时（秒）：`_clock_seconds` 给教程闪烁取相位，顺带倒计时阳光数红闪
##（红闪到 0 时颜色由 `_refresh_sun_alert()` 收回黑色）
func _advance_clock(delta: float) -> void:
	_clock_seconds += delta
	if _out_of_money_seconds > 0.0:
		_out_of_money_seconds = maxf(_out_of_money_seconds - delta, 0.0)


## 阳光数颜色：原版 `mOutOfMoneyCounter > 0 && mOutOfMoneyCounter % 20 < 10` → 红
func _refresh_sun_alert() -> void:
	var alert := _out_of_money_seconds > 0.0 \
		and fmod(_out_of_money_seconds, OUT_OF_MONEY_BLINK_PERIOD) < OUT_OF_MONEY_BLINK_RED
	if alert == _sun_alert:
		return
	_sun_alert = alert
	_sun_label.add_theme_color_override("font_color", SUN_ALERT_COLOR if alert else SUN_NORMAL_COLOR)


func _play_sfx(path: String) -> void:
	var stream := AssetRegistry.get_audio(path)
	if stream != null:
		SoundManager.play_sfx_with_pool(stream)


func _clear_packets() -> void:
	for widget: SeedPacketWidget in _packets:
		if is_instance_valid(widget):
			widget.queue_free()
	_packets.clear()
