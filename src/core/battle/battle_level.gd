class_name BattleLevel
extends RefCounted
## 一关的战斗定义：**一关一个脚本**，脚本 `_init()` 里写这一关的流程参数。
##
## 与 Dream `LevelScriptBase` 同构：**关卡 = 参数（`_init()`）+ 流程（`run_flow()`）**。
## 流程是一段顺序协程，用 `await` 串起 `timeline/events/` 里的步骤；一格一步，
## 翻这一个文件就知道本关教了什么 / 演了什么：
##
##   extends BattleLevel
##   func _init() -> void:
##       adventure_level = 1
##       display_name = "1-1"
##       scene_id = BattleScenes.FRONT_DAY
##       wave_count = 4
##
##   ## 这一关流程特殊就整个覆写（不覆写 = 基类的「展示僵尸 → 选卡 → 开战 → 结算」）
##   func run_flow(host: Node) -> void:
##       await show_zombie()
##       await choose_card()
##       await wait_seconds(2.0)     ## 教程 / 演出就写在这里
##       await start_battle()
##       await gain(level_complete_loot)
##
## 节奏参数（场景 / 波数 / 首波 / 周目换算 / 迷你 boss）仍写在字段与方法上，
## 由 `configure_flow()` 灌进 `BattleFlow`（战斗段执行器），关卡脚本不自己数倒计时。
##
## 注册表里登记的是**脚本路径**（`pvz:level` 表，见 `BattleLevels`），按需 `new()` 一份：
## 启动期不编译 50 个关卡脚本（Dream 实测那一步要好几秒）。
##
## 边界：关卡脚本只决定「这一关怎么打」；跨关复用的机制（波数二周目规则、胜负判定）
## 归流程 / 进度层，不要复制到每个关卡脚本里。一关独有的机制留在本文件（红线 7）：
## 在 `run_flow()` 里插事件、或覆写 `on_wave_started()` 这类钩子。

## 默认流程：冒险模式（模组关卡换流程就改 `flow_id`）
const DEFAULT_FLOW_ID := BattleFlows.ADVENTURE
## 原版 `ZOMBIE_COUNTDOWN_FIRST_WAVE` = 1800 tick = 18 秒
const DEFAULT_FIRST_WAVE_DELAY := 18.0
## 二周目规则里「不足 10 波补到」的目标波数（原版 `mNumWaves < 10 ? 20 : ...`）
const SECOND_ROUND_MIN_WAVES := 20
## 二周目其余关卡加多少波（原版 `mNumWaves + 10`）
const SECOND_ROUND_EXTRA_WAVES := 10
## 每个大关几小关（原版 `LEVELS_PER_AREA`）
const LEVELS_PER_AREA := 10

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
## 能不能选卡（原版传送带 / 预选卡填满的关卡不能选；`false` 时 `run_flow()` 整步跳过选卡）
var can_choose_cards: bool = true
## 开局阳光（原版 `Board::mSunMoney`，多数冒险关 50；特殊关在脚本里覆盖）
var starting_sun: int = 50
## 本关卡槽格数（原版初始 6，买过卡槽扩充后 7~10；上限见 `SeedBankWidget`）
var card_slot_count: int = 6
## 本关固定卡组（`card` 表 id）；留空 = 按冒险解锁进度自动取前 N 张
var starting_cards: Array[StringName] = []
## 本关允许出现的僵尸（`zombie` 表 id，原版 `gZombieAllowedLevels` 的一行）；
## 留空 = 按 `starting_level <= 本关` 兜底（模组关卡不用抄这张表）
var allowed_zombies: Array[StringName] = []

## 流程宿主（由 `BattleTimelineRunner` 注入；事件方法靠它拿场景 / 面板 / 结算口）
var _host: Node = null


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


#region 卡槽（出战卡组）
## 本关已经解锁的植物数（原版 `LawnApp::GetSeedsAvailable()` 的口径）
##
## 原版从关卡号推：每大关 8 种，1-5 / 1-10 这两小关的奖励不是新植物；
## 1-1 只有豌豆射手（`GetAwardSeedForLevel(1) = 1`），1-2 再加向日葵。
## 非冒险模式（`adventure_level <= 0`）视为全部植物可用。
func get_unlocked_plant_count() -> int:
	var total := CardRegistry.get_data_count()
	if adventure_level <= 0:
		return total
	var level := maxi(adventure_level, 1)
	var area := floori(float(level - 1) / float(LEVELS_PER_AREA)) + 1
	var sub := (level - 1) % LEVELS_PER_AREA + 1
	var count := (area - 1) * 8 + sub
	if sub >= 10:
		count -= 2
	elif sub >= 5:
		count -= 1
	return clampi(count, 1, total)


## 本关的卡槽卡组：`starting_cards` 优先，否则取解锁进度前 [member card_slot_count] 张
##
## 没有选卡界面（见 `docs/模块/卡槽.md` 的裁剪），所以直接按解锁顺序填满卡槽；
## 关卡脚本要固定卡组就写 `starting_cards = [&"pvz:peashooter", ...]`。
func get_starting_cards(registries: ModRegistries) -> Array[CardDef]:
	var cards: Array[CardDef] = []
	if not starting_cards.is_empty():
		for card_id: StringName in starting_cards:
			var card := CardRegistry.find(registries, card_id)
			if card == null:
				Log.error("BattleLevel(%s)：卡组里的 %s 没有登记，已跳过"
					% [String(level_id), String(card_id)])
				continue
			cards.append(card)
		return cards
	return CardRegistry.get_available(registries, get_unlocked_plant_count(),
		clampi(card_slot_count, 1, 10))
