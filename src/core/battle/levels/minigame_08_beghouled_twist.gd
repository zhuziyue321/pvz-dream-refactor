extends "res://src/core/battle/levels/beghouled_level.gd"
## 迷你游戏「僵尸迷阵·旋风」（原版 `GAMEMODE_CHALLENGE_BEGHOULED_TWIST`，挑战表下标 23 /
## 迷你游戏第 8 张；常称「宝石迷阵 转转看」）。
##
## 与第 4 张同一块盘面，区别只有输入：点 2x2 方块顺时针转一格而不是拖动交换。

func _init() -> void:
	_configure_beghouled(true)
