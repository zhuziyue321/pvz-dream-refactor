class_name LootRegistry
extends RefCounted
## `loot` 注册表：战利品 id → [LootDef]。
##
## 它回答一个问题：**关卡脚本末尾 `gain(loot)` 里的那个名字，掉出来是什么、点开显示什么**。
## 与原版 `Zombie::TrySpawnLevelAward()`（`Lawn/Zombie.cpp`）的分支同构：
##   · 冒险首通 → 本关奖励（新植物种子包 / 铁铲 / 年鉴 / 车钥匙 / 玉米卷 / 洒水壶 / 纸条 / 银向日葵）；
##   · 重玩 / 已通关的挑战 → 钱袋（[constant MONEY_BAG]）；
##   · 挑战首通 → 奖杯（[constant TROPHY]），最后一座换成金向日葵（[constant GOLD_SUNFLOWER]）。
## 选哪一支的口径在 `LootAwards`；本类只管「每一支长什么样」。
##
## 登记时机与植物 / 僵尸 / 卡片相同：`CoreBattleContent.register_all()`，
## 且**排在植物登记之后**（种子包类战利品从 `plant` 表批量派生，一株植物一条）。
##
## 模组加自己的战利品：`ModBase.register(&"loot", "my_loot", loot_def)`，
## 关卡脚本里写 `complete_loot = "my_loot"` 即可（id 自动带模组命名空间）。

## 注册表名
const TABLE := &"loot"

#region 核心战利品 id
## 奖杯：冒险以外的首通（原版 `COIN_TROPHY`）
const TROPHY := &"pvz:trophy"
## 钱袋：重玩已通关的关 / 已通关的挑战（原版 `COIN_AWARD_MONEY_BAG`）
const MONEY_BAG := &"pvz:money_bag"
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
## 银向日葵奖杯（冒险 5-10 首通，原版 `COIN_AWARD_SILVER_SUNFLOWER`）
const SILVER_SUNFLOWER := &"pvz:silver_sunflower"
## 金向日葵奖杯（第 48 座奖杯，原版 `COIN_AWARD_GOLD_SUNFLOWER`）
const GOLD_SUNFLOWER := &"pvz:gold_sunflower"

## 没有专属奖励时的兜底（奖杯）
const DEFAULT_LOOT := TROPHY
#endregion

#region 贴图 / 音效（pak 只读，路径按原版文件名）
const TROPHY_TEXTURE := "res://pak/images/trophy_hi_res.png"
## 原版 `IMAGE_TROPHY_HI_RES` 是 2 倍图，`Draw()` 里按 0.5 缩放
const TROPHY_SCALE := 0.5
const MONEY_BAG_TEXTURE := "res://pak/images/moneybag_hi_res.png"
const MONEY_BAG_SCALE := 0.5
## 原版 `IMAGE_SHOVEL_HI_RES`，同样按 0.5 画（等于 `Shovel.png` 的 1 倍大小）
const SHOVEL_TEXTURE := "res://pak/images/Shovel_hi_res.png"
const SHOVEL_SCALE := 0.5
const ALMANAC_TEXTURE := "res://pak/images/Almanac.png"
const CAR_KEYS_TEXTURE := "res://pak/images/CarKeys.png"
const TACO_TEXTURE := "res://pak/images/Taco.png"
const WATERING_CAN_TEXTURE := "res://pak/images/WateringCan.png"
## 纸条在草坪上是小张的（原版 `IMAGE_ZOMBIE_NOTE_SMALL`），颁奖屏才铺大图
const NOTE_TEXTURE := "res://pak/images/ZombieNoteSmall.png"
## `IMAGE_SUNFLOWER_TROPHY` 是两帧横排图（第 0 帧银、第 1 帧金），`Draw()` 里按 0.7 画
const SUNFLOWER_TROPHY_TEXTURE := "res://pak/images/Sunflower_trophy.png"
const SUNFLOWER_TROPHY_SCALE := 0.7
const SUNFLOWER_TROPHY_CEL := Rect2(0.0, 0.0, 157.0, 269.0)

## 点开音效：原版 `SOUND_DIAMOND`（钻石）不在 pak 里，奖杯 / 钱袋统一用金币音
const SFX_COIN := "res://pak/sounds/coin.ogg"
const SFX_SHOVEL := "res://pak/sounds/shovel.ogg"
const SFX_TAP := "res://pak/sounds/tap2.ogg"
## 种子包类：原版点开是 `SOUND_SEEDLIFT` + `SOUND_TAP2`
const SFX_SEEDLIFT := "res://pak/sounds/seedlift.ogg"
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


