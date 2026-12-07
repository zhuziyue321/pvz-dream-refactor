class_name BattleEventPotBattle
extends BattleTimelineEvent
## 砸罐子：摆罐 / 打完整关（原版 `Challenge::ScaryPotterPopulate()` + `PuzzlePhaseComplete()`）
##
## 两种用法：
##   · [member spawn_index] >= 0：只摆第 N 批罐子（进关就摆第一批，戴夫开场时看得见）；
##   · 否则：开打 → 一批批等到「罐空 + 无活僵尸」→ 批间清场 / 戴夫台词 / 摆下一批
##     → 最后一批清完判胜（原版 `PuzzleNextStageClear()` 与 2700 / 2800 两段台词的时序）。
##
## 罐子内容 / 列数 / 提示罐都在 [member batches] 里，台词在 [member dialogs] 里
## （第 i 项 = 第 i 批清完后、第 i+1 批摆出前的那段）。
##
## 本关不走波次：`BattleLevel.configure_flow()` 已经把 `flow.spawn_waves` 关掉，
## 这里只负责 `start_battle()` / `finish_battle()` 两个拍子。

## >= 0：只摆这一批（不开始战斗）
var spawn_index := -1
## 每批配置（见 `ScaryPotDirector`）
var batches: Array = []
## 批间戴夫台词（每项 = `dave_dialog()` 的台词数组）
var dialogs: Array = []
## 无尽砸罐子：一轮清完不判胜，清场后按 `BattleLevel.get_pot_stage()` 再摆下一轮
var endless := false


func run(host: Node) -> void:
	if host == null:
		return
	if spawn_index >= 0:
		if host.has_method(&"spawn_pot_batch"):
			host.spawn_pot_batch(spawn_index, batches)
		else:
			Log.warn("砸罐子：宿主没有 spawn_pot_batch()，罐子摆不出来")
		return
	if not host.has_method(&"run_pot_battle"):
		Log.warn("砸罐子：宿主没有 run_pot_battle()，整关跳过")
		return
	await host.run_pot_battle(batches, dialogs, endless)
