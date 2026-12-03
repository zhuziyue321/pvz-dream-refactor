extends Control
## 主菜单占位：加载界面完成后的落点
##
## Dream 的 `start_menu` 依赖用户系统 / 存档 / 选关页，尚未移植；
## 这里先只确认「加载完成 → 进入下一场景」这条链路。

@onready var _status: Label = $Status


func _ready() -> void:
	Log.info("主菜单（占位）：已从加载界面进入本场景")
	_status.text = "主菜单（待移植）\n\n加载界面已完成"
