class_name AdventureProgress
extends RefCounted
## 冒险模式的「规则层」：关卡序号 → 进关参数，通关后推进存档。
##
## 数据分两处（口径见 `AdventureSave` 的类注释，不要双份）：
##   · `PlayerProfile`（`user://users.json`）：下一关 / 金币 / 周目 / 模式解锁；
##   · `AdventureSave`（`user://users/<id>/adventure.json`）：每关通关记录 / 奖励 / 续玩快照。
##
## 关卡序号口径照原版：1 = 1-1，50 = 5-10。大关（10 关一页）决定场景：
##   1-10 前院白天、11-20 前院夜晚、21-30 后院泳池、31-40 后院浓雾、41-50 屋顶。
##   原版 5-10 走 `background6boss`（僵王屋顶夜），本作六个场景里没有 boss 场景，先归屋顶；
##   僵王是关卡级机制（后续接入），不影响场景表。
##
## 通关推进照原版 `LawnApp::UpdatePlayerProfileForFinishingLevel()`：
##   · 非最后一关且不是重玩 → `level + 1`；
##   · 通关 5-10 → `level = 1`、`finished_adventure + 1`、解锁生存模式；
##   · 重玩低关只写记录 / 金币，不动 `level`。
## 解锁礼物的时机与原版不同：原版是 3-2 / 4-6 第 5 波后掉礼物，这里在通关那一刻直接给
## （当前没有道具掉落系统；换成掉落时只改本文件，见 `docs/模块/战斗.md`）。

## 冒险模式使用的战斗流程 id
const FLOW_ID := BattleFlows.ADVENTURE
## 原版 100 tick = 1 秒
const TICKS_PER_SECOND := 100.0
## 原版 `ZOMBIE_COUNTDOWN_FIRST_WAVE` = 1800 tick
const FIRST_WAVE_DELAY := 18.0
## 原版 1-2（首周目）用的是 `ZOMBIE_COUNTDOWN * 2` = 5000 tick
const FIRST_WAVE_DELAY_TUTORIAL := 50.0
## 通关 3-2（第 22 关）解锁迷你游戏 / 4-6（第 36 关）解锁解谜（原版礼物关）
const MINIGAMES_UNLOCK_LEVEL := 22
const PUZZLE_UNLOCK_LEVEL := 36
## 迷你 boss 关：二周目不按「<10 → 20 / 其余 +10」加波（原版 `IsMiniBossLevel()`）
const MINI_BOSS_LEVELS: Array[int] = [10, 20, 30, 40]

## 原版 `gZombieWaves[50]`（`Lawn/Challenge.cpp`）：首周目每关波数
const ADVENTURE_WAVES: Array[int] = [
	4, 6, 8, 10, 8, 10, 20, 10, 20, 20,
	10, 20, 10, 20, 10, 10, 20, 10, 20, 20,
	10, 20, 20, 30, 20, 20, 30, 20, 30, 30,
	10, 20, 10, 20, 20, 10, 20, 10, 20, 20,
	10, 20, 20, 30, 20, 20, 30, 20, 30, 30,
]


#region 关卡 → 进关参数
## 关卡序号对应的场景 id；非法序号返回空
static func get_scene_id(level: int) -> StringName:
	if level < 1 or level > PlayerProfile.MAX_LEVEL:
		return &""
	var area := floori(float(level - 1) / float(PlayerProfile.LEVELS_PER_AREA)) + 1
	match area:
		1:
			return BattleScenes.FRONT_DAY
		2:
			return BattleScenes.FRONT_NIGHT
		3:
			return BattleScenes.BACKYARD
		4:
			return BattleScenes.FOG
		_:
			return BattleScenes.ROOF


## 本关总波数（原版 `Board::PickZombieWaves()`）
static func get_wave_count(level: int, round: int = 1) -> int:
	if level < 1:
		return ADVENTURE_WAVES[0]
	var index := clampi(level - 1, 0, ADVENTURE_WAVES.size() - 1)
	var waves: int = ADVENTURE_WAVES[index]
	## 二周目及以后：除迷你 boss 关外，不足 10 波的补到 20，其余 +10
	if round > 1 and not MINI_BOSS_LEVELS.has(level):
		waves = 20 if waves < 10 else waves + 10
	return waves


## 首波延迟（秒）：1-2 首周目 50 秒，其余 18 秒
static func get_first_wave_delay(level: int, round: int = 1) -> float:
	if round == 1 and level == 2:
		return FIRST_WAVE_DELAY_TUTORIAL
	return FIRST_WAVE_DELAY


## 当前周目（首周目 = 1；`finished_adventure` 是已通关周目数）
static func get_round() -> int:
	var profile := UserManager.get_current_profile()
	return profile.finished_adventure + 1 if profile != null else 1


