class_name BattleEventSodFlash
extends BattleTimelineEvent
## 教程「点草地种下种子」那一步的草皮闪烁（原版 `Board::DrawBackdrop()` 的
## `TUTORIAL_LEVEL_1_PLANT_PEASHOOTER` 分支：把 `IMAGE_SOD1ROW` 按
## `GetFlashingColor(mMainCounter, 75)` 再画一遍 → 整条草皮一明一暗地闪）。
##
## 只发指令，灰度由地图自己每帧算（`BattleMap.set_sod_flash()`）；
## 关掉这一步时草皮立刻恢复原色。原版只有 1-1 用得上（1-2 的教程是向日葵）。

## true = 开始闪，false = 停
var active: bool = true


func run(host: Node) -> void:
	if host != null and host.has_method("set_tutorial_sod_flash"):
		host.set_tutorial_sod_flash(active)
	await wait_seconds(host, 0.0)
