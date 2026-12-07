extends "res://src/core/battle/levels/beghouled_level.gd"
## 迷你游戏「僵尸迷阵」（原版 `GAMEMODE_CHALLENGE_BEGHOULED`，挑战表下标 19 /
## 迷你游戏第 4 张；常称「宝石迷阵」）。
##
## 规则全在 `src/battle/beghouled/beghouled_mode.gd`（与第 8 张旋风版共用），
## 这里只把原版 `Challenge::InitLevel()` 的关卡属性摆好、排一遍入场流程。

func _init() -> void:
	_configure_beghouled(false)
