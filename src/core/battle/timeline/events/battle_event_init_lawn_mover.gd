class_name BattleEventInitLawnMover
extends BattleTimelineEvent
## 初始化小推车（原版 1-1 开局从左侧把推车开进来）。
##
## 不阻塞流程：推车自己滚进来，流程接着走「准备…安放…植物」/ 教程（Dream 同口径）。
## 续玩快照把 [member instant] 置 true，车直接落位，不重播 1 秒入场。
##
## 宿主方法名是 `play_lawn_mower_intro`（`mower`，与 `LawnMower` / `BattleManager._create_mowers()`
## 同名）；这里曾误写成 `play_lawn_mover_intro` 静默跳过，导致车一直停在屏幕外、只在僵尸
## 进屋兜底时才冲出来。`has_method` 失配不再静默，打一条 warn 方便以后查。

## 宿主（`battle_screen.gd`）上的方法名
const HOST_METHOD := &"play_lawn_mower_intro"

var instant: bool = false


func run(host: Node) -> void:
	if host == null:
		return
	if host.has_method(HOST_METHOD):
		host.call(HOST_METHOD, instant)
	else:
		Log.warn("初始化小推车：宿主没有 %s()，车不会入场" % HOST_METHOD)
	await wait_seconds(host, 0.0)
