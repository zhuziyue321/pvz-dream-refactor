class_name BattleEventSetSeedBank
extends BattleTimelineEvent
## 设置卡槽：**不弹选卡界面**的关（原版首周目 1-1~1-7）按关卡卡组直接把卡槽填好，
## 并让卡槽条从屏幕上方落下。
##
## 原版这两件事分在两头：`Board::InitLevel()` 的「卡槽错误的关卡」分支按
## `GetNumSeedsInBank()`（= min(卡槽上限, 已解锁植物数)）依次填前 N 种植物；
## `CutScene::AnimateBoard()` 再把 `TimeSeedBankOnStart ~ End`（0.25 秒）整体后移到
## `aTimePrepareEnd` 那一拍（铺草皮 / 镜头归位之后）才落下。本作合成一步，
## 关卡脚本一行 `await set_seed_bank()` 就演完。
##
## 与 `BattleEventShowSeedBank` 的区别：那一步只让**已经填好的**卡槽落下
## （传送带 / 1-5 用），本步还会按 [member cards] / 关卡卡组重填卡槽内容。
##
## 能不能选卡不在这里判：首周目 1-1~1-7 的关卡脚本直接写 `await set_seed_bank()`，
## 1-8 及以后写 `await choose_card()` —— 一周目 / 二周目各有一份脚本，脚本里不写周目分支
## （见 `BattleLevel.uses_seed_chooser()`）。

const HOST_METHOD := &"set_seed_bank"

## 要放进卡槽的卡（`card` 表 id）；空 = 关卡 `starting_cards` / 解锁进度（`get_starting_cards()`）
var cards: Array[StringName] = []


func run(host: Node) -> void:
	if host == null:
		return
	## 宿主返回「卡槽滑到位还要多久」，流程在这里停一下再走下一步（原版小推车排在落位之后）
	var hold := 0.0
	if host.has_method(HOST_METHOD):
		var result: Variant = host.call(HOST_METHOD, cards)
		if result is float:
			hold = result
	else:
		Log.warn("设置卡槽：宿主没有 %s()，卡槽不会出现" % HOST_METHOD)
	await wait_seconds(host, hold)
