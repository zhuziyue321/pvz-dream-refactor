class_name BattleEventStartStorm
extends BattleTimelineEvent
## 起本关的暴雨夜（原版 `Challenge::StartLevel()` 的暴雨夜分支：`PlayFoley(FOLEY_RAIN)`
## + `mChallengeState = FLASH_1 / counter = 400`）。
##
## 只有 4-10 调它。排在流程第一步：从过场开始整块草坪就是黑的，闪电随时会打。

const HOST_METHOD := &"start_storm_weather"


func run(host: Node) -> void:
	if host == null:
		return
	if host.has_method(HOST_METHOD):
		host.call(HOST_METHOD)
	else:
		Log.warn("暴雨夜：宿主没有 %s()，本关不会黑场" % HOST_METHOD)
	await wait_seconds(host, 0.0)
