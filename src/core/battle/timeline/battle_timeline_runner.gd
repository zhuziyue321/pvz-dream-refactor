class_name BattleTimelineRunner
extends RefCounted
## 关卡流程驱动器（Dream `LevelTimelineManager` 的同构物，见 `../Dream/src/managers/level_timeline_manager.gd`）。
##
## **流程写在关卡脚本里**：本类只做三件事 ——
##   1. 注入宿主后 `await level.run_flow(host)`；
##   2. 流程跑完兜底收尾（正常流程已在 `gain` 里结算，这里只保证「跑完一定有结果」）；
##   3. 重入保护：新一轮 `run()` 会让旧的那次在下一个 await 点自己退出。
##
## 关卡脚本不需要知道自己被谁驱动：`run_flow()` 只靠宿主提供的原子能力
## （造流程 / 面板 / 结算），事件脚本负责每一步的等待条件。

## 本次执行的代号：每跑一次自增，旧的那次醒来发现代号变了就直接退出
## （玩家连续重进 / 多轮切关时，上一轮流程可能还挂在某个 await 上）
var _run_id := 0


## 跑一遍关卡流程；调用方不必 await（与 Dream 的 `run_timeline()` 一样是后台协程）
func run(level: BattleLevel, host: Node) -> void:
	if level == null:
		Log.error("战斗流程：关卡定义为空，流程没有启动")
		return
	if host == null or not is_instance_valid(host):
		Log.error("战斗流程：宿主不可用，流程没有启动")
		return
	_run_id += 1
	var my_run := _run_id
	## 先注入宿主：关卡脚本自排流程时直接调单步方法（`preview_zombie()` 等），
	## 不用每关自己写 `_host = host`
	level.bind_host(host)
	await level.run_flow(host)
	if my_run != _run_id:
		return
	if not is_instance_valid(host):
		return
	## 玩家中途退出（切场景）：流程被取消，不结算、不弹面板
	if host.has_method("is_flow_cancelled") and bool(host.is_flow_cancelled()):
		return
	## 流程跑完 = 本关收尾（`gain` 事件已经结算过时，宿主内部幂等，不会弹两次）
	if host.has_method("finish_level"):
		host.finish_level()


## 终止当前这一轮流程（场景切换 / 放弃关卡时调用；旧协程醒来会自己退出）
func stop() -> void:
	_run_id += 1
