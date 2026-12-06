class_name BattleEventDaveSell
extends BattleTimelineEvent
## 戴夫推销卡槽扩充：宿主摆出戴夫、报价、弹「是 / 否」框，买不买都接着念完。
##
## 只搬运一条参数（[member money_hint_level]）；报价 / 扣钱 / 扩容全在宿主
## `BattleScreen.play_dave_sell()` 里，条件由 `BattleLevel.can_sell_card_slot()` 先判。

## 钱不够时是否也要念「攒到 $750 我就卖你点实用的」——原版只有 2-2（第 12 关）这样
var money_hint_level := false


func run(host: Node) -> void:
	if host != null and host.has_method("play_dave_sell"):
		await host.play_dave_sell(money_hint_level)
