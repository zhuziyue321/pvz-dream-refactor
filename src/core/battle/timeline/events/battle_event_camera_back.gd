class_name BattleEventCameraBack
extends BattleTimelineEvent
## 相机从「展示僵尸」的预览位回到草坪原位。
##
## 宿主负责收掉预览僵尸并等镜头移动完成；选卡结束时也会走同一条归位路径，
## 所以 1-1 流程里叠在选卡之后的这次调用通常直接返回，不会白等一轮。


func run(host: Node) -> void:
	if host != null and host.has_method("play_camera_back"):
		await host.play_camera_back()
	else:
		await wait_seconds(host, 0.0)
