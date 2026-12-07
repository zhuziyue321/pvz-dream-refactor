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
## 收一颗阳光后，这几张卡**刚好**买得起（原版 `Coin::Collect()` → `SeedPacket::FlashIfReady()`）
signal packets_now_affordable(indices: Array[int])

## 阳光上限（原版 `Board::AddSunMoney()` 的 `mSunMoney > 9990` 截断）
const SUN_CAP := 9990

## 阳光余额（原版 `mSunMoney`）
var sun: int = 0
## 已经被点走、还在飞向卡槽的阳光（原版 `CountSunBeingCollected()`）
##
## 不并进 [member sun]（卡槽数字要等飞到才跳），但**算可支配**：
## 原版 `CanTakeSunMoney()` 就是 `mSunMoney + CountSunBeingCollected()`，
## 所以点下阳光那一拍种子包就能解灰、能拿起来。
var pending_sun: int = 0
## 卡槽里的卡（顺序 = 卡槽从左到右）
var packets: Array[SeedPacketState] = []
## 当前拿起的卡槽下标（-1 = 空手）
var selected_index: int = -1

## `card.use_check` 的结果缓存：`index -> {sig, ignored}`
##
## UI 每帧读 [method is_use_ignored]，不能每帧问模组；按「冷却中 / 可支配阳光」这两类
## 稳定状态缓存，状态变了才重新发事件。
var _use_check_cache: Dictionary = {}

#region 传送带（原版 `SeedBank::mConveyorBelt`）
## 传送带模式：卡片不要阳光、不进冷却，按时间从右侧滑入
var is_conveyor: bool = false
## 拉霸模式：三格是卷轴，卡面只当图案，**不能点、不能直接种**（原版 `CanPickUp()` 恒 false）
var is_slot_machine: bool = false
## 传送带卡池（`CardDef`）；点卡 / 抽卡都从这里取
var conveyor_pool: Array[CardDef] = []
## 抽卡权重（每项 `{card: StringName, weight: int}`；空 = 等概率）
var conveyor_weights: Array[Dictionary] = []
## 每张卡的滑动偏移（原版 `mOffsetX`；0 = 已滑到基准位，越大越靠右）
var conveyor_offsets: Array[float] = []
## 卡片名单变化（抽到新卡 / 用掉一张）时 +1，UI 据此重建控件
var conveyor_version: int = 0
## 传送带是否暂停：原版 `mConveyorBeltCounter` 从开战才走，过场 / 铲子教学期间皮带不动
var conveyor_paused: bool = false
## 补卡间隔倍率（1 = 原速；5-10 僵王战 0.875，原版 `aConveyorSpeedMultiplier`）
var conveyor_interval_scale: float = 1.0
## 抽卡前的权重钩子：`Callable(card_id, weight, bank, battlefield) -> int`（0 = 本次不抽）
var conveyor_weight_rule: Callable = Callable()
## 权重钩子读场面用的战斗管理器（由宿主在 `setup_conveyor()` 后注入）
var conveyor_context: Node = null
## 上一张放上传送带的卡（原版 `SeedBank::mLastConveyorSeedType`；5-10 的权重规则
## 用它做「连出两张同样的 → 后一张减半」）
var last_conveyor_card: StringName = &""

## 每张卡的基准 X（原版 `Board::GetSeedPacketPositionX()` 的传送带分支：
## `theIndex * 50 + 91`）
const CONVEYOR_BASE_X := 91.0
const CONVEYOR_INDEX_GAP := 50.0
## 新卡的起始偏移（原版 `AddSeed()`：`515 - 51 * aNumSeeds`）
const CONVEYOR_START_X := 515.0
const CONVEYOR_OFFSET_STEP := 51.0
## 新卡至少比前一张靠右 40px（原版 `AddSeed()` 的 `aPrevPacket->mOffsetX + 40`）
const CONVEYOR_MIN_GAP := 40.0
## 传送带向左移动速度（原版 `CONVEYOR_SPEED = 4` tick/px → 25 px/s）
const CONVEYOR_SLIDE_SPEED := 25.0
## 传送带上限（原版 `MAX_SEEDS_IN_BANK = 10`）
const CONVEYOR_CAPACITY := 10

