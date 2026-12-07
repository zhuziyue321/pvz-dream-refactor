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
## 不在这里的卡片点下去仍是「关卡玩法尚未移植」；生存页 0~14 由 `SurvivalProgress` 直接映射
const IMPLEMENTED_LEVELS: Dictionary = {
	## 迷你游戏第 1 张（GameMode 枚举下标 15）：植物僵尸（ZomBotany）
	15: &"pvz:minigame_zombotany",
	## 迷你游戏第 17 张（GameMode 枚举下标 31）：植物僵尸 2（ZomBotany 2）
	31: &"pvz:minigame_zombotany_2",
	16: &"pvz:minigame_01_bowling",
	## 迷你游戏第 2 张（GameMode 枚举下标 32）：坚果保龄球2
	32: &"pvz:minigame_02_bowling2",
	## 迷你游戏第 3 张（GameMode 枚举下标 18）：拉霸（老虎机）
	17: &"pvz:minigame_03_slot_machine",
	## 迷你游戏第 4 张（GameMode 枚举下标 19）：僵尸迷阵（宝石迷阵）
	19: &"pvz:minigame_04_beghouled",
	## 迷你游戏第 7 张（GameMode 枚举下标 21）：观星
	21: &"pvz:minigame_07_seeing_stars",
	## 迷你游戏第 8 张（GameMode 枚举下标 23）：僵尸迷阵·旋风（宝石迷阵 转转看）
	23: &"pvz:minigame_08_beghouled_twist",
	## 迷你游戏第 10 张（GameMode 枚举下标 24）：小小大僵尸
	24: &"pvz:minigame_10_little_trouble",
	## 迷你游戏第 15 张（GameMode 枚举下标 29）
	29: &"pvz:minigame_15_whack_a_zombie",
	## 解谜页「花瓶终结者」九张盘 + 无限（原版 `GAMEMODE_SCARY_POTTER_1..9` / `_ENDLESS`）
	35: &"pvz:puzzle_vasebreaker_1",
	36: &"pvz:puzzle_vasebreaker_2",
	37: &"pvz:puzzle_vasebreaker_3",
	38: &"pvz:puzzle_vasebreaker_4",
	39: &"pvz:puzzle_vasebreaker_5",
	40: &"pvz:puzzle_vasebreaker_6",
	41: &"pvz:puzzle_vasebreaker_7",
	42: &"pvz:puzzle_vasebreaker_8",
	43: &"pvz:puzzle_vasebreaker_9",
	44: &"pvz:puzzle_vasebreaker_endless",
	## 解谜页「我是僵尸」九张盘 + 无限（原版 `GAMEMODE_PUZZLE_I_ZOMBIE_1..9` / `_ENDLESS`）
	45: &"pvz:puzzle_izombie_1",
	46: &"pvz:puzzle_izombie_2",
	47: &"pvz:puzzle_izombie_3",
	48: &"pvz:puzzle_izombie_4",
	49: &"pvz:puzzle_izombie_5",
	50: &"pvz:puzzle_izombie_6",
	51: &"pvz:puzzle_izombie_7",
	52: &"pvz:puzzle_izombie_8",
	53: &"pvz:puzzle_izombie_9",
	54: &"pvz:puzzle_izombie_endless",
}
## 挑战表总条数（`ChallengeDefs.ENTRIES` 现有 55 条：生存 15 + 迷你 20 + 解谜 20）
const CHALLENGE_COUNT := 55
## 拿满金向日葵奖杯要几座奖杯（原版 `TrophiesNeedForGoldSunflower()` = 48 - 已拿）
const GOLD_SUNFLOWER_TROPHIES := 48


## 这一项是不是已经通关过（原版 `HasBeatenChallenge()`）
##
## 生存页不是「打过就算」：普通要守满 5 面旗、困难 10 面旗，无限永远不算通关。
static func is_cleared(challenge_index: int) -> bool:
	if SurvivalProgress.is_survival_index(challenge_index):
		return SurvivalProgress.is_beaten(challenge_index)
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
		if SurvivalProgress.is_survival_slot(index):
			## 生存页四个空位没有关，不计奖杯
			if SurvivalProgress.is_survival_index(index) and SurvivalProgress.is_beaten(index):
				got += 1
		elif profile.get_challenge_record(index) > 0:
			got += 1
	return maxi(GOLD_SUNFLOWER_TROPHIES - got, 0)