## 拼出进关参数；[param level] 传 0 = 打当前该打的那一关。
## 没用户 / 序号非法返回空字典（调用方据此提示，不要进关）。
static func build_entry(level: int = 0) -> Dictionary:
	var profile := UserManager.get_current_profile()
	if profile == null:
		Log.warn("冒险进度：没有当前用户，无法生成进关参数")
		return {}
	var target := level if level > 0 else profile.level
	if target < 1 or target > PlayerProfile.MAX_LEVEL:
		Log.error("冒险进度：关卡序号非法（%d）" % target)
		return {}
	var current_round := profile.finished_adventure + 1
	return {
		"level": target,
		"round": current_round,
		"scene_id": get_scene_id(target),
		"flow_id": FLOW_ID,
		"wave_count": get_wave_count(target, current_round),
		"first_wave_delay": get_first_wave_delay(target, current_round),
		"is_replay": target < profile.level,
	}


## 一关是否是「重玩」（关卡号低于当前进度；原版 `mBoard->mIsReplay`）
static func is_replay(level: int) -> bool:
	var profile := UserManager.get_current_profile()
	return profile != null and level < profile.level
#endregion


#region 通关结算
## 一关通关后推进存档（幂等：重复调用只会重复写同一份记录 + 金币）。
##
## [param coins] 本关拾取的金币（由战斗侧结算传入；没有金币系统时传 0）
## [param is_replay] 是否重玩；不传时按「关卡号 < 当前进度」自动判断
## 返回：`{ok, level, round, next_level, finished_round, unlocked, coins}`
static func complete_level(level: int, coins: int, is_replay_override: bool = false) -> Dictionary:
	var profile := UserManager.get_current_profile()
	if profile == null:
		Log.error("冒险进度：没有当前用户，通关结算被忽略")
		return {"ok": false}
	if level < 1 or level > PlayerProfile.MAX_LEVEL:
		Log.error("冒险进度：关卡序号非法（%d），通关结算被忽略" % level)
		return {"ok": false}

	var current_round := profile.finished_adventure + 1
	var replay := is_replay_override or level < profile.level

	## 明细先落：记录 + 清续玩快照
	var save := AdventureSave.load_from_dir(UserManager.get_current_user_dir())
	save.mark_cleared(level, current_round, coins)
	save.clear_battle_snapshot()
	save.save()

	profile.add_coins(coins)
	var unlocked: Array[String] = []
	var started_next_round := false
	var next_level := profile.level

	if not replay:
		if level >= PlayerProfile.MAX_LEVEL:
			## 通关 5-10：回到 1-1、周目 +1、解锁生存模式（原版 SetLevel(51) / SetLevel(1) 的分支）
			profile.level = 1
			profile.finished_adventure += 1
			started_next_round = true
			if not profile.has_unlocked_survival_mode:
				profile.has_unlocked_survival_mode = true
				unlocked.append("survival_mode")
		else:
			profile.level = level + 1
		next_level = profile.level
		if level == MINIGAMES_UNLOCK_LEVEL and not profile.has_unlocked_minigames:
			profile.has_unlocked_minigames = true
			unlocked.append("minigames")
		if level == PUZZLE_UNLOCK_LEVEL and not profile.has_unlocked_puzzle_mode:
			profile.has_unlocked_puzzle_mode = true
			unlocked.append("puzzle")

	UserManager.save_users()
	Log.info("冒险进度：通关第 %d 关（周目 %d%s，金币 %d，下一关 %d）"
		% [level, current_round, "，重玩" if replay else "", coins, next_level])
	return {
		"ok": true,
		"level": level,
		"round": current_round,
		"next_level": next_level,
		"finished_round": started_next_round,
		"unlocked": unlocked,
		"coins": coins,
	}
#endregion


#region 关卡内续玩
## 把当前战斗流程的快照写进冒险存档（退出战斗时调）
static func save_battle_snapshot(flow: BattleFlow) -> bool:
	if flow == null:
		return false
	var dir := UserManager.get_current_user_dir()
	if dir.is_empty():
		return false
	var save := AdventureSave.load_from_dir(dir)
	save.set_battle_snapshot(flow.to_dict())
	save.save()
	return true


## 取某关的续玩快照；没有 / 关卡对不上返回空字典
static func load_battle_snapshot(level: int) -> Dictionary:
	var dir := UserManager.get_current_user_dir()
	if dir.is_empty():
		return {}
	var save := AdventureSave.load_from_dir(dir)
	var snapshot := save.get_battle_snapshot()
	if snapshot.is_empty():
		return {}
	if int(snapshot.get("level", 0)) != level:
		return {}
	return snapshot


## 丢掉续玩快照（主动放弃 / 通关后）
static func clear_battle_snapshot() -> void:
	var dir := UserManager.get_current_user_dir()
	if dir.is_empty():
		return
	var save := AdventureSave.load_from_dir(dir)
	save.clear_battle_snapshot()
	save.save()
#endregion
