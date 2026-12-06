class_name LootRegistry
extends RefCounted
## `loot` 注册表：战利品 id → [LootDef]。
##
## 它回答一个问题：**关卡脚本末尾 `gain(loot)` 里的那个名字，掉出来是什么、点开显示什么**。
## 与原版 `Challenge::SpawnLevelAward()` 的分支同构：
##   · 冒险首次通关 → 本关奖励（新植物种子包 / 铁铲这类道具）；
##   · 重打 / 没有专属奖励 → 奖杯（[constant TROPHY]）。
##
## 登记时机与植物 / 僵尸 / 卡片相同：`CoreBattleContent.register_all()`，
## 且**排在植物登记之后**（种子包类战利品从 `plant` 表批量派生，一株植物一条）。
##
## 模组加自己的战利品：`ModBase.register(&"loot", "my_loot", loot_def)`，
## 关卡脚本里写 `complete_loot = "my_loot"` 即可（id 自动带模组命名空间）。

## 注册表名
const TABLE := &"loot"

#region 核心战利品 id
## 奖杯：没有专属奖励时的兜底（原版 `COIN_TROPHY`）
const TROPHY := &"pvz:trophy"
## 铁铲（冒险 1-4；解锁判定在 `PlayerProfile.is_shovel_unlocked()`）
const SHOVEL := &"pvz:shovel"
## 大图鉴（冒险 2-4）
const ALMANAC := &"pvz:almanac"
## 戴夫的车钥匙（冒险 3-4）
const CAR_KEYS := &"pvz:car_keys"
## 戴夫的玉米卷（冒险 4-4）
const TACO := &"pvz:taco"
## 禅境花园的洒水壶（冒险 5-4）
const WATERING_CAN := &"pvz:watering_can"

## 没有专属奖励时掉什么（重玩已通关的关也走它）
const DEFAULT_LOOT := TROPHY
#endregion

#region 贴图 / 音效（pak 只读，路径按原版文件名）
const TROPHY_TEXTURE := "res://pak/images/trophy_hi_res.png"
## 原版 `IMAGE_TROPHY_HI_RES` 是 2 倍图，`Draw()` 里按 0.5 缩放
const TROPHY_SCALE := 0.5
const SHOVEL_TEXTURE := "res://pak/images/Shovel.png"
const ALMANAC_TEXTURE := "res://pak/images/Almanac.png"
const CAR_KEYS_TEXTURE := "res://pak/images/CarKeys.png"
const TACO_TEXTURE := "res://pak/images/Taco.png"
const WATERING_CAN_TEXTURE := "res://pak/images/WateringCan.png"

## 点开音效：奖杯走 `prize.ogg`（原版 `FOLEY_PRIZE`），道具走各自的音效
const SFX_PRIZE := "res://pak/sounds/prize.ogg"
const SFX_SHOVEL := "res://pak/sounds/shovel.ogg"
const SFX_TAP := "res://pak/sounds/tap2.ogg"
#endregion

## 种子包类战利品的 id 后缀（`pvz:sunflower_seed_packet`）：按它从植物 id 反推
const SEED_PACKET_SUFFIX := "_seed_packet"


#region 登记
## 把内置战利品登记进 `loot` 表；返回成功条数
##
## 必须在 `PlantRegistry.register_into()` 之后调用（种子包类要一株一株派生）。
static func register_into(registries: ModRegistries) -> int:
	if registries == null:
		Log.error("LootRegistry：注册表集合不可用，战利品登记被跳过")
		return 0
	var registered := 0
	for loot: LootDef in build_items():
		if not loot.is_valid():
			Log.error("LootRegistry：战利品数据不完整，登记被跳过（%s）" % String(loot.id))
			continue
		if registries.register(TABLE, loot.id, loot):
			registered += 1
	for loot: LootDef in build_seed_packets(registries):
		if registries.register(TABLE, loot.id, loot):
			registered += 1
	return registered


## 内置的贴图类战利品（奖杯 + 五件里程碑道具）
static func build_items() -> Array[LootDef]:
	return [
		_item(TROPHY, "奖杯", TROPHY_TEXTURE, TROPHY_SCALE, SFX_PRIZE),
		_item(SHOVEL, "铁铲", SHOVEL_TEXTURE, 1.0, SFX_SHOVEL),
		_item(ALMANAC, "大图鉴", ALMANAC_TEXTURE, 1.0, SFX_TAP),
		_item(CAR_KEYS, "戴夫的车钥匙", CAR_KEYS_TEXTURE, 1.0, SFX_TAP),
		_item(TACO, "戴夫的玉米卷", TACO_TEXTURE, 1.0, SFX_TAP),
		_item(WATERING_CAN, "洒水壶", WATERING_CAN_TEXTURE, 1.0, SFX_TAP),
	]


## 种子包类战利品：从已登记的植物批量派生（一株植物一条）
##
## id = `pvz:<植物路径>_seed_packet`，与原版 `COIN_FINAL_SEED_PACKET` 的命名口径一致，
## 关卡脚本里写 `complete_loot = "sunflower_seed_packet"` 就能命中。
static func build_seed_packets(registries: ModRegistries) -> Array[LootDef]:
	var out: Array[LootDef] = []
	for plant_id: StringName in PlantRegistry.get_registered_ids(registries):
		var plant := PlantRegistry.find(registries, plant_id)
		if plant == null:
			continue
		var loot := LootDef.new()
		loot.kind = LootDef.Kind.SEED_PACKET
		loot.id = StringName("%s:%s%s" % [
			ModId.CORE_NAMESPACE, _plant_path(plant_id), SEED_PACKET_SUFFIX])
		loot.display_name = "%s种子包" % plant.display_name
		loot.plant_id = plant_id
		loot.sound_path = SFX_TAP
		out.append(loot)
	return out


## 一条贴图类战利品
static func _item(loot_id: StringName, loot_name: String, texture: String,
		scale_value: float, sound: String) -> LootDef:
	var loot := LootDef.new()
	loot.kind = LootDef.Kind.ITEM
	loot.id = loot_id
	loot.display_name = loot_name
	loot.texture_path = texture
	loot.texture_scale = scale_value
	loot.sound_path = sound
	return loot


## 植物 id 的路径段（`pvz:sunflower` → `sunflower`）
static func _plant_path(plant_id: StringName) -> String:
	var text := String(plant_id)
	var index := text.find(":")
	return text.substr(index + 1) if index >= 0 else text
#endregion


#region 取用
## 按 id 取战利品；表没建 / 没这条 / id 非法都返回 null（不记 error，查询是正常路径）
static func find(registries: ModRegistries, loot_id: Variant) -> LootDef:
	if registries == null:
		return null
	var table := registries.get_registry(TABLE)
	if table == null:
		Log.warn("LootRegistry：`%s` 表还不存在（核心内容没登记？）" % String(TABLE))
		return null
	return table.get_entry(loot_id) as LootDef


## 已登记的战利品 id（登记顺序：先道具、后种子包；表不存在返回空数组）
static func get_ids(registries: ModRegistries) -> Array[StringName]:
	var ids: Array[StringName] = []
	if registries == null:
		return ids
	var table := registries.get_registry(TABLE)
	if table == null:
		Log.warn("LootRegistry：`%s` 表还不存在，战利品列表为空" % String(TABLE))
		return ids
	ids.assign(table.get_ids())
	return ids
#endregion
