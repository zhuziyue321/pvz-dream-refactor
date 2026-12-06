class_name BattleEventRevealShovel
extends BattleTimelineEvent
## 只把铲子单独画出来：卡槽栏继续藏在屏幕上方，玩家操作仍然锁着。
##
## 原版 1-5 一进关 HUD 上就有铲子（`Board::DrawShovel()` 跟着关卡等级走），
## 但过场里板子是锁的、卡槽也没落下；所以这里只动「独立显示」这一个开关。
## 关卡脚本用 `reveal_shovel()`；真正放玩家动手仍走 `allow_operation(false)`。


func run(host: Node) -> void:
	if host != null and host.has_method("reveal_shovel"):
		host.reveal_shovel()
	await wait_seconds(host, 0.0)
