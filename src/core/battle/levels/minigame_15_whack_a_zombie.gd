extends BattleLevel
## 迷你游戏「打僵尸」（原版 `GAMEMODE_CHALLENGE_WHACK_A_ZOMBIE`，挑战表下标 29 = 迷你游戏第 15 张）
##
## 规则照 `../stabledecompile-master/Lawn/Challenge.cpp` 的 `WhackAZombieSpawning()`：
##   · 夜晚前院、12 波；首波 2 秒，之后固定每 20 秒一波（没有旗帜波、不会提前发波）；
##   · 固定 3 格卡槽：土豆地雷 / 咬咬碑 / 冰川菇，不弹选卡；
##   · 开局 9 座墓碑；每波前补到至少 5 座（少几座补几座，至少补 1 座）；
##   · 每波 20 秒里每隔 0.3~2 秒从墓碑里冒 1~3 只（普通 / 路障 / 铁桶，按阶段权重），
##     出土后走得比普通关快（原版 `mVelX = 0.5~1~3`）；
##   · 最后一波 20 只路障 / 铁桶齐出；锤子砸头直接死，砸到头盔只破头盔（900）。
##
## 空手点草坪 = 挥锤（`WhackAZombieDirector` + `HammerCursor`）；有手持卡时仍按普通种植走。
## 墓碑在 `battle_manager` 的通用夜晚墓碑模块里，本关只负责「怎么长、怎么放怪」。


func _init() -> void:
	adventure_level = 0
	display_name = "打僵尸"
	scene_id = BattleScenes.FRONT_NIGHT
	wave_count = 12
	first_wave_delay = 2.0
	is_whack_a_zombie = true
	## 最后一波自己排 20 只，不再走夜晚关「墓碑里再爬一轮」
	rise_zombies_from_graves = false
	## 原版 `GetNumSeedsInBank()` 在这一关是 3：固定卡组，不选卡
	can_choose_cards = false
	card_slot_count = 3
	starting_cards = [
		&"pvz:potato_mine",
		&"pvz:grave_buster",
		&"pvz:ice_shroom",
	]
	starting_sun = 50
	## 原版这一关没有天降阳光（夜晚），但有铲子
	drop_sky_sun = false
	show_shovel = true
	## 出怪表只是给「允许名单」用；真正的放怪由导演从墓碑里做
	allowed_zombies = [&"pvz:normal", &"pvz:cone", &"pvz:bucket"]
	respect_zombie_first_wave = false
	## 非滚动过场：一进关镜头就停在草坪
	camera_init_x = BattleCamera.CAM_POS_ORI
	## 开局 9 座墓碑（原版 `WhackAZombieInitialize()` → `WhackAZombiePlaceGraves(9)`）：
	## 第 4~9 列（0 起 3~8）随机立，这里按列分配，行由管理器随机挑
	grave_stones = [
		{"col": 3, "count": 2},
		{"col": 4, "count": 2},
		{"col": 5, "count": 1},
		{"col": 6, "count": 1},
		{"col": 7, "count": 1},
		{"col": 8, "count": 2},
	]


## 打僵尸的波次口径和普通关不同：固定 20 秒窗口、没有旗帜波、不提前发波
func configure_flow(flow: BattleFlow, scene: BattleSceneSetting, round_index: int = 1,
		base_wave_override: int = -1) -> void:
	super.configure_flow(flow, scene, round_index, base_wave_override)
	if flow == null:
		return
	flow.use_flag_waves = false
	flow.use_health_skip = false
	flow.wave_interval_seconds = 20.0
	flow.wave_interval_range_seconds = 0.0


## 入场：非滚动过场。墓碑先升起来 → 卡槽落下 → 小推车 → 开打 → 奖杯。
## 原版这一关不播「准备…安放…植物」（`CutScene` 没有这一段），也不选卡。
func run_flow(host: Node) -> void:
	bind_host(host)
	await spawn_graves()
	if _is_flow_cancelled():
		return
	await show_seed_bank()
	if _is_flow_cancelled():
		return
	await init_lawn_mover()
	if _is_flow_cancelled():
		return
	await start_battle()
	if _is_flow_cancelled():
		return
	await gain(complete_loot)


func _is_flow_cancelled() -> bool:
	return _host != null and _host.has_method(&"is_flow_cancelled") \
		and bool(_host.call(&"is_flow_cancelled"))