## 挑战表下标对应的关卡 id；没实现返回空（生存页 0~14 直接查 `SurvivalProgress`）
static func get_level_id(challenge_index: int) -> StringName:
	if SurvivalProgress.is_survival_index(challenge_index):
		return SurvivalProgress.level_id(challenge_index)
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


## 通关结算：写挑战记录 + 金币；首次通关时点亮对应页的「新关卡」标记
##
## 原版三个标记分开：迷你游戏 `mHasNewMiniGame` / 花瓶终结者 `mHasNewScaryPotter` /
## 我是僵尸 `mHasNewIZombie`，选关界面按页读各自的标记闪「新」。
## 返回：`{ok, challenge_index, challenge_name, first_clear, record, unlocked, coins}`
static func complete(challenge_index: int, coins: int, challenge_name: String) -> Dictionary:
	if SurvivalProgress.is_survival_index(challenge_index):
		Log.error("挑战进度：生存下标 %d 要走 complete_survival()，已忽略" % challenge_index)
		return {"ok": false}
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
		## 原版通关一关后，选关界面把同一页的下一个可玩卡片标成「新」
		unlocked.append(_touch_new_flag(profile, challenge_index))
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


## 首次通关点亮哪一页的「新」标记，返回标记名（计分板 / 选关界面读）
static func _touch_new_flag(profile: PlayerProfile, challenge_index: int) -> String:
	var entry: Dictionary = ChallengeDefs.ENTRIES[challenge_index]
	if int(entry.get("page", -1)) != ChallengeDefs.PAGE_PUZZLE:
		profile.has_new_minigame = true
		return "minigame"
	if ChallengeDefs.is_izombie_group(challenge_index):
		profile.has_new_izombie = true
		return "izombie"
	profile.has_new_scary_potter = true
	return "scary_potter"


## 生存页通关结算：记录的是「守住几面旗」而不是「通关次数」，见 `SurvivalProgress.complete()`
static func complete_survival(challenge_index: int, flags: int, coins: int,
		challenge_name: String) -> Dictionary:
	if not SurvivalProgress.is_survival_index(challenge_index):
		Log.error("挑战进度：下标 %d 不是生存关，已忽略" % challenge_index)
		return {"ok": false}
	return SurvivalProgress.complete(challenge_index, flags, coins, challenge_name)


## 无尽砸罐子：每轮清完把轮数落盘（原版 `PuzzleSaveStreak()`），返回落盘后的记录
##
## 无尽关不算「通关」：不写奖杯、不点亮「新关卡」，记录只是最高轮数，卡片按「%d轮」显示。
static func save_pot_streak(challenge_index: int, rounds: int) -> int:
	var profile := UserManager.get_current_profile()
	if profile == null:
		Log.warn("挑战进度：没有当前用户，砸罐子轮数没落盘")
		return 0
	if challenge_index < 0 or challenge_index >= CHALLENGE_COUNT:
		Log.error("挑战进度：砸罐子轮数下标越界（%d）" % challenge_index)
		return 0
	profile.set_challenge_record(challenge_index, maxi(rounds, 0))
	UserManager.save_users()
	return profile.get_challenge_record(challenge_index)


## 无尽我是僵尸：每轮吃完把轮数落盘（原版 `PuzzleSaveStreak()`），返回落盘后的记录
##
## 与无尽砸罐子同口径：不算通关、不写奖杯，记录只是最高轮数。
static func save_izombie_streak(challenge_index: int, rounds: int) -> int:
	var profile := UserManager.get_current_profile()
	if profile == null:
		Log.warn("挑战进度：没有当前用户，我是僵尸轮数没落盘")
		return 0
	if challenge_index < 0 or challenge_index >= CHALLENGE_COUNT:
		Log.error("挑战进度：我是僵尸轮数下标越界（%d）" % challenge_index)
		return 0
	profile.set_challenge_record(challenge_index, maxi(rounds, 0))
	UserManager.save_users()
	return profile.get_challenge_record(challenge_index)
