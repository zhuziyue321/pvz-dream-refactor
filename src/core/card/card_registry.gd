class_name CardRegistry
extends RefCounted
## `card` 注册表：卡片 id → `CardDef`。
##
## 登记时机与植物 / 僵尸相同：`CoreBattleContent.register_all()`，早于任何模组 `on_load()`。
## 核心卡片由 `register_into()` 从已登记的植物批量派生（一株植物一张卡，id 同源），
## 所以卡片的登记顺序 = `PlantData.PLANTS` 的顺序 = 原版选卡列表顺序。
##
## 模组加自己的卡：`ModBase.register(&"card", "my_card", card_def)`（id 自动带模组命名空间）。
## 卡片不必有植物，`CardDef.source_scene` 留空时卡面只画底板与价格。
##
## 取用示例：
##   var cards := CardRegistry.get_available(ModLoader.registries, 18, 6)
##   var def := CardRegistry.find(ModLoader.registries, &"pvz:sunflower")

## 注册表名（`ModId` 省略命名空间时补 `pvz:`）
const TABLE := &"card"


#region 登记
## 从 `plant` 表批量派生核心卡片；返回成功条数
##
## 必须在 `PlantRegistry.register_into()` 之后调用（依赖植物已登记）。
static func register_into(registries: ModRegistries) -> int:
	if registries == null:
		Log.error("CardRegistry：注册表集合不可用，卡片登记被跳过")
		return 0
	var registered := 0
	for data: Dictionary in PlantData.PLANTS:
		var plant_id := StringName(data.get("id", ""))
		var plant := PlantRegistry.find(registries, plant_id)
		if plant == null:
			Log.error("CardRegistry：植物 %s 没登记，对应卡片被跳过" % String(plant_id))
			continue
		var card := CardDef.from_plant_def(plant)
		if not card.is_valid():
			Log.error("CardRegistry：卡片数据不完整（%s），登记被跳过" % String(plant_id))
			continue
		if registries.register(TABLE, card.id, card):
			registered += 1
	return registered
#endregion


#region 取用
## 按 id 取卡片；表没建 / 没这条 / id 非法都返回 null（不记 error，查询是正常路径）
static func find(registries: ModRegistries, card_id: Variant) -> CardDef:
	if registries == null:
		return null
	var table := registries.get_registry(TABLE)
	if table == null:
		Log.warn("CardRegistry：`%s` 表还不存在（核心内容没登记？）" % String(TABLE))
		return null
	return table.get_entry(card_id) as CardDef


## 已登记的卡片 id（登记顺序 = 植物表顺序；表不存在返回空数组）
static func get_ids(registries: ModRegistries) -> Array[StringName]:
	var ids: Array[StringName] = []
	if registries == null:
		return ids
	var table := registries.get_registry(TABLE)
	if table == null:
		return ids
	ids.assign(table.get_ids())
	return ids


## 本关可用的卡片：取登记顺序前 [param unlocked_count] 张**普通卡**，最多 [param max_slots] 张
##
## 原版 `LawnApp::GetSeedsAvailable()` = `min(49, GetAwardSeedForLevel(level))`，
## 这里由 `BattleLevel.get_unlocked_plant_count()` 算好传进来；没有选卡界面，
## 所以直接取前 N 张填满卡槽（原版是玩家从 N 张里挑 6 张）。
## 紫卡不按关卡进度解锁（原版 `HasSeedType()` 看 `mPurchases`），这里一律跳过；
## 已买过的紫卡由 `BattleLevel.get_chooser_cards()` 追加进选卡候选池。
static func get_available(registries: ModRegistries, unlocked_count: int,
		max_slots: int) -> Array[CardDef]:
	var cards: Array[CardDef] = []
	if registries == null:
		return cards
	var table := registries.get_registry(TABLE)
	if table == null:
		Log.warn("CardRegistry：`%s` 表还不存在，可用卡片为空" % String(TABLE))
		return cards
	var ids := table.get_ids()
	var limit := mini(mini(unlocked_count, max_slots), ids.size())
	for id: StringName in ids:
		if cards.size() >= limit:
			break
		var card := table.get_entry(id) as CardDef
		## 保龄球专用卡（坚果 / 爆炸坚果 / 巨型坚果）只走关卡传送带，不进选卡池 / 卡槽
		if card != null and not card.is_upgrade() and not card.is_zombie() \
				and not card.bowling_only:
			cards.append(card)
	return cards


## 数据表里的植物总数（不依赖注册表，用于日志 / 自检）
static func get_data_count() -> int:
	return PlantData.PLANTS.size()
#endregion
