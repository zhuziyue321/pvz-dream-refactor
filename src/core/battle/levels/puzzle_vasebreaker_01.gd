extends "res://src/core/battle/levels/scary_potter_level.gd"
## 益智「花瓶终结者」第 1 盘（原版 `GAMEMODE_SCARY_POTTER_1`，挑战表下标 35）
##
## 第 5~9 列摆满 25 只罐子：15 株植物（豌豆 / 寒冰 / 倭瓜）对 10 只僵尸（普通 / 铁桶 / 小丑），
## 2 只绿叶提示罐。把全部罐子砸开、清光僵尸就算过。


func configure() -> void:
	challenge_index = 35
	stage_index = 0
	display_name = "花瓶终结者"
