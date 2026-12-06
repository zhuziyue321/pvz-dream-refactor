class_name BattleEventSpawnGraves
extends BattleTimelineEvent
## 立夜晚关的墓碑（原版 `CutScene` 的 `aTimeGraveStoneStart`：`mBoard->mEnableGraveStones = true`
## + `AddGraveStoneParticles()`）。
##
## 只负责「让墓碑开始从土里升起来」，**不等它们立完**：原版这一刻卡槽落下、小推车入场、
## 「准备…安放…植物」都在同一条时间轴上并行推进，墓碑在 1 秒里自己升到位。
##
## [member graves] 直接沿用关卡字段（`BattleLevel.grave_stones`），事件不复制一份配置。

## 本关的墓碑配置（每项 `{col, count}`）
var graves: Array[Dictionary] = []

## 宿主（`battle_screen.gd`）上的方法名
const HOST_METHOD := &"spawn_graves"


func run(host: Node) -> void:
	if host == null or graves.is_empty():
		await wait_seconds(host, 0.0)
		return
	if host.has_method(HOST_METHOD):
		host.call(HOST_METHOD, graves)
	else:
		Log.warn("设置墓碑：宿主没有 %s()，墓碑不会出现" % HOST_METHOD)
	await wait_seconds(host, 0.0)