var _conveyor_timer: float = 4.0
var _conveyor_rng := RandomNumberGenerator.new()
#endregion


## 装配：卡片列表 + 初始阳光
func setup(cards: Array[CardDef], starting_sun: int) -> bool:
	packets.clear()
	selected_index = -1
	is_conveyor = false
	conveyor_pool.clear()
	conveyor_weights.clear()
	conveyor_offsets.clear()
	conveyor_version += 1
	sun = clampi(starting_sun, 0, SUN_CAP)
	pending_sun = 0
	_use_check_cache.clear()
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


## 装配传送带卡槽：卡池 + 权重 + 开局已有的卡（原版坚果保龄球开局一张坚果）
##
## 传送带的卡不花阳光、不进冷却；`sun` 固定 0（UI 会藏掉阳光数字）。
## [param initial_delay] 开转后第一张卡的间隔（原版 `mConveyorBeltCounter`：普通 400 tick，
## 小小大僵尸 200 tick）。
func setup_conveyor(pool: Array[CardDef], weights: Array[Dictionary],
		initial: Array[CardDef], initial_delay: float = 4.0) -> bool:
	packets.clear()
	selected_index = -1
	sun = 0
	pending_sun = 0
	is_conveyor = true
	_use_check_cache.clear()
	conveyor_pool = pool.duplicate()
	conveyor_weights = weights.duplicate(true)
	conveyor_offsets.clear()
	_conveyor_rng.randomize()
	_conveyor_timer = maxf(initial_delay, 0.0)
	## 原版传送带在「开战」那一拍才启动：过场 / 1-5 铲子教学期间卡片不滑、不补
	conveyor_paused = true
	for card: CardDef in initial:
		if card != null:
			_append_conveyor_card(card)
	if packets.is_empty() and not conveyor_pool.is_empty():
		_append_conveyor_card(_pick_conveyor_card())
	if packets.is_empty():
		Log.error("SeedBank：传送带卡槽装配失败，卡池和初始卡都为空")
		return false
	conveyor_version += 1
	return true


## 传送带启停（原版开战才走；1-5 的铲子教学期间要停住皮带）
func set_conveyor_paused(paused: bool) -> void:
	conveyor_paused = paused


## 每帧推进全部卡的冷却（暂停 / 非战斗时由调用方决定要不要调）
func advance(delta: float) -> void:
	if delta <= 0.0:
		return
	if is_conveyor:
		if conveyor_paused:
			return
		_advance_conveyor(delta)
		return
	for i in packets.size():
		if packets[i].advance(delta):
			_use_check_cache.erase(i)
			packet_ready.emit(i)


## 传送带：整体左移 + 按「当前张数」决定补卡间隔（原版 `Challenge::UpdateConveyorBelt`）
func _advance_conveyor(delta: float) -> void:
	for i in conveyor_offsets.size():
		conveyor_offsets[i] = maxf(conveyor_offsets[i] - CONVEYOR_SLIDE_SPEED * delta, 0.0)
	_conveyor_timer -= delta
	if _conveyor_timer > 0.0:
		return
	if packets.size() < CONVEYOR_CAPACITY:
		_append_conveyor_card(_pick_conveyor_card())
	_conveyor_timer = _conveyor_interval()


## 下一张卡要等多久（原版按当前张数分档：≤4 张 4 秒，5~6 张 4.25，7~8 张 5，>8 张 10）
func _conveyor_interval() -> float:
	var count := packets.size()
	var interval := 4.0
	if count > 8:
		interval = 10.0
	elif count > 6:
		interval = 5.0
	elif count > 4:
		interval = 4.25
	return interval * maxf(conveyor_interval_scale, 0.01)


## 往传送带末尾加一张卡；新卡从右侧滑入
func _append_conveyor_card(card: CardDef) -> void:
	if card == null or packets.size() >= CONVEYOR_CAPACITY:
		return
	var packet := SeedPacketState.new()
	if not packet.setup(card):
		return
	var index := packets.size()
	var offset := CONVEYOR_START_X - CONVEYOR_OFFSET_STEP * float(index)
	if index > 0:
		offset = maxf(offset, conveyor_offsets[index - 1] + CONVEYOR_MIN_GAP)
	packets.append(packet)
	conveyor_offsets.append(maxf(offset, 0.0))
	last_conveyor_card = card.id
	conveyor_version += 1


