extends BattleLevel
## 迷你游戏「坚果保龄球2」（原版 `GAMEMODE_CHALLENGE_WALLNUT_BOWLING_2`，挑战表下标 32）
##
## 与迷你游戏 01 的差别全在 `Challenge.cpp` 的 `IsWallnutBowlingLevel()` 分支里：
##   · 30 波（原版 `mNumWaves = 30`，01 是 20）；
##   · 出怪表多两种：铁网门（`ZOMBIE_DOOR`）、舞王（`ZOMBIE_DANCER`）；
##   · 传送带卡池多一张**巨型坚果**（原版权重 坚果 85 / 爆炸 15 / 巨型 15）——
##     巨型坚果 2 倍体型 2 倍速，撞谁都是 1800 一次碾过去，而且不换行（见 `BowlingNut`）；
##   · 其余照旧：白天前院、首波 2 秒、点数 ×4、不掉天降阳光、没有铲子、旗帜波后 45 秒。
##
## 点击草坪不是种植：`BowlingMode.launch()` 会在点击的那一行放出一颗
## `BowlingNut`，沿行向右滚，撞到僵尸后向相邻行弹开（规则见 `docs/模块/坚果保龄球.md`）。


func _init() -> void:
	adventure_level = 0
	display_name = "坚果保龄球2"
	scene_id = BattleScenes.FRONT_DAY
	wave_count = 30
	first_wave_delay = 2.0
	can_choose_cards = false
	starting_sun = 0
	is_bowling = true
	## 出怪：原版 `mZombieAllowed` 直接全开，并且点数 ×4
	allowed_zombies = [
		&"pvz:normal",
		&"pvz:flag",
		&"pvz:cone",
		&"pvz:bucket",
		&"pvz:pole_vaulter",
		&"pvz:newspaper",
		&"pvz:screen_door",
		&"pvz:dancer",
	]
	zombie_points_multiplier = 4.0
	respect_zombie_first_wave = false
	flag_wave_gap = true
	## 传送带：坚果 85 / 爆炸 15 / 巨型 15（原版 TotWeight = 115）
	conveyor_mode = true
	conveyor_cards = [&"pvz:wall_nut_bowling", &"pvz:explode_o_nut", &"pvz:giant_wall_nut"]
	conveyor_weights = [
		{"card": &"pvz:wall_nut_bowling", "weight": 85},
		{"card": &"pvz:explode_o_nut", "weight": 15},
		{"card": &"pvz:giant_wall_nut", "weight": 15},
	]
	conveyor_initial_cards = [&"pvz:wall_nut_bowling"]
	starting_cards = [&"pvz:wall_nut_bowling"]
	## 没有天降阳光 / 铲子
	drop_sky_sun = false
	show_shovel = false
	## 非滚动过场：一进关镜头就停在草坪（原版 `camera_init_x = CAM_POS_ORI`，不先拍房子）
	camera_init_x = BattleCamera.CAM_POS_ORI


## 入场：与迷你游戏 01 同一条非滚动过场，只是出怪与卡池不同。
func run_flow(host: Node) -> void:
	bind_host(host)
	await setup_conveyor()
	if _is_flow_cancelled():
		return
	await show_seed_bank()
	if _is_flow_cancelled():
		return
	await init_lawn_mover()
	if _is_flow_cancelled():
		return
	await start_conveyor()
	if _is_flow_cancelled():
		return
	await start_battle()
	if _is_flow_cancelled():
		return
	await gain(complete_loot)


func _is_flow_cancelled() -> bool:
	return _host != null and _host.has_method(&"is_flow_cancelled") \
		and bool(_host.call(&"is_flow_cancelled"))
