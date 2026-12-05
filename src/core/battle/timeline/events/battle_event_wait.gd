class_name BattleEventWait
extends BattleTimelineEvent
## 纯等待 seconds 秒（关卡演出 / 节奏用）。
##
## 与 Dream `LevelScriptBase.wait()` 对应：关卡脚本里 `await wait_seconds(2.0)` 就停两秒。

var wait_time := 1.0


func run(host: Node) -> void:
	await wait_seconds(host, wait_time)
