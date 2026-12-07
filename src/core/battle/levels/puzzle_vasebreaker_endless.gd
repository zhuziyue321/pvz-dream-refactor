extends "res://src/core/battle/levels/scary_potter_level.gd"
## 益智「花瓶终结者(无限)」（原版 `GAMEMODE_SCARY_POTTER_ENDLESS`，挑战下标 44）
##
## 一轮一轮打，永远不判胜：每轮「罐空 + 无活僵尸」就记轮数、清场、再摆满一盘，
## 只有僵尸进屋（本关没有小推车）才结束。前十轮看着像普通关，第 10 轮起普通僵尸逐轮
## 换成巨人（`extra = ClampInt(stage / 10, 0, 8)`），第 3 轮起每盘多一只阳光罐。
##
## 轮数每轮落盘（原版 `PuzzleSaveStreak()`），卡片上显示「N轮」。


func configure() -> void:
	challenge_index = 44
	display_name = "花瓶终结者(无限)"
	is_pot_endless = true
