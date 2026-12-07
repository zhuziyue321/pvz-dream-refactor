class_name BattleLauncher
extends RefCounted
## 进关的唯一入口：把「这一关怎么打」的参数交给战斗场景，并切过去。
##
## 为什么需要它：`GlobalUtils.change_scene()` 只吃路径，`change_scene_to_packed` 也不带参数；
## 战斗场景 `_ready()` 时需要一个**进关参数包**（关卡 / 场景 / 流程 / 波数 / 首波 / 周目）。
## 参数在这里寄存一份，战斗场景 `take()` 取走即清，避免重进同一关时读到上一次的残值。
##
## 用法：
##   var entry := AdventureProgress.build_entry()
##   BattleLauncher.enter(entry)          ## 校验 + 寄存 + 切场景
##   ## 战斗场景 _ready(): var entry := BattleLauncher.take()
##
## 为什么用 static 变量而不是 autoload：只在切场景这一瞬间传递、生命周期极短，
## 加一个 autoload 反而多一个常驻节点；脚本级 static 在场景切换（以及 `reload_mods`
## 重新编译脚本）时正好清掉，符合「一次性交接」的语义。

## 战斗场景（表现层）路径：装配底图 / HUD / 流程宿主
const BATTLE_SCENE_PATH := "res://src/battle/battle_screen.tscn"
## 主菜单路径：战斗里退出 / 结算后回这里
const START_MENU_PATH := "res://src/menus/start_menu/start_menu.tscn"
## 选关界面路径（生存 / 迷你游戏 / 解谜三页共用；进哪一页写在 `ChallengeScreen.requested_page`）
const CHALLENGE_SCREEN_PATH := "res://src/menus/challenge_screen/challenge_screen.tscn"

## 待进关的参数包（`AdventureProgress.build_entry()` 的形状）
static var _pending_entry: Dictionary = {}


#region 交接
## 校验并寄存进关参数；参数不全返回 false（已打日志，调用方留在原界面）
static func prepare(entry: Dictionary) -> bool:
	if entry.is_empty():
		Log.error("BattleLauncher：进关参数为空，无法进入关卡")
		return false
	var level := int(entry.get("level", 0))
	var is_challenge := entry.has("challenge_index")
	## 模组自制关卡（如 `mods/custom_level`）：不占冒险序号，`level` 恒为 0，
	## 靠 `level_id`（`命名空间:关卡`）+ `custom_level` 标记进关
	var is_custom := bool(entry.get("custom_level", false))
	if level <= 0 and not is_challenge and not is_custom:
		Log.error("BattleLauncher：进关参数缺少有效 level（%s）" % str(entry.get("level")))
		return false
	var label := "第 %d 关" % level
	if is_challenge:
		label = String(entry.get("challenge_name", ""))
	elif is_custom:
		label = "自制关卡「%s」" % String(entry.get("display_name", entry.get("level_id", "")))
	if StringName(entry.get("scene_id", &"")) == &"":
		Log.error("BattleLauncher：%s 缺少 scene_id" % label)
		return false
	if StringName(entry.get("flow_id", &"")) == &"":
		Log.error("BattleLauncher：%s 缺少 flow_id" % label)
		return false
	if int(entry.get("wave_count", 0)) <= 0:
		Log.error("BattleLauncher：%s 的 wave_count 非法（%s）"
			% [label, str(entry.get("wave_count"))])
		return false
	_pending_entry = entry.duplicate(true)
	return true


## 取走上一步寄存的参数（取完即清；没有则返回空字典）
static func take() -> Dictionary:
	var entry := _pending_entry
	_pending_entry = {}
	return entry


## 有没有待进关的参数（调试 / 自检用）
static func has_pending() -> bool:
	return not _pending_entry.is_empty()


## 丢掉待进关参数（进关失败 / 测试收尾）
static func clear() -> void:
	_pending_entry = {}
#endregion


#region 切换场景
## 校验 → 寄存 → 切战斗场景；返回是否已经发起切换
static func enter(entry: Dictionary) -> bool:
	if not prepare(entry):
		return false
	Log.info("BattleLauncher：进入 %s（%s / %s）→ %s"
		% [String(entry.get("challenge_name", entry.get("display_name",
		"第 %d 关" % int(entry.get("level", 0))))),
		String(entry.get("level_id", "")), String(entry.get("scene_id", "")), BATTLE_SCENE_PATH])
	GlobalUtils.change_scene(BATTLE_SCENE_PATH)
	return true


## 回主菜单（战斗退出 / 结算 / 参数异常时调）
static func leave_to_start_menu() -> void:
	GlobalUtils.change_scene(START_MENU_PATH)
#endregion
