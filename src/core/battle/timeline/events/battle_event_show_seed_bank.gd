class_name BattleEventShowSeedBank
extends BattleTimelineEvent
## 卡槽 / 传送带整条从屏幕上方落下（原版 `CutScene::AnimateBoard()` 的
## `TimeSeedBankOnStart ~ TimeSeedBankOnEnd`：250 tick、`CURVE_EASE_IN_OUT`）。
##
## 选卡关不用写这一步：`choose_card()` 里卡槽与选卡面板同一拍进场（`begin_choose_card()`）。
## **传送带 / 预选卡关要自己排**：1-5 是铲子教学结束、小推车之前那一拍，
## 迷你保龄球是进关第一拍。
##
## 幂等：已经落过就不再动（`BattleHud.is_seed_bank_revealed()`）。

const HOST_METHOD := &"show_seed_bank"

func run(host: Node) -> void:
	if host == null:
		return
	## 宿主返回「滑到位还要多久」，流程在这里停一下再走下一步（原版小推车排在落位之后）
	var hold := 0.0
	if host.has_method(HOST_METHOD):
		var result: Variant = host.call(HOST_METHOD)
		if result is float:
			hold = result
	else:
		Log.warn("卡槽落下：宿主没有 %s()，卡槽不会出现" % HOST_METHOD)
	await wait_seconds(host, hold)
