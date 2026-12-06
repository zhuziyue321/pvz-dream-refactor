class_name BattleEventSetPlayableRows
extends BattleTimelineEvent
## 设定本关能种 / 能出怪的行（原版前四关逐关铺草皮：1-1 只中间一行）。
##
## 排在 `run_flow()` 的最前面（原版这层是进关静态画面），空表 = 全部行。
## 二周目起宿主整份忽略（`IsFirstTimeAdventureMode()` 只覆盖首周目前四关）。
## 种植校验 / 出怪选行 / 小推车都读这一份（`BattleMap.can_use_row()`），别再另写一张表。

## 能用的行号（0 起算）
var rows: Array[int] = []


func run(host: Node) -> void:
	if host != null and host.has_method("set_playable_rows"):
		host.set_playable_rows(rows)
	await wait_seconds(host, 0.0)
