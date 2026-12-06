class_name ChallengeProgress
extends RefCounted
## 迷你游戏的「进度层」：按挑战表下标拼进关参数，通关后写 `PlayerProfile.challenge_records`。
##
## 与 `AdventureProgress` 的分工相同：关卡怎么打写在 `minigame_XX_*.gd`，
## 本类只负责「从选关界面进哪一关」和「通关记录 / 奖杯 / 新解锁标记」。
##
## 挑战记录口径照原版：`PlayerProfile.challenge_records[挑战表下标]`，
## 0 = 未通关，≥1 = 通关次数；奖杯（迷你游戏关卡奖励）由战斗流程掉，本类只管写记录。

## 挑战表下标 → 已经能玩的关卡 id（`BattleLevels.MINIGAME_LEVELS` 的子集）
## 不在这里的卡片点下去仍是「关卡玩法尚未移植」。
const IMPLEMENTED_LEVELS: Dictionary = {
	16: &"pvz:minigame_01_bowling",
	## 迷你游戏第 10 张（GameMode 枚举下标 24）：小小大僵尸
	24: &"pvz:minigame_10_little_trouble",
	## 迷你游戏第 15 张（GameMode 枚举下标 29）
	29: &"pvz:minigame_15_whack_a_zombie",
}
## 挑战表总条数（原版 4 页 × 12 = 48；`PlayerProfile.challenge_records` 的下标范围）
const CHALLENGE_COUNT := 48
## 拿满金向日葵奖杯要几座奖杯（原版 `TrophiesNeedForGoldSunflower()` = 48 - 已拿）
const GOLD_SUNFLOWER_TROPHIES := 48


## 这一项是不是已经通关过（原版 `HasBeatenChallenge()`）
static func is_cleared(challenge_index: int) -> bool:
	var profile := UserManager.get_current_profile()
	if profile == null or challenge_index < 0 or challenge_index >= CHALLENGE_COUNT:
		return false
	return profile.get_challenge_record(challenge_index) > 0


## 还差几座奖杯才凑齐金向日葵（原版 `TrophiesNeedForGoldSunflower()`）
##
## 原版按 48 条挑战记录（生存 / 挑战 / 解谜三页）里「通关过」的条数算，
## 本项目只有 `challenge_records` 这一份记录，口径一致。
static func trophies_needed() -> int:
	var profile := UserManager.get_current_profile()
	if profile == null:
		return GOLD_SUNFLOWER_TROPHIES
	var got := 0
	for index in CHALLENGE_COUNT:
		if profile.get_challenge_record(index) > 0:
			got += 1
	return maxi(GOLD_SUNFLOWER_TROPHIES - got, 0)


## 挑战表下标对应的关卡 id；没实现返回空
static func get_level_id(challenge_index: int) -> StringName:
	return StringName(IMPLEMENTED_LEVELS.get(challenge_index, &""))


## 拼出进关参数（形状与 `AdventureProgress.build_entry()` 对齐，`level` 固定 0）
##
## 没用户 / 关卡没登记 / 脚本坏了返回空字典。
static func build_entry(challenge_index: int, level_id: StringName) -> Dictionary:
	var profile := UserManager.get_current_profile()
	if profile == null:
		Log.warn("挑战进度：没有当前用户，无法生成进关参数")
		return {}
	var level_def := BattleLevels.create(ModLoader.registries, level_id)
	if level_def == null:
		Log.error("挑战进度：关卡 %s 的定义取不到，进关被拒绝" % String(level_id))
		return {}
	return {
		"level": 0,
		"level_id": level_def.level_id,
		"display_name": level_def.display_name,
		"challenge_index": challenge_index,
		"challenge_name": level_def.display_name,
		"round": 1,
		"scene_id": level_def.scene_id,
		"flow_id": level_def.flow_id,
		"wave_count": level_def.get_wave_count(1),
		"first_wave_delay": level_def.get_first_wave_delay(1),
		"is_replay": profile.get_challenge_record(challenge_index) > 0,
	}


## 通关结算：写挑战记录 + 金币；首次通关时点亮「有新迷你游戏」标记
##
## 返回：`{ok, challenge_index, challenge_name, first_clear, record, unlocked, coins}`
static func complete(challenge_index: int, coins: int, challenge_name: String) -> Dictionary:
	var profile := UserManager.get_current_profile()
	if profile == null:
		Log.error("挑战进度：没有当前用户，通关结算被忽略")
		return {"ok": false}
	if challenge_index < 0 or challenge_index >= CHALLENGE_COUNT:
		Log.error("挑战进度：挑战表下标越界（%d），通关结算被忽略" % challenge_index)
		return {"ok": false}

	var first_clear := profile.get_challenge_record(challenge_index) == 0
	profile.set_challenge_record(challenge_index, maxi(profile.get_challenge_record(challenge_index), 1))
	profile.add_coins(coins)
	var unlocked: Array[String] = []
	if first_clear:
		## 原版通关一个迷你游戏后，选关界面把下一个可玩的卡片标成「新」
		profile.has_new_minigame = true
		unlocked.append("minigame")
	UserManager.save_users()
	Log.info("挑战进度：「%s」通关（下标 %d%s，金币 %d）"
		% [challenge_name, challenge_index, "，首次" if first_clear else "，重玩", coins])
	return {
		"ok": true,
		"challenge_index": challenge_index,
		"challenge_name": challenge_name,
		"first_clear": first_clear,
		"record": profile.get_challenge_record(challenge_index),
		"unlocked": unlocked,
		"coins": coins,
	}
