class_name BattleLevel
extends RefCounted
## 一关的战斗定义：**一关一个脚本**，脚本 `_init()` 里写这一关的流程参数。
##
## 与 Dream `LevelScriptBase` 的关系：那边一关一个 `.gd`（`adventure_XX_YY.gd`），
## 脚本里写场景 / 波数 / 首波 / 特殊机制，`run_flow()` 写流程；本作把「流程」抽成
## `BattleFlow` 阶段机（可注册、可替换），关卡脚本只负责**给流程喂参数**与**覆写钩子**：
##
##   extends BattleLevel
##   func _init() -> void:
##       adventure_level = 1
##       display_name = "1-1"
##       scene_id = BattleScenes.FRONT_DAY
##       wave_count = 4
##
##   ## 这一关流程特殊就覆写（例：1-2 首周目首波 50 秒）
##   func get_first_wave_delay(round_index: int = 1) -> float:
##       if round_index == 1:
##           return 50.0
##       return super.get_first_wave_delay(round_index)
##
## 注册表里登记的是**脚本路径**（`pvz:level` 表，见 `BattleLevels`），按需 `new()` 一份：
## 启动期不编译 50 个关卡脚本（Dream 实测那一步要好几秒）。
##
## 边界：关卡脚本只决定「这一关怎么打」；跨关复用的机制（波数二周目规则、胜负判定）
## 归流程 / 进度层，不要复制到每个关卡脚本里。

## 默认流程：冒险模式（模组关卡换流程就改 `flow_id`）
const DEFAULT_FLOW_ID := BattleFlows.ADVENTURE
## 原版 `ZOMBIE_COUNTDOWN_FIRST_WAVE` = 1800 tick = 18 秒
const DEFAULT_FIRST_WAVE_DELAY := 18.0
## 二周目规则里「不足 10 波补到」的目标波数（原版 `mNumWaves < 10 ? 20 : ...`）
const SECOND_ROUND_MIN_WAVES := 20
## 二周目其余关卡加多少波（原版 `mNumWaves + 10`）
const SECOND_ROUND_EXTRA_WAVES := 10

## 注册表 key（`pvz:adventure_01_01`；由 `BattleLevels.create()` 填）
var level_id: StringName = &""
## 冒险关卡序号（1 = 1-1，50 = 5-10）；非冒险模式可为 0
var adventure_level: int = 0
## 显示名（`1-1` / 迷你游戏名）
var display_name: String = ""
## 使用哪一个战斗场景（`battle_scene` 表 id，如 `pvz:front_day`）
var scene_id: StringName = &""
## 使用哪一条战斗流程（`battle_flow` 表 id）
var flow_id: StringName = DEFAULT_FLOW_ID
## 首周目波数（二周目由 `get_wave_count()` 按原版规则换算）
var wave_count: int = 10
## 首波延迟（秒）
var first_wave_delay: float = DEFAULT_FIRST_WAVE_DELAY
## 迷你 boss 关（原版 `IsMiniBossLevel()`：1-10 / 2-10 / 3-10 / 4-10）：
## 二周目**不**按「不足 10 补到 20、其余 +10」加波
var is_mini_boss: bool = false
## 最终 boss 关（原版 5-10，僵王战）
var is_final_boss: bool = false
## 本关通关掉落的战利品 id（原版戴夫礼物；当前没有掉落系统，留空）
var complete_loot: String = ""


## 本周目实际波数（原版 `Board::PickZombieWaves()` 的二周目分支）
func get_wave_count(round_index: int = 1) -> int:
	var waves := maxi(wave_count, 1)
	if round_index > 1 and not is_mini_boss:
		waves = SECOND_ROUND_MIN_WAVES if waves < SECOND_ROUND_MIN_WAVES \
			else waves + SECOND_ROUND_EXTRA_WAVES
	return waves


## 首波延迟（秒）；1-2 这类特殊关在子类覆写
func get_first_wave_delay(_round_index: int = 1) -> float:
	return first_wave_delay


## 把本关参数套进一份流程实例（宿主进关时调；场景实例由宿主从注册表取）
func configure_flow(flow: BattleFlow, scene: BattleSceneSetting, round_index: int = 1) -> void:
	if flow == null:
		Log.error("BattleLevel(%s)：configure_flow 收到空流程" % String(level_id))
		return
	flow.setup(scene, adventure_level, round_index,
		get_wave_count(round_index), get_first_wave_delay(round_index))


#region 流程钩子（子类按需覆写；默认什么都不做）
## 流程开始（入场）时
func on_flow_started(_flow: BattleFlow) -> void:
	pass


## 发一波僵尸时
func on_wave_started(_flow: BattleFlow, _wave: int, _is_flag: bool) -> void:
	pass


## 本关胜利
func on_level_won(_flow: BattleFlow) -> void:
	pass


## 本关失败
func on_level_lost(_flow: BattleFlow) -> void:
	pass
#endregion


## 数据是否可用（登记后由 `BattleLevels.create()` 校验）
func is_valid() -> bool:
	return adventure_level >= 0 \
		and not display_name.is_empty() \
		and scene_id != &"" \
		and wave_count > 0 \
		and not flow_id.is_empty()
