class_name SurvivalWaves
extends RefCounted
## 生存模式每阶的「允许出怪表」（原版 `Challenge::InitZombieWavesSurvival()`）。
##
## 原版不是一张固定表：**每守住一面旗就换一份**，越往后越多、越狠。
## 这里逐条照抄：
##   1. 第一阶：普通 + 1/5 报纸或 4/5 路障（困难 / 无限再多一个铁桶）；
##   2. 第二阶起：从**全表按注册顺序**随机抽 `min(阶数 + 1, 9)` 种，抽到重复就重抽，
##      再按场地裁剪：
##        · 泳池专属（潜水 / 海豚）只在泳池 / 浓雾；
##        · 屋顶不出矿工 / 舞王；
##        · 黑夜 / 浓雾不出冰车；
##        · 非屋顶的普通 / 困难不出蹦极（无限可以）；
##        · 普通难度只到潜水僵尸（铁桶之后的新僵尸留给困难 / 无限）；
##        · 还没守住 10 面旗不出红眼巨人；
##   3. 「只由别人带出来」的僵尸（旗帜 / 伴舞 / 小鬼 / 僵王 / 鸭子圈 / 雪人）永远不进表。
##
## 原版用的是关卡固定种子的 `MTRand`；这里用调用方传进来的 `RandomNumberGenerator`
## （同一关连续抽，结果不可复现但分布一致）。

## 场地（与 `SurvivalProgress.Area` 对齐）
const AREA_NIGHT := 2
const AREA_POOL := 3
const AREA_FOG := 4
const AREA_ROOF := 5

## 难度（与 `SurvivalProgress.Difficulty` 对齐）
const NORMAL := 1
const HARD := 2
const ENDLESS := 3

## 泳池专属：只在有水的场地出场
const POOL_ONLY_IDS: Array[StringName] = [&"pvz:snorkel", &"pvz:dolphin_rider"]
## 只由别人带出来 / 不能当常规出怪的僵尸
const SPAWNED_ONLY_IDS: Array[StringName] = [
	&"pvz:flag", &"pvz:backup_dancer", &"pvz:imp", &"pvz:boss", &"pvz:ducky_tube", &"pvz:yeti",
]
## 屋顶不出的两种（会从地底 / 从后面绕）
const ROOF_BANNED_IDS: Array[StringName] = [&"pvz:digger", &"pvz:dancer"]

## 单次抽表的兜底次数（表最大 27 种，正常几十次就抽满；防呆用）
const PICK_GUARD := 2000


## 第 `stage` 阶（0 起）的允许表；`waves_per_stage` 只用来算「已经守住几面旗」
static func allowed_for_stage(registries: ModRegistries, stage: int, area: int,
		difficulty: int, waves_per_stage: int, rng: RandomNumberGenerator) -> Array[StringName]:
	var ids := ZombieRegistry.get_registered_ids(registries)
	if ids.is_empty():
		Log.warn("生存出怪：僵尸表为空，先按空表处理")
		return []
	if stage <= 0:
		return _first_stage(ids, difficulty)
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.randomize()

	var picked: Array[StringName] = [&"pvz:normal"]
	## 原版：1/5 报纸、4/5 路障（二者只出其一）
	if rng.randi_range(0, 4) == 0:
		picked.append(&"pvz:newspaper")
	else:
		picked.append(&"pvz:cone")

	var flags_completed := int(float(waves_per_stage) * float(stage + 1) / 10.0)
	var capacity := mini(stage + 1, 9)
	var guard := 0
	while capacity > 0 and guard < PICK_GUARD:
		guard += 1
		var candidate: StringName = ids[rng.randi_range(0, ids.size() - 1)]
		if picked.has(candidate) or not _is_pickable(candidate, ids, area, difficulty, flags_completed):
			continue
		picked.append(candidate)
		capacity -= 1
	return _in_registry_order(picked, ids)


## 第一阶的固定表
static func _first_stage(ids: Array[StringName], difficulty: int) -> Array[StringName]:
	var picked: Array[StringName] = [&"pvz:normal", &"pvz:cone"]
	if difficulty != NORMAL:
		picked.append(&"pvz:bucket")
	return _in_registry_order(picked, ids)


## 这一种能不能被抽进本阶（原版 `InitZombieWavesSurvival()` 里那一串 continue）
static func _is_pickable(zombie_id: StringName, ids: Array[StringName], area: int,
		difficulty: int, flags_completed: int) -> bool:
	if SPAWNED_ONLY_IDS.has(zombie_id):
		return false
	if POOL_ONLY_IDS.has(zombie_id) and area != AREA_POOL and area != AREA_FOG:
		return false
	if area == AREA_ROOF and ROOF_BANNED_IDS.has(zombie_id):
		return false
	if (area == AREA_NIGHT or area == AREA_FOG) and zombie_id == &"pvz:zomboni":
		return false
	if zombie_id == &"pvz:bungee" and area != AREA_ROOF and difficulty != ENDLESS:
		return false
	var index := ids.find(zombie_id)
	if index < 0:
		return false
	## 红眼巨人：还没守住 10 面旗不出
	var redeye := ids.find(&"pvz:redeye_gargantuar")
	if redeye >= 0 and flags_completed < 10 and index >= redeye:
		return false
	## 普通难度只到潜水僵尸为止
	if difficulty == NORMAL:
		var snorkel := ids.find(&"pvz:snorkel")
		if snorkel >= 0 and index > snorkel:
			return false
	return true


## 按注册表顺序排一遍（抽表是随机的，进生成的顺序还是固定的）
static func _in_registry_order(picked: Array[StringName], ids: Array[StringName]) -> Array[StringName]:
	var ordered: Array[StringName] = []
	for zombie_id: StringName in ids:
		if picked.has(zombie_id):
			ordered.append(zombie_id)
	return ordered