## 按权重抽一张传送带卡
func _pick_conveyor_card() -> CardDef:
	if conveyor_pool.is_empty():
		return null
	if conveyor_weights.is_empty():
		return conveyor_pool[_conveyor_rng.randi_range(0, conveyor_pool.size() - 1)]
	var total := 0
	for item: Dictionary in conveyor_weights:
		total += maxi(_weight_for(item), 0)
	if total <= 0:
		return conveyor_pool[_conveyor_rng.randi_range(0, conveyor_pool.size() - 1)]
	var roll := _conveyor_rng.randi_range(0, total - 1)
	for item: Dictionary in conveyor_weights:
		roll -= maxi(_weight_for(item), 0)
		if roll >= 0:
			continue
		for card: CardDef in conveyor_pool:
			if card.id == StringName(item.get("card", &"")):
				return card
		return conveyor_pool[0]
	return conveyor_pool[conveyor_pool.size() - 1]


## 一张卡的权重：先取表里的原值，再过关卡的 `conveyor_weight_rule`（5-10 按场面浮动）
func _weight_for(item: Dictionary) -> int:
	var card_id := StringName(item.get("card", &""))
	var weight := maxi(int(item.get("weight", 1)), 0)
	if conveyor_weight_rule.is_valid():
		weight = maxi(int(conveyor_weight_rule.call(card_id, weight, self, conveyor_context)), 0)
	return weight


## 传送带上某张卡有几张（5-10 的权重规则用来判「花盆堆在带上」）
func count_conveyor_card(card_id: StringName) -> int:
	var count := 0
	for packet: SeedPacketState in packets:
		if packet.card != null and packet.card.id == card_id:
			count += 1
	return count


## 设置阳光余额（掉落收集 / 存档恢复 / 调试）
##
## 上限照原版 `AddSunMoney()`：9990。**下界不夹**：原版 `TakeSunMoney()` 允许
## `mSunMoney` 先透支成负数（可支配里有在途阳光），那颗阳光到账再补回来；
## 夹到 0 会让「余额 0 + 在途 25 时买 25 的卡」白赚 25。
func set_sun(value: int) -> void:
	var next := mini(value, SUN_CAP)
	if next == sun:
		return
	sun = next
	## 可支配阳光变了：放行结论可能变，全部重问（下一次 UI 读时按新状态问一次）
	_use_check_cache.clear()
	sun_changed.emit(sun)


## 增加 / 减少阳光（负数就是扣；正数封顶 9990）
func add_sun(amount: int) -> void:
	set_sun(sun + amount)


## 可支配阳光 = 余额 + 飞行途中的（原版 `CanTakeSunMoney()` 的口径）
func get_available_sun() -> int:
	return sun + pending_sun


## 一颗阳光被点走、开始飞向卡槽：先记进「在途」
func add_pending_sun(amount: int) -> void:
	if amount == 0:
		return
	pending_sun = maxi(pending_sun + amount, 0)
	## 可支配阳光变了（在途也算）：放行结论可能变
	_use_check_cache.clear()


## 一颗阳光飞到卡槽：从「在途」转进余额，并让刚够买的卡闪一下
##
## 原版顺序：`Coin::Collect()` 先把这颗从 `CountSunBeingCollected()` 里拿掉、
## 再 `AddSunMoney()`，然后对每张卡算 `mSunMoney + CountSunBeingCollected() - aCost`，
## 落在 `[0, GetSunValue())` 的那几张调 `FlashIfReady()`（白闪粒子）。
func collect_sun(amount: int) -> void:
	var value := maxi(amount, 0)
	## 到账前后「可支配总额」不变，所以收之前 = 现在 − 这一颗
	var before := sun + pending_sun - value
	pending_sun = maxi(pending_sun - value, 0)
	set_sun(sun + value)
	var flashable := get_flash_ready_indices(maxi(before, 0), get_available_sun())
	if not flashable.is_empty():
		packets_now_affordable.emit(flashable)


