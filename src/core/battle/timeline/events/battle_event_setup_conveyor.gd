class_name BattleEventSetupConveyor
extends BattleTimelineEvent
## 装配 / 重配传送带卡槽（原版 `mSeedBank` 的传送带分支：卡池 + 权重 + 开局已有的卡）。
##
## 三个参数留空 = 用关卡 `_init()` 里配的 `conveyor_cards` / `conveyor_weights` /
## `conveyor_initial_cards`；想在同一关的不同周目 / 不同波段换卡池，就在流程里显式传。
## 装配完传送带仍是**停着**的（`SeedBank.conveyor_paused = true`），要走得再 `start_conveyor()`。

const HOST_METHOD := &"setup_conveyor"

## 卡池（`card` 表 id）；空 = 关卡字段
var cards: Array[StringName] = []
## 抽卡权重（每项 `{card: StringName, weight: int}`）；空 = 关卡字段
var weights: Array[Dictionary] = []
## 开局已有的卡；空 = 关卡字段
var initial_cards: Array[StringName] = []
## 开转后第一张卡的间隔（秒）；-1 = 关卡字段（`conveyor_initial_delay`）
var initial_delay: float = -1.0


func run(host: Node) -> void:
	if host == null:
		return
	if host.has_method(HOST_METHOD):
		host.call(HOST_METHOD, cards, weights, initial_cards, initial_delay)
	else:
		Log.warn("装配传送带：宿主没有 %s()，这一步被跳过" % HOST_METHOD)
	await wait_seconds(host, 0.0)
