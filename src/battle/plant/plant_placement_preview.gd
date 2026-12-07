class_name PlantPlacementPreview
extends Node2D
## 手持植物卡时，鼠标所在格子上的半透明「将要种在这里」幽灵（原版 `CursorPreview`）。
##
## 口径照 `../stabledecompile-master/Lawn/CursorObject.cpp` 的 `CursorPreview`：
##   · 只有这一格能种（`BattleManager.get_place_reject_reason()` 为空）才出现，否则整株隐藏；
##   · 位置 = 那一格的植物锚点（`BattleMap.get_plant_anchor()`），与真正种下的植物是同一个点；
##   · 半透明：原版 `SetColorizeImages(true)` + `Color(255, 255, 255, 100)`，即白 ×100/255 ≈ 0.39；
##   · 姿势是**静态**图（原版 `Plant::DrawSeedType()` 画 `ReanimatorCache` 的缓存图，不播动画），
##     取的是卡面同一条姿势的首帧（`CardDef.thumbnail_animation`，默认 `idle`、土豆地雷 `armed`），
##     所以幽灵和卡面长得一模一样。
##
## 与跟手预览的分工：跟手那株（`HeldItem.preview_node`，对应原版 `CursorObject`）是不透明的、
## 跟着鼠标到处走；本节点只画「落在格子上」的那株。原版两个同时存在，这里也一样。
##
## 层级：挂在草坪层（`Lawn`）下，坐标 = 原版 800x600 棋盘坐标（与植物同一套）；
## **不设 `z_index`**（保持 0，靠 `Lawn` 里的树序排）：`z_index` 在 Godot 里是跨控件全局
## 排序的，给到 100 会连带压过 HUD 和暂停面板；本节点所在格必然是空格，
## 只需和同层地面 / 水面比顺序，不需要压植物。

## 原版 `CursorPreview::Draw()` 的染色：白 + alpha 100/255
const GHOST_TINT := Color(1.0, 1.0, 1.0, 100.0 / 255.0)

## 本场战斗的管理器（问它这一格能不能种）
var _manager: BattleManager = null
## 本关地图（格子几何直接问它）
var _map: BattleMap = null
## 「这一格能不能用这张卡」的判定出口（砸罐子 / 保龄球 / 我是僵尸各自由模式节点回答；
## 没注入时退回管理器的普通种植判定）
var _reason_provider := Callable()
## 当前预览的卡槽下标（-1 = 没有预览）
var _card_index := -1
## 幽灵的动画实例（定格在 idle 首帧）
var _animator: PlantAnimator = null
## 我是僵尸：僵尸卡的幽灵
var _zombie_animator: ZombieAnimator = null
var _is_zombie := false


## 装配：接上管理器（要求它已经带地图）；[param reason_provider] = `(card_index, lane, col) -> String`
func setup(manager: BattleManager, reason_provider: Callable = Callable()) -> bool:
	if manager == null or manager.get_map() == null:
		Log.error("植物落点预览：管理器或地图为空，预览不可用")
		return false
	_manager = manager
	_map = manager.get_map()
	_reason_provider = reason_provider
	visible = false
	set_process(false)
	return true


## 开始给某张卡预览（下标用来问管理器「这一格能不能种这张卡」；换卡就重建幽灵）
func show_card(index: int, card: CardDef) -> void:
	clear()
	if card == null:
		return
	## 我是僵尸：卡槽里是僵尸卡，幽灵画整只僵尸
	if card.is_zombie():
		var zombie_ghost := ZombieRegistry.create_animator(
			ModLoader.registries, card.zombie_id)
		if zombie_ghost == null:
			return
		zombie_ghost.name = "ZombieGhost"
		zombie_ghost.modulate = GHOST_TINT
		add_child(zombie_ghost)
		_zombie_animator = zombie_ghost
		_is_zombie = true
		_card_index = index
		zombie_ghost.play_static(card.thumbnail_animation)
		set_process(true)
		_sync_target()
		return
	if card.plant_id == &"":
		return
	var animator := PlantRegistry.create_animator(ModLoader.registries, card.plant_id)
	if animator == null:
		return
	animator.name = "Ghost"
	animator.modulate = _ghost_tint(card)
	add_child(animator)
	_animator = animator
	_card_index = index
	animator.play_static(card.thumbnail_animation)
	set_process(true)
	_sync_target()


## 幽灵染色：默认白 ×100/255；模仿者复制卡的卡面是**洗淡的被模仿植物**（原版
## `DrawSeedType(SEED_IMITATER, mImitaterType, ...)` 挂 `FILTERVARIATION_WASHED_OUT`），
## 所以底色取同款灰，只保留幽灵的 alpha。
func _ghost_tint(card: CardDef) -> Color:
	if card == null or not card.is_imitater_copy:
		return GHOST_TINT
	var wash := Plant.IMITATER_WASHED_TINT
	if card.plant_id in Plant.IMITATER_LESS_WASHED_IDS:
		wash = Plant.IMITATER_LESS_WASHED_TINT
	return Color(wash.r, wash.g, wash.b, GHOST_TINT.a)


## 收起幽灵（放下卡 / 换成铲子这类别的道具 / 种下之后）
func clear() -> void:
	set_process(false)
	visible = false
	_card_index = -1
	_is_zombie = false
	if _animator != null and is_instance_valid(_animator):
		_animator.queue_free()
	_animator = null
	if _zombie_animator != null and is_instance_valid(_zombie_animator):
		_zombie_animator.queue_free()
	_zombie_animator = null


## 现在是不是真的画着幽灵（测试 / 探针用）
func is_showing() -> bool:
	return visible and (_animator != null or _zombie_animator != null)


func _process(_delta: float) -> void:
	_sync_target()


## 每帧：鼠标所在格子能种就摆到那一格并显示，否则隐藏
func _sync_target() -> void:
	if _manager == null or _map == null:
		visible = false
		return
	var cell := _map.get_cell_at(get_global_mouse_position())
	if cell.x < 0 or cell.y < 0:
		visible = false
		return
	var reason := ""
	if _reason_provider.is_valid():
		reason = String(_reason_provider.call(_card_index, cell.y, cell.x))
	else:
		reason = _manager.get_place_reject_reason(_card_index, cell.y, cell.x)
	if not reason.is_empty():
		visible = false
		return
	var anchor := _map.get_plant_anchor(cell.x, cell.y)
	if _is_zombie:
		## 原版 `mPosX = GridToPixelX(col) - 30`；蹦极落在格中心（`IzombieDirector.place_card()`
		## 里同一口径），这里用 -30 的近似已经够看
		position = Vector2(anchor.x - 30.0, _map.get_zombie_y(anchor.x - 30.0, cell.y))
	else:
		position = anchor
	visible = true
