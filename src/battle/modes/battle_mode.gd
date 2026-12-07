class_name BattleMode
extends Node
## 「只有某些关 / 某个模式才成立」的机制的公共底座。
##
## 判断标准（与 `docs/规范.md`「一关专属机制留在关卡脚本」同一条）：
## 一段代码只有某一关或某个模式会走到、改它要先把那关读懂 —— 它就该住在自己的目录里，
## 而不是躺在 `battle_screen` / `battle_manager` / `plant` / `zombie` 这些通用文件里长分支。
##
## 分工：
##   · 宿主（`BattleScreen` 或 `BattleManager`）只负责**建节点** + 把管理器 / 关卡交给它；
##   · 模式自己跑自己的流程（开打、等条件、清场、判胜），自己建自己的表现件；
##   · 关卡脚本要调的东西，宿主留一行转发（那是「宿主 API」，不是模式实现）。
##
## 共用件集中在这里：中止判定、等帧 / 等秒、提示条、戴夫台词、流程起停。
## 各模式不要各写一份 `while ... await process_frame` 的样板。

## 战斗管理器（实体 / 地图 / 卡槽 / 出怪都从这里拿）
var manager: BattleManager = null
## 本关定义（模式开关与配置都在它身上，模式自己读 `level.xxx`）
var level: BattleLevel = null
## 宿主节点：`BattleScreen`（少数由管理器自建的模式没有宿主，见 `get_flow()`）
var host: Node = null


## 装配：子类在 `setup()` 里调一次（宿主 / 管理器为空时打日志并返回 false）
func setup_mode(battle_manager: BattleManager, level_def: BattleLevel, host_node: Node = null) -> bool:
	if battle_manager == null:
		Log.error("%s：管理器为空，模式不可用" % name)
		return false
	manager = battle_manager
	level = level_def
	host = host_node
	return true


#region 共用查询
## 本场流程：有宿主问宿主，没有就用管理器自己那份
func get_flow() -> BattleFlow:
	if host != null and is_instance_valid(host) and host.has_method("get_battle_flow"):
		return host.get_battle_flow()
	return manager.flow if manager != null else null


## 流程是不是还停在 IDLE（进关动画演完、还没开打）
func flow_is_idle() -> bool:
	var flow := get_flow()
	return flow != null and flow.phase == BattleFlow.Phase.IDLE


## 流程是不是正在打
func flow_is_running() -> bool:
	var flow := get_flow()
	return flow != null and flow.is_running()


## 流程是不是已经判负
func flow_is_lost() -> bool:
	var flow := get_flow()
	return flow != null and flow.phase == BattleFlow.Phase.LOSE


## 本场是否该收手（离场 / 已判胜负 / 节点被释放）
func is_battle_over() -> bool:
	if not is_instance_valid(self):
		return true
	if host != null and is_instance_valid(host) and host.has_method("is_battle_over"):
		return host.is_battle_over()
	return manager == null or not is_instance_valid(manager) \
		or (manager.flow != null and manager.flow.phase == BattleFlow.Phase.LOSE)


func battlefield() -> Node:
	return manager.get_battlefield() if manager != null else null


func rows() -> int:
	return manager.get_row_count() if manager != null else 0
#endregion


#region 共用动作
## 等一会儿；`process_always = false`：暂停菜单打开时这段流程跟着停
func wait(seconds: float) -> void:
	if seconds <= 0.0:
		return
	await get_tree().create_timer(seconds, false).timeout


## 逐帧轮询条件，超时返回 false（条件本身用 Callable，别在每种模式里各写一遍循环）
func wait_until(condition: Callable, timeout_seconds: float = 0.0) -> bool:
	var left := timeout_seconds
	while not bool(condition.call()):
		if is_battle_over():
			return false
		await get_tree().process_frame
		if timeout_seconds > 0.0:
			left -= get_process_delta_time()
			if left <= 0.0:
				return bool(condition.call())
	return true


## 轮询到条件成立（没有超时，靠 `is_battle_over()` 兜底退出）
func wait_frames_until(condition: Callable) -> bool:
	return await wait_until(condition, 0.0)


## 教程提示条（原版 `MESSAGE_STYLE_HINT_FAST` 那一条）
func hint(text: String) -> void:
	if host != null and is_instance_valid(host) and host.has_method("show_tutorial_hint_fast"):
		host.show_tutorial_hint_fast(text)


## 戴夫台词（`process_always = false`，暂停时跟着停）
func dave(lines: Array) -> void:
	if host != null and is_instance_valid(host) and host.has_method("play_dave_dialog"):
		await host.play_dave_dialog(lines)


## 还没开打就先开打（解谜 / 无尽模式自己起流程）
func start_flow_if_idle() -> void:
	if flow_is_idle():
		get_flow().start_battle()


func finish_flow() -> void:
	var flow := get_flow()
	if flow != null:
		flow.finish_battle()
#endregion
