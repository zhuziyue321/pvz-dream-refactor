class_name BattleEventShowZombie
extends BattleTimelineEvent
## 展示僵尸：原版开场把镜头拉到草坪右侧、让玩家先看一眼要面对的僵尸。
##
## 与 Dream `LevelTimelineEventShowZombie` 同序：先摆预览僵尸 → 停一会儿 →
## await 宿主把镜头右移到位；摄像机归位交给 `choose_card()` / `camera_back()`。
##
## [zombie_ids] 本关出怪表（原版 `show_zombie(refresh_types)` 的口径）

var zombie_ids: Array[StringName] = []
## 摆好僵尸后的停留秒数（Dream 为 1.0 秒）
var preview_seconds := 1.0


func run(host: Node) -> void:
	if not host.has_method("show_zombie_preview"):
		return
	host.show_zombie_preview(zombie_ids)
	await wait_seconds(host, preview_seconds)
	if host.has_method("move_camera_look_zombie"):
		await host.move_camera_look_zombie()
