class_name BattleFlows
extends RefCounted
## `battle_flow` 注册表：**战斗段执行器**的「id → 流程脚本」。
##
## 流程编排写在关卡脚本的 `run_flow()` 里（`BattleLevel` + `timeline/`），本表登记的是
## 「开打之后怎么数波次」那一段（`BattleFlow`：波次 / 倒计时 / 胜负），所以：
##   · 业务代码按 id 取（`create()`），每次进关 `new()` 一份新流程，互不污染状态；
##   · 模组要换掉整类关卡的节奏 → 注册自己的 `BattleFlow` 子类，关卡引用那个 id 即可。
##
## 登记时机同场景表：`CoreBattleContent.register_all()`，在模组 `on_load()` 之前。
## 取用：`BattleFlows.create(ModLoader.registries, BattleFlows.ADVENTURE)`。

## 注册表名
const TABLE := &"battle_flow"

#region 核心流程 id
## 冒险模式（本作唯一实现；其它模式以后要么复用、要么注册自己的流程）
const ADVENTURE := &"pvz:adventure"
## 生存模式（多阶 / 旗间不结算，见 `BattleFlowSurvival`）
const SURVIVAL := &"pvz:survival"
#endregion

## 核心流程的脚本路径（登记值里存它；取用走 AssetRegistry，不写裸 load）
const ADVENTURE_SCRIPT := "res://src/core/battle/battle_flow.gd"
const ADVENTURE_DISPLAY_NAME := "冒险模式"
const SURVIVAL_SCRIPT := "res://src/core/battle/battle_flow_survival.gd"
const SURVIVAL_DISPLAY_NAME := "生存模式"


#region 登记
## 把核心流程登记进 `battle_flow` 表；返回成功条数
static func register_into(registries: ModRegistries) -> int:
	if registries == null:
		Log.error("BattleFlows：注册表集合不可用，流程登记被跳过")
		return 0
	var registered := 0
	if registries.register(TABLE, ADVENTURE, {
		"script": ADVENTURE_SCRIPT,
		"display_name": ADVENTURE_DISPLAY_NAME,
	}):
		registered += 1
	if registries.register(TABLE, SURVIVAL, {
		"script": SURVIVAL_SCRIPT,
		"display_name": SURVIVAL_DISPLAY_NAME,
	}):
		registered += 1
	return registered
#endregion


#region 取用
## 某条流程的登记内容（`{script, display_name}`）；没登记返回空字典
static func find_definition(registries: ModRegistries, flow_id: Variant = ADVENTURE) -> Dictionary:
	if registries == null:
		return {}
	var table := registries.get_registry(TABLE)
	if table == null:
		Log.warn("BattleFlows：`%s` 表还不存在（核心内容没登记？）" % String(TABLE))
		return {}
	var entry: Variant = table.get_entry(flow_id)
	if entry is Dictionary:
		return (entry as Dictionary).duplicate()
	return {}


## 按 id 造一份流程实例；没登记 / 脚本坏 / 类型不对返回 null（已打日志）
static func create(registries: ModRegistries, flow_id: Variant = ADVENTURE) -> BattleFlow:
	var definition := find_definition(registries, flow_id)
	if definition.is_empty():
		Log.error("BattleFlows：没有登记流程 %s" % String(flow_id))
		return null
	var script_path := String(definition.get("script", ""))
	if script_path.is_empty():
		Log.error("BattleFlows：流程 %s 没写 script 路径" % String(flow_id))
		return null
	var script := AssetRegistry.get_resource(script_path) as Script
	if script == null:
		Log.error("BattleFlows：流程脚本取不到（%s → %s）" % [String(flow_id), script_path])
		return null
	var flow := script.new() as BattleFlow
	if flow == null:
		Log.error("BattleFlows：流程脚本不是 BattleFlow 子类（%s）" % script_path)
		return null
	return flow
#endregion
