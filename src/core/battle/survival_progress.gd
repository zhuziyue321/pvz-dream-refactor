class_name SurvivalProgress
extends RefCounted
## 生存模式的「进度层」：11 张卡（5 场地普通 + 5 场地困难 + 泳池无限）的映射、记录与奖杯。
##
## 与 `AdventureProgress` / `ChallengeProgress` 的分工一致：
##   · 一关怎么打写在 `levels/survival_XX_*.gd`（`SurvivalLevel` 基类 + 参数）；
##   · 本类只回答「第几张卡进哪一关」「打满几面旗算通关」「记录怎么写」。
##
## 记录口径照原版 `PlayerProfile.challenge_records[挑战表下标]`：
##   · 普通 / 困难：**守住几面旗就记几**（`SurvivalSaveScore()` 写 `GetSurvivalFlagsCompleted()`），
##     普通满 5 面、困难满 10 面才算通关（`HasBeatenChallenge`）；
##   · 无限：只记最高旗数，永远不算通关（卡片上画「最长记录：N 面旗」）。
##
## 关卡下标与 `ChallengeDefs.ENTRIES` 的生存页一一对应（0~14，按原版数组顺序）：
##   0~4 普通（白天 / 黑夜 / 泳池 / 浓雾 / 屋顶）；
##   5~9 困难；10~14 是第三行 —— **只有中间第 12 格是无限（泳池）**，
##   其余四格是空位（原版生存页第三行没有别的卡）。

## 场地（对应原版 `BackgroundType` 的白天 / 夜晚 / 泳池 / 浓雾 / 屋顶）
enum Area { DAY = 1, NIGHT = 2, POOL = 3, FOG = 4, ROOF = 5 }
## 难度（原版 `IsSurvivalNormal / IsSurvivalHard / IsSurvivalEndless`）
enum Difficulty { NORMAL = 1, HARD = 2, ENDLESS = 3 }

## 生存页一共几格（第三行四格是空位，见 `ChallengeDefs` 的 `blank`）
const ENTRY_COUNT := 15
## 真正能进的关：5 普通 + 5 困难 + 1 无限（泳池）
const LEVEL_COUNT := 11
## 唯一的无限关落在挑战表第几格（第三行中间 = 泳池）
const ENDLESS_INDEX := 12
## 普通 / 困难要守住的旗数（原版 `SURVIVAL_NORMAL_FLAGS / SURVIVAL_HARD_FLAGS`）
const NORMAL_FLAGS := 5
const HARD_FLAGS := 10
## 每阶（每面旗）的波数（原版 `Board::GetNumWavesPerSurvivalStage()`）：
## 普通一阶 10 波（1 面旗），困难 / 无限一阶 20 波（2 面旗）
const NORMAL_WAVES_PER_STAGE := 10
const HARD_WAVES_PER_STAGE := 20
## 每多少波一面旗（原版 `GetNumWavesPerFlag()`）
const WAVES_PER_FLAG := 10

## 场地 → 战斗场景 id
const AREA_SCENES := {
	Area.DAY: BattleScenes.FRONT_DAY,
	Area.NIGHT: BattleScenes.FRONT_NIGHT,
	Area.POOL: BattleScenes.BACKYARD,
	Area.FOG: BattleScenes.FOG,
	Area.ROOF: BattleScenes.ROOF,
}
## 场地 → 中文名（与 `ChallengeDefs` 生存页同名）
const AREA_NAMES := {
	Area.DAY: "白天",
	Area.NIGHT: "黑夜",
	Area.POOL: "泳池",
	Area.FOG: "浓雾",
	Area.ROOF: "屋顶",
}
## 难度 → 关卡 id 后缀 / 名字后缀
const DIFFICULTY_KEYS := {
	Difficulty.NORMAL: "normal",
	Difficulty.HARD: "hard",
	Difficulty.ENDLESS: "endless",
}
const DIFFICULTY_SUFFIXES := {
	Difficulty.NORMAL: "",
	Difficulty.HARD: "(困难)",
	Difficulty.ENDLESS: "(无限)",
}


#region 下标 → 配置
## 是不是生存页的格子（含空位；奖杯统计要跳过空位）
static func is_survival_slot(index: int) -> bool:
	return index >= 0 and index < ENTRY_COUNT


## 是不是能进的生存关（**无限只有泳池一座**：原版第三行只有「泳池(无限)」，
## 另外四格是空位；空位不算关，进不去、也不登记关卡）
static func is_survival_index(index: int) -> bool:
	if index < 0 or index >= ENTRY_COUNT:
		return false
	return index < 10 or index == ENDLESS_INDEX


## 下标 → 场地（前 5 张按白天~屋顶排，三种难度各占一行）
static func area_of(index: int) -> int:
	if index < 0 or index >= ENTRY_COUNT:
		return 0
	return index % 5 + 1


