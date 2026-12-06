class_name LootAwards
extends RefCounted
## 关卡号 → 战利品 id 的换算表（原版 `Zombie::TrySpawnLevelAward()` + `LawnApp::GetAwardSeedForLevel()`）。
##
## 原版不是「每关手写一个奖励」，而是三张表叠出来：
##   1. 冒险 1..50：低等级重玩 → 钱袋；9/19/29/39/49 → 纸条；50 → 银向日葵；
##      4/14/24/34/44 → 铲子 / 年鉴 / 车钥匙 / 玉米卷 / 洒水壶；其余 → 第 N 株植物的种子包；
##   2. 种子包具体是哪株由 `GetAwardSeedForLevel(level)` 公式算（`LawnApp.cpp:3560`）：
##      每大关 8 株，第 5 / 10 小关不是新植物，所以按小关号减 1 / 减 2，再封顶 40；
##   3. 关卡脚本的 `complete_loot` 只当**显式覆盖**（模组 / 特殊关），空串 = 按本表算。
##
## 本类只做「关卡号（+ 重打 / 周目两个布尔）→ 奖励」；挑战模式那三支
## （已通关给钱袋 / 金向日葵 / 奖杯）在 `battle_screen._pick_level_loot()`，
## 因为它要读挑战通关记录。

## 一大关几小关（原版 `LEVELS_PER_AREA`）
const LEVELS_PER_AREA := 10
## 公式封顶（原版 `if (aSeedsHasGot > 40) aSeedsHasGot = 40;`）
const SEED_CAP := 40


#region 换算
## 冒险本关的奖励 id（原版 `TrySpawnLevelAward()` 冒险那一段，判定顺序照抄）
##
## 顺序就是原版 `if / else if` 的次序，**不能调换**：
##   1. 重打（关卡号低于当前进度）→ 钱袋；
##   2. 9/19/29/39/49 → 纸条（二周目照样给，它排在「已通关」之前）；
##   3. 第 50 关 → 已通关过给钱袋，首通给银向日葵；
##   4. 已通关过一轮（二周目普通关）→ 钱袋；
##   5. 4/14/24/34/44 → 铲子 / 年鉴 / 车钥匙 / 玉米卷 / 洒水壶；
##   6. 其余 → `GetAwardSeedForLevel()` 算出来的种子包。
##
## [param is_replay] / [param finished_adventure] 都取**结算前**的值（原版掉奖励时进度还没写）。
static func adventure_reward(level: int, is_replay: bool, finished_adventure: bool) -> StringName:
	if level > 50:
		return LootRegistry.MONEY_BAG
	if is_replay:
		return LootRegistry.MONEY_BAG
	var note := note_index(level)
	if note > 0:
		return LootRegistry.note_id(note)
	if level == 50:
		return LootRegistry.MONEY_BAG if finished_adventure else LootRegistry.SILVER_SUNFLOWER
	if finished_adventure:
		return LootRegistry.MONEY_BAG
	return adventure_loot(level)


## 点开这件奖励时飞散出来的币（原版 `Coin::Collect()` 末尾的 `FanOutCoins()`）
##
## 返回 `[{"kind": "gold"|"diamond", "count": n}, …]`；空数组 = 这件奖励不散币。
## 原版那几支：钱袋 5 金币（25）、奖杯 1 钻石（100）、第 50 关首通的银向日葵 3 钻石（300）、
## 金向日葵 5 钻石（500）—— 与 `LootDef.coins` 的面值一一对上（散币只做表现，入账仍走 `coins`）。
static func fan_out(award: LootDef.Award) -> Array[Dictionary]:
	match award:
		LootDef.Award.MONEY_BAG:
			return [{"kind": "gold", "count": 5}]
		LootDef.Award.TROPHY:
			return [{"kind": "diamond", "count": 1}]
		LootDef.Award.SILVER_SUNFLOWER:
			return [{"kind": "diamond", "count": 3}]
		LootDef.Award.GOLD_SUNFLOWER:
			return [{"kind": "diamond", "count": 5}]
		_:
			return []


## 冒险第 [param level] 关的表内奖励 id（第 5~6 步：里程碑道具 + 种子包）
##
## 关卡号非法（<=0 或超出表）时退回奖杯，不抛错。
static func adventure_loot(level: int) -> StringName:
	match level:
		4:
			return LootRegistry.SHOVEL
		9:
			return LootRegistry.note_id(1)
		14:
			return LootRegistry.ALMANAC
		19:
			return LootRegistry.note_id(2)
		24:
			return LootRegistry.CAR_KEYS
		29:
			return LootRegistry.note_id(3)
		34:
			return LootRegistry.TACO
		39:
			return LootRegistry.note_id(4)
		44:
			return LootRegistry.WATERING_CAN
		49:
			return LootRegistry.note_id(5)
		50:
			return LootRegistry.SILVER_SUNFLOWER
	var plant_id := award_plant_id(level)
	if plant_id == &"":
		return LootRegistry.DEFAULT_LOOT
	return LootRegistry.seed_packet_id(plant_id)


## 冒险第 [param level] 关奖励的植物 id（原版 `GetAwardSeedForLevel()`）
##
## 索引 = `(大关-1)*8 + 小关`，第 5 小关 -1、第 10 小关 -2，封顶 40；
## 植物表顺序与 `SeedType` 枚举一致，所以直接按索引取 `PlantData.PLANTS`。
static func award_plant_id(level: int) -> StringName:
	var index := award_seed_index(level)
	if index < 0 or index >= PlantData.PLANTS.size():
		return &""
	return StringName(PlantData.PLANTS[index].get("id", &""))


## 奖励植物的序号（0 起，对应原版 `SeedType`）
static func award_seed_index(level: int) -> int:
	if level <= 0:
		return -1
	var area := (level - 1) / LEVELS_PER_AREA + 1
	var sub := (level - 1) % LEVELS_PER_AREA + 1
	var index := (area - 1) * 8 + sub
	if sub >= 10:
		index -= 2
	elif sub >= 5:
		index -= 1
	return mini(index, SEED_CAP)


## 这一关的纸条是第几张（1..5；不是纸条关返回 0）
static func note_index(level: int) -> int:
	match level:
		9:
			return 1
		19:
			return 2
		29:
			return 3
		39:
			return 4
		49:
			return 5
	return 0
#endregion
