class_name BattleEventGain
extends BattleTimelineEvent
## 结算：本关通关奖励 / 收尾（Dream `LevelScriptBase.gain()` 的同构物）。
##
## 本作还没有掉落系统，`loot`（本关通关掉落 id）只记日志；
## 接掉落时在这里生成道具、等玩家拾取，再把收尾交给宿主。
## 失败时整步空转：失败面板由宿主在战斗段结束后弹，流程不往「胜利收尾」走。

var loot: String = ""


func run(host: Node) -> void:
	if not host.has_method("is_level_failed") or not host.has_method("finish_level"):
		return
	if bool(host.is_level_failed()):
		return
	if not loot.is_empty():
		Log.info("战斗流程：本关通关掉落 %s（掉落系统尚未实现，先记一条）" % loot)
	host.finish_level()