## 内置的贴图类战利品（奖杯 / 钱袋 / 五件里程碑道具 / 纸条 / 两座向日葵奖杯）
static func build_items() -> Array[LootDef]:
	return [
		_item(TROPHY, "奖杯", TROPHY_TEXTURE, TROPHY_SCALE, SFX_COIN,
			LootDef.Award.TROPHY, 100),
		_item(MONEY_BAG, "钱袋", MONEY_BAG_TEXTURE, MONEY_BAG_SCALE, SFX_COIN,
			LootDef.Award.MONEY_BAG, 25),
		_item(SHOVEL, "铁铲", SHOVEL_TEXTURE, SHOVEL_SCALE, SFX_SHOVEL,
			LootDef.Award.SHOVEL, 0),
		_item(ALMANAC, "郊区年鉴", ALMANAC_TEXTURE, 1.0, SFX_TAP,
			LootDef.Award.ALMANAC, 0),
		_item(CAR_KEYS, "戴夫的车钥匙", CAR_KEYS_TEXTURE, 1.0, SFX_TAP,
			LootDef.Award.CAR_KEYS, 0),
		_item(TACO, "戴夫的玉米卷", TACO_TEXTURE, 1.0, SFX_TAP,
			LootDef.Award.TACO, 0),
		_item(WATERING_CAN, "洒水壶", WATERING_CAN_TEXTURE, 1.0, SFX_TAP,
			LootDef.Award.WATERING_CAN, 0),
		_note(1, "僵尸纸条 1", SFX_TAP),
		_note(2, "僵尸纸条 2", SFX_TAP),
		_note(3, "僵尸纸条 3", SFX_TAP),
		_note(4, "僵尸纸条 4", SFX_TAP),
		_note(5, "僵尸的最终纸条", SFX_TAP),
		_sunflower(SILVER_SUNFLOWER, "银向日葵奖杯", 0, SFX_COIN,
			LootDef.Award.SILVER_SUNFLOWER, 300),
		_sunflower(GOLD_SUNFLOWER, "金向日葵奖杯", 1, SFX_COIN,
			LootDef.Award.GOLD_SUNFLOWER, 500),
	]


## 种子包类战利品的 id：`pvz:<植物路径>_seed_packet`（原版 `COIN_FINAL_SEED_PACKET` 的命名口径）
static func seed_packet_id(plant_id: StringName) -> StringName:
	return StringName("%s:%s%s" % [ModId.CORE_NAMESPACE, _plant_path(plant_id), SEED_PACKET_SUFFIX])


## 纸条类战利品的 id（1..4 = 大关纸条，5 = 最终纸条）
static func note_id(index: int) -> StringName:
	return StringName("%s:note_%d" % [ModId.CORE_NAMESPACE, index])


## 种子包类战利品：从已登记的植物批量派生（一株植物一条）
##
## 关卡脚本里写 `complete_loot = "sunflower_seed_packet"` 就能命中。
static func build_seed_packets(registries: ModRegistries) -> Array[LootDef]:
	var out: Array[LootDef] = []
	for plant_id: StringName in PlantRegistry.get_registered_ids(registries):
		var plant := PlantRegistry.find(registries, plant_id)
		if plant == null:
			continue
		var loot := LootDef.new()
		loot.kind = LootDef.Kind.SEED_PACKET
		loot.award = LootDef.Award.SEED_PACKET
		loot.id = seed_packet_id(plant_id)
		loot.display_name = plant.display_name
		loot.plant_id = plant_id
		loot.sound_path = SFX_SEEDLIFT
		loot.glow = true
		out.append(loot)
	return out


## 一条贴图类战利品
static func _item(loot_id: StringName, loot_name: String, texture: String,
		scale_value: float, sound: String, award: LootDef.Award, coins: int) -> LootDef:
	var loot := LootDef.new()
	loot.kind = LootDef.Kind.ITEM
	loot.award = award
	loot.id = loot_id
	loot.display_name = loot_name
	loot.texture_path = texture
	loot.texture_scale = scale_value
	loot.sound_path = sound
	loot.coins = coins
	loot.glow = true
	return loot


## 一条纸条（贴图一致，编号区分颁奖屏画哪一张）
static func _note(index: int, loot_name: String, sound: String) -> LootDef:
	var loot := _item(note_id(index), loot_name, NOTE_TEXTURE, 1.0, sound,
		LootDef.Award.NOTE, 0)
	loot.note_index = index
	return loot


## 一座向日葵奖杯（`cel` = 0 银 / 1 金）
static func _sunflower(loot_id: StringName, loot_name: String, cel: int, sound: String,
		award: LootDef.Award, coins: int) -> LootDef:
	var loot := _item(loot_id, loot_name, SUNFLOWER_TROPHY_TEXTURE,
		SUNFLOWER_TROPHY_SCALE, sound, award, coins)
	loot.texture_region = Rect2(
		SUNFLOWER_TROPHY_CEL.position.x + SUNFLOWER_TROPHY_CEL.size.x * float(cel), 0.0,
		SUNFLOWER_TROPHY_CEL.size.x, SUNFLOWER_TROPHY_CEL.size.y)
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
