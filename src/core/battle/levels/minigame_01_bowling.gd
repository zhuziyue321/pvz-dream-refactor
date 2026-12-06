extends BattleLevel
## 迷你游戏「坚果保龄球」（原版 `GAMEMODE_CHALLENGE_WALLNUT_BOWLING`，挑战表第 1 关）
##
## 规则照 `../stabledecompile-master/Lawn/Challenge.cpp` 的 `IsWallnutBowlingLevel` 分支：
##   · 白天前院、20 波、首波 2 秒、出怪点数 ×4；
##   · 不选卡、不播「准备…安放…植物」、镜头直接归位；
##   · 传送带卡槽：开局一张坚果，之后每 4 秒左右补一张（坚果 85% / 爆炸坚果 15%，上限 10 张）；
##   · 没有阳光掉落，也没有铲子；
##   · 允许的僵尸：普通 / 路障 / 铁桶 / 撑杆跳 / 读报（旗帜僵尸由旗帜波固定放）；
##   · 旗帜波之后 45 秒才来下一波（原版 `ZOMBIE_COUNTDOWN_BEFORE_FLAG`）。
##
## 点击草坪不是种植：`BattleManager.launch_bowling()` 会在点击的那一行放出一颗
## `BowlingNut`，沿行向右滚，撞到僵尸后向相邻行弹开（规则见 `docs/模块/坚果保龄球.md`）。


func _init() -> void:
	adventure_level = 0
	display_name = "坚果保龄球"
	scene_id = BattleScenes.FRONT_DAY
	wave_count = 20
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
	]
	zombie_points_multiplier = 4.0
	respect_zombie_first_wave = false
	flag_wave_gap = true
	## 传送带
	conveyor_mode = true
	conveyor_cards = [&"pvz:wall_nut_bowling", &"pvz:explode_o_nut"]
	conveyor_weights = [
		{"card": &"pvz:wall_nut_bowling", "weight": 85},
		{"card": &"pvz:explode_o_nut", "weight": 15},
	]
	conveyor_initial_cards = [&"pvz:wall_nut_bowling"]
	starting_cards = [&"pvz:wall_nut_bowling"]
	## 没有天降阳光 / 铲子
	drop_sky_sun = false
	show_shovel = false
	## 非滚动过场：一进关镜头就停在草坪（原版 `camera_init_x = CAM_POS_ORI`，不先拍房子）
	camera_init_x = BattleCamera.CAM_POS_ORI


## 入场：原版把这一关算作「非滚动过场」，镜头不右移看僵尸，直接开打。
## 传送带三步自己排：装配 → 整条落下 → 小推车 → 皮带开转 → 开战 → 奖杯。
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