## 收一颗阳光时，哪几张卡「正好靠这一颗变得买得起」（原版 `aSunProfit >= 0 && < GetSunValue()`）
##
## 纯函数，方便测试：`before` = 收之前的可支配，`after` = 收之后的可支配。
func get_flash_ready_indices(before: int, after: int) -> Array[int]:
	var indices: Array[int] = []
	if is_conveyor:
		return indices
	for i in packets.size():
		var card := packets[i].card
		if card == null or not packets[i].is_ready():
			continue
		## 冷却 / 阳光已被模组放行的卡（调试「创造模式」）本来就当成能用，不参加这一闪
		if is_use_ignored(i):
			continue
		if before < card.sun_cost and after >= card.sun_cost:
			indices.append(i)
	return indices


## 这张卡现在能不能点：冷却完 + 阳光够（或被模组放行，见 [method is_use_ignored]）
func can_use(index: int) -> bool:
	return get_reject_reason(index).is_empty()


## 不能点的原因（空串 = 能点）；给 UI 弹提示用
##
## 「冷却中 / 阳光不足」这两条是**可放行**的：先算出来，再发 `card.use_check` 问模组
## （`ignored = true` 就当作能用）。放行只免「拦」——[method try_use] 里照常扣阳光、
## 照常进冷却，卡槽结构与卡片数据缺失这两条永远不放行。
func get_reject_reason(index: int) -> String:
	if index < 0 or index >= packets.size():
		return "卡槽里没有这张卡"
	var packet := packets[index]
	if packet.card == null:
		return "卡片数据缺失"
	## 传送带上的卡直接可用：没有冷却，也不看阳光（原版 `SeedPacket::CanPickUp` 的传送带分支）
	if is_conveyor:
		return ""
	## 拉霸：卡面只是卷轴图案（原版 `SeedPacket::CanPickUp()` 的 `IsSlotMachineLevel()` 早退）
	if is_slot_machine:
		return "拉霸关的卡不能直接种，要拉杆抽"
	var reason := _get_use_limit_reason(packet)
	if reason.is_empty() or _ask_use_check(index, packet, reason):
		return ""
	return reason


## 冷却 / 阳光这两条「可以放行」的限制（原版 `!mActive` / `CanTakeSunMoney()`）
func _get_use_limit_reason(packet: SeedPacketState) -> String:
	if not packet.is_ready():
		return "%s 还在冷却（还剩 %.1f 秒）" % [packet.card.display_name, packet.cooldown_left]
	if get_available_sun() < packet.card.sun_cost:
		return "阳光不足：%s 需要 %d" % [packet.card.display_name, packet.card.sun_cost]
	return ""


## 这张卡的冷却 / 阳光是不是被模组放行了（`card.use_check` 的 `ignored`）
##
## 本来就能用的卡不发事件（不会白问一句）；传送带卡没有这两条限制，同样直接 false。
## UI 用它决定卡面还压不压暗：放行时按「能点」画，冷却遮罩 / 灰化都不出。
func is_use_ignored(index: int) -> bool:
	if index < 0 or index >= packets.size():
		return false
	var packet := packets[index]
	if packet.card == null or is_conveyor:
		return false
	var reason := _get_use_limit_reason(packet)
	if reason.is_empty():
		return false
	return _ask_use_check(index, packet, reason)


## 发 `card.use_check`：任一监听把 `ignored` 置 true 就算放行
##
## 结果按「冷却中 / 可支配阳光」缓存：UI 每帧读 [method is_use_ignored] 也只会在状态变化时
## 真正问一次模组。没有监听者时直接返回 false（连 payload 都不构造）。
func _ask_use_check(index: int, packet: SeedPacketState, reason: String) -> bool:
	if not CoreEvents.has_listeners(CoreEvents.CARD_USE_CHECK):
		return false
	var sig := _use_check_signature(packet)
	var cached: Variant = _use_check_cache.get(index)
	if cached is Dictionary and String(cached.get("sig", "")) == sig:
		return bool(cached.get("ignored", false))
	var result := CoreEvents.emit(CoreEvents.CARD_USE_CHECK, {
		"index": index,
		"card": packet.card,
		"card_id": packet.card.id,
		"reason": reason,
		"ignored": false,
	})
	var ignored := CoreEvents.get_flag(result, CoreEvents.KEY_IGNORED)
	_use_check_cache[index] = {"sig": sig, "ignored": ignored}
	return ignored


