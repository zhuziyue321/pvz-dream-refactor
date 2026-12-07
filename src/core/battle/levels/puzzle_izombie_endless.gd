extends "res://src/core/battle/levels/izombie_level.gd"
## 益智「我是僵尸(无限)」（原版 `GAMEMODE_PUZZLE_I_ZOMBIE_ENDLESS`，下标 54）
##
## 一轮一轮吃：每轮 5 颗脑子吃完就清场、记轮数、按 `get_izombie_layout(stage)` 换盘重摆；
## 永远不判胜，也没有颁奖。


func configure() -> void:
	challenge_index = 54
	display_name = "僵尸公敌(无限)"
	is_izombie_endless = true
