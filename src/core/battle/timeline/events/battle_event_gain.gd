class_name BattleEventGain
extends BattleTimelineEvent
## 结算：本关通关战利品 + 收尾（Dream `LevelScriptBase.gain()` 的同构物）。
##
## 顺序照原版 `Board::FadeOutLevel()` → `LawnApp::CheckForGameEnd()`：
##   1. 胜利后先把**本关战利品**掉在草坪上（`battle_screen.gain_level_loot()`）；
##   2. 等玩家点开、播完「开盒 → 浮出 → 飞向屏幕中央」那串动画；
##   3. 再交给宿主 `finish_level()` 结算（推进存档 / 弹结算面板）。
##
## 战利品名字是关卡脚本 `complete_loot` 给的那个（`trophy` / `sunflower_seed_packet` / …，
## 见 `LootRegistry`）；空串 = 掉默认奖杯。宿主自己判「重玩已通关的关只给奖杯」。
## 失败时整步空转：失败面板由宿主在战斗段结束后弹，流程不往「胜利收尾」走。

var loot: String = ""


func run(host: Node) -> void:
	if not host.has_method("is_level_failed") or not host.has_method("finish_level"):
		return
	if bool(host.is_level_failed()):
		return
	if host.has_method("gain_level_loot"):
		await host.gain_level_loot(loot)
		if not is_instance_valid(host) or not host.is_inside_tree():
			return
		if host.has_method("is_flow_cancelled") and bool(host.is_flow_cancelled()):
			return
	host.finish_level()
