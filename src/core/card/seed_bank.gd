class_name SeedBank
extends RefCounted
## 出战卡槽的**逻辑状态**：阳光余额 + 几张卡各自的冷却 / 当前拿起的是哪一张。
##
## 不知道节点、不知道鼠标：表现层（`src/battle/card/seed_bank_ui.gd`）每帧读它，
## 玩家点卡走 `select()`；真正把卡用掉（种植）走 `try_use()`，本任务还没接草坪，
## 所以 UI 不调 `try_use()`，接口先留给种植系统。
##
## 阳光账本：原版 `Board::mSunMoney`。初始值来自关卡脚本（`BattleLevel.starting_sun`），
## 之后的掉落 / 收集由阳光系统调 `add_sun()`，本类不自己产阳光。

## 阳光余额变化（捡阳光 / 种植物扣费）
signal sun_changed(value: int)
## 某张卡的冷却状态变了（本帧刚好冷却完）
signal packet_ready(index: int)
## 当前拿起的卡变了（-1 = 没有拿起任何卡）
signal selection_changed(index: int)

## 阳光余额（原版 `mSunMoney`）
var sun: int = 0
## 卡槽里的卡（顺序 = 卡槽从左到右）
var packets: Array[SeedPacketState] = []
## 当前拿起的卡槽下标（-1 = 空手）
var selected_index: int = -1


## 装配：卡片列表 + 初始阳光
func setup(cards: Array[CardDef], starting_sun: int) -> bool:
	packets.clear()
	selected_index = -1
	sun = maxi(starting_sun, 0)
	for card: CardDef in cards:
		if card == null:
			continue
		var packet := SeedPacketState.new()
		if not packet.setup(card):
			continue
		packet.start_initial_cooldown()
		packets.append(packet)
	if packets.is_empty():
		Log.error("SeedBank：卡槽装配失败，没有任何有效卡片")
		return false
	return true


## 每帧推进全部卡的冷却（暂停 / 非战斗时由调用方决定要不要调）
func advance(delta: float) -> void:
	if delta <= 0.0:
		return
	for i in packets.size():
		if packets[i].advance(delta):
			packet_ready.emit(i)


## 设置阳光余额（掉落收集 / 存档恢复 / 调试）
func set_sun(value: int) -> void:
	var next := maxi(value, 0)
	if next == sun:
		return
	sun = next
	sun_changed.emit(sun)


## 增加 / 减少阳光（负数就是扣）
func add_sun(amount: int) -> void:
	set_sun(sun + amount)


## 这张卡现在能不能点：冷却完 + 阳光够
func can_use(index: int) -> bool:
	return get_reject_reason(index).is_empty()


## 不能点的原因（空串 = 能点）；给 UI 弹提示用
func get_reject_reason(index: int) -> String:
	if index < 0 or index >= packets.size():
		return "卡槽里没有这张卡"
	var packet := packets[index]
	if packet.card == null:
		return "卡片数据缺失"
	if not packet.is_ready():
		return "%s 还在冷却（还剩 %.1f 秒）" % [packet.card.display_name, packet.cooldown_left]
	if sun < packet.card.sun_cost:
		return "阳光不足：%s 需要 %d" % [packet.card.display_name, packet.card.sun_cost]
	return ""


## 点卡：没拿起就拿起，已拿起同一张就放下；点不动时返回 false（原因走 `get_reject_reason()`）
func select(index: int) -> bool:
	if index == selected_index:
		selected_index = -1
		selection_changed.emit(selected_index)
		return true
	if not can_use(index):
		return false
	selected_index = index
	selection_changed.emit(selected_index)
	return true


## 放下手里的卡
func clear_selection() -> void:
	if selected_index == -1:
		return
	selected_index = -1
	selection_changed.emit(selected_index)


## 把第 [param index] 张卡用掉：扣阳光 + 进入冷却；失败返回 false
##
## 留给种植系统调用（草坪层点下格子的那一刻）。本任务卡槽只负责到「拿起」
## 与状态展示，不调本方法。
func try_use(index: int) -> bool:
	if not can_use(index):
		return false
	var packet := packets[index]
	set_sun(sun - packet.card.sun_cost)
	packet.start_cooldown(packet.card.refresh_seconds)
	if selected_index == index:
		selected_index = -1
		selection_changed.emit(selected_index)
	return true


func get_card(index: int) -> CardDef:
	if index < 0 or index >= packets.size():
		return null
	return packets[index].card


func get_count() -> int:
	return packets.size()