## 下标 → 难度
static func difficulty_of(index: int) -> int:
	if index < 0 or index >= ENTRY_COUNT:
		return 0
	if index < 5:
		return Difficulty.NORMAL
	if index < 10:
		return Difficulty.HARD
	return Difficulty.ENDLESS


## 难度 → 每阶波数
static func waves_per_stage_of(difficulty: int) -> int:
	return NORMAL_WAVES_PER_STAGE if difficulty == Difficulty.NORMAL else HARD_WAVES_PER_STAGE


## 难度 → 要守住的旗数（0 = 无尽）
static func flags_required_of(difficulty: int) -> int:
	match difficulty:
		Difficulty.NORMAL:
			return NORMAL_FLAGS
		Difficulty.HARD:
			return HARD_FLAGS
		_:
			return 0


## 场地 → 战斗场景 id
static func scene_of(area: int) -> StringName:
	return AREA_SCENES.get(area, &"")


## 场地 + 难度 → 关卡名（「白天」「黑夜(困难)」…）
static func display_name(area: int, difficulty: int) -> String:
	return "%s%s" % [AREA_NAMES.get(area, "?"), DIFFICULTY_SUFFIXES.get(difficulty, "")]


## 下标 → 关卡名
static func display_name_of(index: int) -> String:
	return display_name(area_of(index), difficulty_of(index))


## 下标 → 关卡 id（`pvz:survival_01_normal`）
static func level_id(index: int) -> StringName:
	if not is_survival_index(index):
		return &""
	return StringName("pvz:survival_%02d_%s" % [
		area_of(index), DIFFICULTY_KEYS[difficulty_of(index)],
	])


## 关卡 id → 挑战表下标（登记时取名字用；空位 / 未知返回 -1）
static func entry_index_of(level_id_value: StringName) -> int:
	for index in ENTRY_COUNT:
		if is_survival_index(index) and level_id(index) == level_id_value:
			return index
	return -1


## 全部生存关 id（登记顺序 = 挑战表下标顺序；空位不登记）
static func get_all_level_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	for index in ENTRY_COUNT:
		if not is_survival_index(index):
			continue
		ids.append(level_id(index))
	return ids
#endregion


#region 记录 / 奖杯
## 当前记录（0 = 没打过）
static func record_of(index: int) -> int:
	var profile := UserManager.get_current_profile()
	if profile == null or not is_survival_index(index):
		return 0
	return profile.get_challenge_record(index)


## 是否算「通关」（原版 `HasBeatenChallenge`：普通 5 旗 / 困难 10 旗；无限永远不算）
static func is_beaten(index: int) -> bool:
	if not is_survival_index(index):
		return false
	var required := flags_required_of(difficulty_of(index))
	return required > 0 and record_of(index) >= required


## 这一张卡是否是无限关
static func is_endless(index: int) -> bool:
	return is_survival_index(index) and difficulty_of(index) == Difficulty.ENDLESS


## 打到一半输了也要落盘（原版 `SurvivalSaveScore()`）：只往高了记
static func save_score(index: int, flags: int) -> void:
	var profile := UserManager.get_current_profile()
	if profile == null or not is_survival_index(index) or flags <= 0:
		return
	var old := profile.get_challenge_record(index)
	if flags <= old:
		return
	profile.set_challenge_record(index, flags)
	UserManager.save_users()
	Log.info("生存进度：「%s」记录更新到 %d 面旗" % [display_name_of(index), flags])


## 通关结算：写旗数 + 金币；首次达标时点亮「有新生存关」标记
##
## 返回：`{ok, challenge_index, challenge_name, first_clear, record, unlocked, coins}`
static func complete(index: int, flags: int, coins: int, challenge_name: String) -> Dictionary:
	var profile := UserManager.get_current_profile()
	if profile == null:
		Log.error("生存进度：没有当前用户，通关结算被忽略")
		return {"ok": false}
	if not is_survival_index(index):
		Log.error("生存进度：挑战表下标越界（%d），通关结算被忽略" % index)
		return {"ok": false}
	var required := flags_required_of(difficulty_of(index))
	var old := profile.get_challenge_record(index)
	var first_clear := required > 0 and old < required
	profile.set_challenge_record(index, maxi(old, flags))
	profile.add_coins(coins)
	var unlocked: Array[String] = []
	if first_clear:
		profile.has_new_survival = true
		unlocked.append("survival")
	UserManager.save_users()
	Log.info("生存进度：「%s」通关（下标 %d，%d 面旗%s，金币 %d）"
		% [challenge_name, index, flags, "，首次" if first_clear else "，重玩", coins])
	return {
		"ok": true,
		"challenge_index": index,
		"challenge_name": challenge_name,
		"first_clear": first_clear,
		"record": profile.get_challenge_record(index),
		"unlocked": unlocked,
		"coins": coins,
	}
#endregion
