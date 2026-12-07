class_name BowlingMode
extends BattleMode
## 坚果保龄球（1-5 首周目 + 迷你游戏 01 / 02）：红线 + 「这一点能不能发射」+ 放坚果。
##
## 原版这一支在 `Challenge::CanPlantAt()` / `Board::CanPlantAt()` 里按
## `IsWallnutBowlingLevel()` 分叉；本地搬成一个模式节点，管理器不再认识「保龄球」。
##
## 红线只是视觉提示（原版 `Challenge::Draw()` 的 `IMAGE_WALLNUT_BOWLINGSTRIPE`，画在 (268, 77)），
## 判定看 [constant MAX_COL]：原版只判「行能走、列不超过第 3 列」。

## 红线贴图与落点（22×502）
const STRIPE_TEXTURE := "res://pak/images/Wallnut_bowlingstripe.png"
const STRIPE_POSITION := Vector2(268.0, 77.0)
## 能发射的最大列（原版 `BOWLING_LINE_COL`，第 3 列）
const MAX_COL := 2
## 首周目 1-5 的关号：那一关的红线要等戴夫说到「我们去玩保龄球！」才出现
const FIRST_ADVENTURE_LEVEL := 5
## 首周目「命中掉钱」开闸的关号（原版 `!IsFirstTimeAdventureMode() || level > 10`）
const COIN_REWARD_LEVEL := 10

var _stripe: TextureRect = null
var _nuts: Array[BowlingNut] = []
## 这一关坚果撞僵尸掉不掉钱（1-5 首通不掉，重打 / 迷你游戏掉）
var _coin_rewards := true


func setup_mode(battle_manager: BattleManager, level_def: BattleLevel, host_node: Node = null) -> bool:
	if not super.setup_mode(battle_manager, level_def, host_node):
		return false
	_coin_rewards = _resolve_coin_rewards(level_def)
	_build_stripe()
	return true


## 原版条件 `(!IsFirstTimeAdventureMode() || mPlayerInfo->GetLevel() > 10)`
func _resolve_coin_rewards(level_def: BattleLevel) -> bool:
	if level_def == null or level_def.adventure_level <= 0:
		return true
	if level_def.adventure_level > COIN_REWARD_LEVEL:
		return true
	return _is_level_cleared()


## 红线：挂在草坪层最底下（跟地图一起平移）
func _build_stripe() -> void:
	var map := manager.get_map() if manager != null else null
	if map == null:
		return
	var texture := AssetRegistry.get_texture(STRIPE_TEXTURE)
	if texture == null:
		Log.error("保龄球：红线贴图缺失（%s）" % STRIPE_TEXTURE)
		return
	var stripe := TextureRect.new()
	stripe.name = "BowlingStripe"
	stripe.texture = texture
	stripe.position = STRIPE_POSITION
	stripe.size = texture.get_size()
	stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stripe.z_index = -1
	## 首周目 1-5 先藏（原版由戴夫那句台词的 on_talk_event 打开）
	stripe.visible = not (level != null and level.adventure_level == FIRST_ADVENTURE_LEVEL
		and not _is_level_cleared())
	_stripe = stripe
	var lawn := map.get_lawn()
	lawn.add_child(stripe)
	lawn.move_child(stripe, 0)


## 显示 / 隐藏红线（1-5 台词念到时显示；幂等）
func show_stripe(visible: bool = true) -> void:
	if _stripe != null and is_instance_valid(_stripe):
		_stripe.visible = visible


## 这一点能不能发射（空串 = 能；否则是给玩家看的原因）
##
## 原版 `Board::CanPlantAt()` 在 `IsWallnutBowlingLevel()` 下只判两件事：
## 行能走、列不超过 [constant MAX_COL]。
func reject_reason(card_index: int, lane: int, col: int) -> String:
	if manager == null:
		return "战斗已经结束"
	if not flow_is_running():
		## 开战之前（1-5 的铲子教学）只能拿铲子：原版保龄球关这一拍还不收发射
		return "还没开战"
	var seed_bank := manager.seed_bank
	if seed_bank == null:
		return "卡槽不可用"
	var reason := seed_bank.get_reject_reason(card_index)
	if not reason.is_empty():
		return reason
	if lane < 0 or lane >= manager.get_row_count():
		return "这里不能发射（行号越界）"
	var map := manager.get_map()
	if map != null and not map.can_use_row(lane):
		return "这一行还没铺草皮"
	if col < 0:
		return "这里不能发射（列号越界）"
	if col > MAX_COL:
		return "只能在前三列发射"
	var card := seed_bank.get_card(card_index)
	if card == null:
		return "卡片数据缺失"
	if PlantRegistry.find(ModLoader.registries, card.plant_id) == null:
		return "这张卡没有对应的坚果"
	return ""


## 在 [param lane] 行、[param col] 列放出一颗保龄坚果
##
## 返回场上的坚果实体（已入树、卡已消耗）；发射被拒返回 null。
func launch(card_index: int, lane: int, col: int) -> BowlingNut:
	var reason := reject_reason(card_index, lane, col)
	if not reason.is_empty():
		Log.warn("保龄球：发射被拒（%d, %d）：%s" % [lane, col, reason])
		return null
	var seed_bank := manager.seed_bank
	var map := manager.get_map()
	if seed_bank == null or map == null:
		return null
	var card := seed_bank.get_card(card_index)
	if card == null:
		return null
	var nut := BowlingNut.new()
	nut.name = "BowlingNut"
	nut.position = map.get_plant_anchor(col, lane)
	nut.z_index = lane * 50 + 35
	manager.get_battlefield().add_child(nut)
	if not nut.setup(manager, card.plant_id, lane, _drop_bowling_coin, _coin_rewards):
		nut.queue_free()
		return null
	if not seed_bank.try_use(card_index):
		nut.queue_free()
		return null
	_nuts.append(nut)
	nut.finished.connect(_on_nut_finished.bind(nut))
	CoreEvents.emit(CoreEvents.CARD_USED, {
		"index": card_index,
		"card_id": card.id,
		"sun_cost": card.sun_cost,
	})
	return nut


## 场上的保龄坚果（测试 / 关卡脚本读）
func get_nuts() -> Array[BowlingNut]:
	return _nuts


func _on_nut_finished(nut: BowlingNut) -> void:
	_nuts.erase(nut)


## 命中掉钱：币挂在战斗场景的 UI 层（核心层不认屏幕坐标），交给宿主造
func _drop_bowling_coin(kind: StringName, board_pos: Vector2) -> void:
	if host != null and is_instance_valid(host) and host.has_method(&"drop_bowling_coin"):
		host.call(&"drop_bowling_coin", kind, board_pos)


func _is_level_cleared() -> bool:
	if host != null and is_instance_valid(host) and host.has_method("is_level_cleared"):
		return host.is_level_cleared()
	return false
