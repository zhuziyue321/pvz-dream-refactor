class_name AdventureProgress
extends RefCounted
## 冒险模式的「进度层」：按当前存档拿进关参数，通关后推进存档。
##
## 分工：
##   · **这一关怎么打**（场景 / 波数 / 首波 / 特殊规则）在关卡脚本里，见 `BattleLevel` 与
##     `src/core/battle/levels/adventure_XX_YY.gd`；本类只负责「该打第几关」；
##   · `PlayerProfile`（`user://users/<id>/profile.json`）：下一关 / 金币 / 周目 / 模式解锁的权威；
##   · `AdventureSave`（`user://users/<id>/adventure.json`）：每关通关记录 / 奖励 / 续玩快照。
##
## 关卡序号口径照原版：1 = 1-1，50 = 5-10。
##
## 通关推进照原版 `LawnApp::UpdatePlayerProfileForFinishingLevel()`：
##   · 非最后一关且不是重玩 → `level + 1`；
##   · 通关 5-10 → `level = 1`、`finished_adventure + 1`、解锁生存模式；
##   · 重玩低关只写记录 / 金币，不动 `level`。
## 解锁礼物的时机与原版不同：原版是 3-2 / 4-6 第 5 波后掉礼物，这里在通关那一刻直接给
## （当前没有道具掉落系统；换成掉落时只改本文件，见 `docs/模块/战斗.md`）。

## 通关 3-2（第 22 关）解锁迷你游戏 / 4-6（第 36 关）解锁解谜（原版礼物关）
const MINIGAMES_UNLOCK_LEVEL := 22
const PUZZLE_UNLOCK_LEVEL := 36


#region 进关参数
## 当前周目（首周目 = 1；`finished_adventure` 是已通关周目数）
static func get_round() -> int:
	var profile := UserManager.get_current_profile()
	return profile.finished_adventure + 1 if profile != null else 1


## 拼出进关参数；[param level] 传 0 = 打当前该打的那一关。
## 没用户 / 序号非法 / 关卡脚本坏了都返回空字典（调用方据此提示，不要进关）。
static func build_entry(level: int = 0) -> Dictionary:
	var profile := UserManager.get_current_profile()
	if profile == null:
		Log.warn("冒险进度：没有当前用户，无法生成进关参数")
		return {}
	var target := level if level > 0 else profile.level
	if target < 1 or target > PlayerProfile.MAX_LEVEL:
		Log.error("冒险进度：关卡序号非法（%d）" % target)
		return {}
	var level_def := BattleLevels.create_adventure(ModLoader.registries, target)
	if level_def == null:
		Log.error("冒险进度：第 %d 关的定义取不到，进关被拒绝" % target)
		return {}
	var current_round := profile.finished_adventure + 1
	return {
		"level": target,
		"level_id": level_def.level_id,
		"display_name": level_def.display_name,
		"round": current_round,
		"scene_id": level_def.scene_id,
		"flow_id": level_def.flow_id,
		"wave_count": level_def.get_wave_count(current_round),
		"first_wave_delay": level_def.get_first_wave_delay(current_round),
		"is_replay": target < profile.level,
	}


## 取一关的关卡定义（战斗场景进关时用；不存在返回 null）
static func create_level(level: int) -> BattleLevel:
	return BattleLevels.create_adventure(ModLoader.registries, level)


## 一关是否是「重玩」（关卡号低于当前进度；原版 `mBoard->mIsReplay`）
static func is_replay(level: int) -> bool:
	var profile := UserManager.get_current_profile()
	return profile != null and level < profile.level


## 铲子是否已解锁（通关 1-4 之后；判定在 `PlayerProfile.is_shovel_unlocked()`）
static func is_shovel_unlocked() -> bool:
	var profile := UserManager.get_current_profile()
	return profile != null and profile.is_shovel_unlocked()
#endregion


#region 通关结算
## 一关通关后推进存档（幂等：重复调用只会重复写同一份记录 + 金币）。
##
## [param coins] 本关拾取的金币（由战斗侧结算传入；没有金币系统时传 0）
## [param is_replay_override] 是否重玩；不传时按「关卡号 < 当前进度」自动判断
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
	var result := {
		"ok": true,
		"level": level,
		"round": current_round,
		"next_level": next_level,
		"finished_round": started_next_round,
		"unlocked": unlocked,
		"coins": coins,
	}
	CoreEvents.emit(CoreEvents.ADVENTURE_LEVEL_COMPLETED, result.duplicate())
	CoreEvents.emit(CoreEvents.ADVENTURE_PROGRESS_CHANGED, {
		"level": level,
		"next_level": next_level,
		"round": current_round,
		"unlocked": unlocked,
		"coins": coins,
		"is_replay": replay,
	})
	return result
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
