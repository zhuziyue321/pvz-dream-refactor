extends "res://src/core/battle/levels/scary_potter_level.gd"
## 益智「花瓶终结者」第 9 盘「破坏之王」（原版 `GAMEMODE_SCARY_POTTER_9`，挑战下标 43）
##
## 第 3~9 列 35 格摆满：双发 / 寒冰 / 豌豆 / 三线 / 倭瓜 / 土豆雷 / 坚果 / 路灯花，
## 外加 1 只阳光罐；僵尸是普通 / 铁桶 / 小丑 / **巨人**，其中一只巨人罐刷成僵尸脸提前示警。


func configure() -> void:
	challenge_index = 43
	stage_index = 8
	display_name = "破坏之王"
