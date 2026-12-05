class_name BattleEventShowZombie
extends BattleTimelineEvent
## 展示僵尸：原版开场把镜头拉到草坪右侧、让玩家先看一眼要面对的僵尸。
##
## 本作战斗实体（僵尸 / 出怪）尚未落地，这里只让宿主给一句提示并停一会儿：
## 表现层接上实体后改 `host.show_zombie_preview()` 即可，本事件与关卡流程不用动。
##
## [zombie_ids] 本关出怪表（原版 `show_zombie(refresh_types)` 的口径；留给实体接入后生成预览僵尸）

var zombie_ids: Array[StringName] = []
## 预览停留时长（秒）；Dream 由相机事件决定，这里给一个「不卡死」的默认值
var preview_seconds := 0.8


func run(host: Node) -> void:
	if not host.has_method("show_zombie_preview"):
		return
	host.show_zombie_preview(zombie_ids)
	await wait_seconds(host, preview_seconds)
