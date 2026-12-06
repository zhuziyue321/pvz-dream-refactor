class_name AwardLauncher
extends RefCounted
## 进颁奖屏的唯一入口：把「这一屏画哪件战利品」寄存给 `award_screen.tscn`，再切过去。
##
## 为什么需要它：颁奖屏现在是**独立场景**（原版 `LawnApp::ShowAwardScreen()` 也是整屏换过去），
## `GlobalUtils.change_scene()` 只吃路径、不带参数；颁奖场景 `_ready()` 时需要一个参数包：
##   `{loot_id, level, adventure, award_override, next_level}`
## 参数在这里寄存一份，场景 `take()` 取走即清，重进同一屏不会读到上一次的残值。
##
## 用法（战斗结束回调里）：
##   AwardLauncher.enter({
##       "loot_id": String(_level_loot.id),
##       "level": 8,
##       "adventure": true,
##       "award_override": -1,          ## -1 = 跟战利品走；`CREDITS_NOTE` 只给终关第二屏
##       "next_level": 9,
##   })
##   ## 颁奖场景 _ready(): var payload := AwardLauncher.take()
##
## 为什么用 static 变量而不是 autoload：与 `BattleLauncher` 同口径，只在切场景这一瞬间
## 传递；场景切换 / 脚本重编译时自然清掉，符合「一次性交接」的语义。

## 颁奖屏场景路径
const AWARD_SCENE_PATH := "res://src/battle/loot/award_screen.tscn"

## 待进颁奖屏的参数包
static var _pending_payload: Dictionary = {}


#region 交接
## 校验并寄存参数；战利品 id 为空 / 关卡号为负返回 false（已打日志，调用方自己兜底）
static func prepare(payload: Dictionary) -> bool:
	if payload.is_empty():
		Log.error("AwardLauncher：颁奖屏参数为空，无法进入")
		return false
	if String(payload.get("loot_id", "")).is_empty():
		Log.error("AwardLauncher：颁奖屏参数缺少 loot_id")
		return false
	if int(payload.get("level", 0)) < 0:
		Log.error("AwardLauncher：颁奖屏参数 level 非法（%s）" % str(payload.get("level")))
		return false
	_pending_payload = payload.duplicate(true)
	return true


## 取走上一步寄存的参数（取完即清；没有则返回空字典）
static func take() -> Dictionary:
	var payload := _pending_payload
	_pending_payload = {}
	return payload


## 有没有待进颁奖屏的参数
static func has_pending() -> bool:
	return not _pending_payload.is_empty()


## 丢掉待进参数（进屏失败 / 测试收尾）
static func clear() -> void:
	_pending_payload = {}
#endregion


#region 切换场景
## 校验 → 寄存 → 切颁奖场景；返回是否已经发起切换
static func enter(payload: Dictionary) -> bool:
	if not prepare(payload):
		return false
	Log.info("AwardLauncher：进入颁奖屏（战利品 %s / 第 %s 关 / 下一关 %s）→ %s"
		% [String(payload.get("loot_id", "")), str(payload.get("level", 0)),
		str(payload.get("next_level", 0)), AWARD_SCENE_PATH])
	GlobalUtils.change_scene(AWARD_SCENE_PATH)
	return true


## 用 `prepare()` 已经寄存的那份参数切场景（宿主要先收尾战斗、再切走时用）
static func launch() -> bool:
	if _pending_payload.is_empty():
		Log.error("AwardLauncher：没有待进的颁奖屏参数，launch 被忽略")
		return false
	GlobalUtils.change_scene(AWARD_SCENE_PATH)
	return true
#endregion
