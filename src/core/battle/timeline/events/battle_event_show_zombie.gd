class_name BattleEventShowZombie
extends BattleTimelineEvent
## 展示僵尸：原版开场把镜头拉到草坪右侧、让玩家先看一眼要面对的僵尸。
##
## 与 Dream `LevelTimelineEventShowZombie` 同序（摆预览僵尸 → 停 → 右移），停留时长照原版
## `../stabledecompile-master/Lawn/CutScene.cpp` 的过场时间轴：
##   · 过场 0 ~ `TimePanRightStart`(1500 tick) 停在房子前，1.5 秒后才起右移；
##   · 右移 2000 tick（`TimePanRightStart` → `TimePanRightEnd`）到右侧马路；
##   · 停到最后一步选卡 / 左移开始（选卡关 3500 → 4000 是 0.5 秒，见 [member hold_seconds]）。
## 摄像机归位交给 `choose_card()` / `camera_back()`。
##
## [zombie_ids] 本关出怪表（`BattleLevel.preview_zombie()` 传进来；原版 `show_zombie(refresh_types)` 同口径）

var zombie_ids: Array[StringName] = []
## 摆好僵尸后的停留秒数（原版过场 0 ~ `TimePanRightStart` = 1500 tick；Dream 写 1.0 秒）
var preview_seconds := 1.5
## 右移到位后的停留秒数：原版选卡关等到 `TimeSeedChoserSlideOnStart`(4000) = 0.5 秒，
## 不选卡的关直接等到左移开始 `TimePanLeftStart`(4500) = 1.0 秒（由宿主按 `can_choose_cards` 传）
var hold_seconds := 0.5


func run(host: Node) -> void:
	if not host.has_method("show_zombie_preview"):
		return
	host.show_zombie_preview(zombie_ids)
	await wait_seconds(host, preview_seconds)
	if host.has_method("move_camera_look_zombie"):
		await host.move_camera_look_zombie()
	await wait_seconds(host, hold_seconds)