#endregion


#region 出怪（本关允许的种类）
## 本关允许出哪些僵尸：`allowed_zombies` 优先（关卡脚本自己指定）；
## 没填时按「登记顺序 + `starting_level <= 本关` + 权重 > 0」兜底。
##
## 返回的是**注册顺序**（原版枚举顺序），出怪表的固定登场 / 最后一波补齐按它排。
## 权重 0 的类型（旗帜 / 伴舞 / 小鬼…）也可以留在列表里：随机抽取会跳过它们，
## 它们只由「旗帜波补旗子」「关卡固定出怪」这类显式规则放。
func get_allowed_zombies(registries: ModRegistries) -> Array[StringName]:
	var ids: Array[StringName] = []
	if not allowed_zombies.is_empty():
		for zombie_id: StringName in allowed_zombies:
			if ZombieRegistry.find(registries, zombie_id) == null:
				Log.error("BattleLevel(%s)：允许出怪列表里的 %s 没有登记，已跳过"
					% [String(level_id), String(zombie_id)])
				continue
			ids.append(zombie_id)
		return ids
	for zombie_id: StringName in ZombieRegistry.get_registered_ids(registries):
		var def := ZombieRegistry.find(registries, zombie_id)
		if def == null or def.starting_level <= 0 or def.pick_weight <= 0:
			continue
		if def.starting_level > maxi(adventure_level, 1):
			continue
		ids.append(zombie_id)
	return ids
#endregion


#region 关卡流程（run_flow + 一步一个事件）
## 本关流程 —— **顺序结构的协程**，由 `BattleTimelineRunner` 注入宿主后 await。
##
## 基类默认：展示僵尸 → 选卡 → 开战 → 结算。
## 关卡要加教程 / 演出 / 特殊判胜就**整个覆写**（Dream 的做法），不要往基类里加分支：
##
##   func run_flow(host: Node) -> void:
##       await show_zombie([ZombieIds.NORM])
##       await choose_card()
##       await wait_seconds(3.0)        ## 一关独有的演出
##       await start_battle()
##       await gain(level_complete_loot)
##
## 有续玩快照时跳过前置演出，直接从战斗段继续（续玩存的是波次状态，不是流程位置）。
func run_flow(host: Node) -> void:
	_host = host
	if _has_resume_snapshot():
		await start_battle()
		if _is_cancelled():
			return
		await gain(complete_loot)
		return
	await show_zombie()
	if _is_cancelled():
		return
	if can_choose_cards:
		await choose_card()
		if _is_cancelled():
			return
	await start_battle()
	if _is_cancelled():
		return
	await gain(complete_loot)


## 展示僵尸（原版开场预览；实体未落地时宿主只给一句提示）
func show_zombie(zombie_ids: Array[StringName] = []) -> void:
	var event := BattleEventShowZombie.new()
	event.zombie_ids = zombie_ids
	await _run_event(event, "展示僵尸")


## 选卡：等玩家点「开始战斗」；不能选卡的关卡由 `can_choose_cards` 整步跳过
func choose_card() -> void:
	await _run_event(BattleEventChooseCard.new(), "选卡")


## 开战：战斗段交给 `battle_flow` 表里的流程实现（阶段 / 波次 / 倒计时）
func start_battle() -> void:
	await _run_event(BattleEventStartBattle.new(), "开战")


## 结算：本关通关掉落 + 收尾（没有掉落系统时 `loot` 只记日志）
func gain(loot: String = "") -> void:
	var event := BattleEventGain.new()
	event.loot = loot
	await _run_event(event, "结算")


## 纯等待（关卡演出 / 教程用）
func wait_seconds(seconds: float = 1.0) -> void:
	var event := BattleEventWait.new()
	event.wait_time = seconds
	await _run_event(event, "等待 %s 秒" % str(seconds))


## 跑一个流程事件：填备注后 await 它的 run()
##
## 宿主没了就直接放弃这段流程：流程协程可能挂在某个等待上时玩家退出了关卡，
## 醒来后再访问宿主就是已释放对象。
func _run_event(event: BattleTimelineEvent, note: String) -> void:
	event.note = note
	if not event.is_enabled:
		return
	if _host == null or not is_instance_valid(_host):
		return
	await event.run(_host)


## 流程是否已被宿主取消（退出关卡 / 切场景）
func _is_cancelled() -> bool:
	if _host == null or not is_instance_valid(_host):
		return true
	if _host.has_method("is_flow_cancelled"):
		return bool(_host.is_flow_cancelled())
	return false


## 有没有这一关的续玩快照（不消费；真正的取用由开战事件做）
func _has_resume_snapshot() -> bool:
	if _host == null or not is_instance_valid(_host) or not _host.has_method("has_resume_snapshot"):
		return false
	return bool(_host.has_resume_snapshot())
#endregion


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