## 放行结论的缓存签名：冷却中按「卡 + 冷却」算，阳光不足按「卡 + 可支配」算
##
## 冷却剩余秒数不进签名 —— 否则每帧都变、缓存全失效；冷却完 / 阳光变都会换签名。
func _use_check_signature(packet: SeedPacketState) -> String:
	if not packet.is_ready():
		return "cooldown|%s" % String(packet.card.id)
	return "sun|%s|%d" % [String(packet.card.id), get_available_sun()]


## 换掉第 [param index] 格的卡面（拉霸卷轴停稳后把卷轴面写回卡槽，供判定与提示读）
func set_card(index: int, card: CardDef) -> void:
	if index < 0 or index >= packets.size() or card == null:
		return
	packets[index].card = card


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
## 被模组放行（[method is_use_ignored]）的卡同样走这里：阳光照扣（可能透支成负数）、
## 冷却照走 —— 放行的是「拦截」，不是「消耗」。
##
## [param sun_cost] >= 0 时按这个值扣（`battle.plant_placing` 允许模组改费用）；
## 小于 0 用卡片自己的价格。
func try_use(index: int, sun_cost: int = -1) -> bool:
	if not can_use(index):
		return false
	if is_conveyor:
		return _use_conveyor_card(index)
	var packet := packets[index]
	var cost := packet.card.sun_cost if sun_cost < 0 else sun_cost
	## 模组抬高费用后可能变得买不起；放行（创造模式）的卡仍按原口径允许透支
	if cost > 0 and get_available_sun() < cost and not is_use_ignored(index):
		return false
	## 照原版 `TakeSunMoney()`：只看可支配够不够，直接扣 `sun`（可能短暂透支成负数，
	## 那颗在途阳光到账时补回来）
	set_sun(sun - cost)
	packet.start_cooldown(packet.card.refresh_seconds)
	_use_check_cache.erase(index)
	if selected_index == index:
		selected_index = -1
		selection_changed.emit(selected_index)
	return true


## 传送带用掉一张：后面的卡前移一格（原版 `SeedBank::RemoveSeed`：
## 后一张的 `mOffsetX + 51` 补进当前格，视觉上只挪 1px）
func _use_conveyor_card(index: int) -> bool:
	packets.remove_at(index)
	conveyor_offsets.remove_at(index)
	for i in range(index, conveyor_offsets.size()):
		conveyor_offsets[i] += CONVEYOR_OFFSET_STEP
	if selected_index == index:
		selected_index = -1
		selection_changed.emit(selected_index)
	elif selected_index > index:
		selected_index -= 1
	conveyor_version += 1
	return true


## 第 [param index] 张卡在传送带上的屏幕 x（UI 每帧读；原版
## `GetSeedPacketPositionX(i) + mOffsetX`）
func get_conveyor_offset(index: int) -> float:
	if index < 0 or index >= conveyor_offsets.size():
		return 0.0
	return CONVEYOR_BASE_X + CONVEYOR_INDEX_GAP * float(index) + conveyor_offsets[index]


func get_card(index: int) -> CardDef:
	if index < 0 or index >= packets.size():
		return null
	return packets[index].card


## 取第 [param index] 张卡的运行时状态（冷却 / 已购买这类关卡扩展要直接改它）
func get_packet(index: int) -> SeedPacketState:
	if index < 0 or index >= packets.size():
		return null
	return packets[index]


func get_count() -> int:
	return packets.size()


## 卡槽「占多宽」：常规卡槽按当前卡片数，传送带按**容量**算。
##
## 铲子位置 = 456 + 卡槽延长宽（原版 `Board::GetShovelButtonRect()` 用
## `mSeedBank->mNumPackets`，传送带这边是固定 10 格）。开局传送带上只有 1~2 张卡，
## 按 `get_count()` 算会把铲子摆到第 7 张卡的位置（1-5 实测与卡重叠）。
func get_slot_count() -> int:
	return CONVEYOR_CAPACITY if is_conveyor else packets.size()
