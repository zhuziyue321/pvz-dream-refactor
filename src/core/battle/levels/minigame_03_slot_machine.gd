extends BattleLevel
## 迷你游戏「拉霸」（原版 `GAMEMODE_CHALLENGE_SLOT_MACHINE`，挑战表下标 17 / 迷你游戏第 3 张）：
## 卡槽那三格变成三根老虎机卷轴，花 **25 阳光**拉一次杆；三面配上的东西照原版掉在草坪上
## （可用种子包 / 25 阳光 / 钻石），攒到 **2000 阳光**掉奖杯过关。
##
## 规则照 `../stabledecompile-master`：
##   · 场景 = 白天前院（`Board.cpp:1095` 的 `GAMEMODE_CHALLENGE_SLOT_MACHINE` 分支给
##     `BACKGROUND_1_DAY`），5 行 9 列；
##   · 波次：挑战模式落默认 `mNumWaves = 40`、首波 18 秒；白名单 = 普通 / 旗帜 / 路障 / 铁桶
##     （`Challenge.cpp:2960` 的默认分支给普通 / 路障 / 铁桶，旗帜由旗帜波固定放）；
##   · 原版 `IsContinuousChallenge()`：最后一波发完**继续发**（波号涨、每 10 波一面旗），
##     永远不会因为波次打完而结束 —— 本作由流程的 `repeat_last_wave` 接住；
##   · 三张固定卡：向日葵 / 豌豆射手 / 雪花豌豆（`Board::InitLevel()` 里 `SEED_SUNFLOWER`
##     + `SEED_PEASHOOTER` + `SEED_SNOWPEA`），**不能直接种**，也不画价格（`CanPickUp()` 恒 false）；
##   · 拉杆的 25 阳光 / 2000 阳光奖杯线 / 档位权重全在 `SlotMachineMode` 里。
##
## 与原版的差异：
##   · 原版到 2000 阳光先 `SpawnLevelAward(4, 2)` 掉奖杯，僵尸继续走、捡起奖杯才结束；
##     本作把「奖杯可以掉了」这一刻接进 `has_custom_victory` 的轮询，流程当帧判胜后由
##     `gain` 统一掉战利品，省掉「奖杯躺在场上继续打」的那段。
##   · 原版拉杆点击框在卡槽右沿之外（`handleRect.x = seedBank.x + 473`），本作照画，
##     用 HUD 上的透明按钮吃掉这一下点击（否则会落到草坪上）。

## 本关固定三张卡（原版卡槽 0~2）
const SLOT_CARDS: Array[StringName] = [&"pvz:sunflower", &"pvz:peashooter", &"pvz:snow_pea"]
## 本关几面旗（原版默认 40 波 = 4 面旗；无限循环，旗只是节奏标记）
const FLAG_COUNT := 4
## 每面旗几波
const WAVES_PER_FLAG := 10


func _init() -> void:
	adventure_level = 0
	display_name = "拉霸"
	scene_id = BattleScenes.FRONT_DAY
	wave_count = FLAG_COUNT * WAVES_PER_FLAG
	## 原版挑战模式点数倍率 1
	zombie_points_multiplier = 1.0
	## 固定卡组、不弹选卡界面
	can_choose_cards = false
	starting_cards = SLOT_CARDS.duplicate()
	card_slot_count = SLOT_CARDS.size()
	starting_sun = 50
	## 天空照常掉阳光（攒钱全靠它 + 卷轴的阳光奖励）
	drop_sky_sun = true
	## 拉霸关没有铲子（三张卡也不能种，铲子无从谈起）
	show_shovel = false
	## 首波不按「僵尸先露个脸」那套锁，18 秒准时开
	respect_zombie_first_wave = false
	## 白名单照原版落默认三种 + 旗帜
	allowed_zombies = [
		&"pvz:normal",
		&"pvz:flag",
		&"pvz:cone",
		&"pvz:bucket",
	]
	is_slot_machine = true
	## 不写 `complete_loot`：迷你游戏按挑战表掉奖杯 / 钱袋（`battle_screen._pick_level_loot()`）


## 流程：预览僵尸 → 挂拉霸（机身 / 卷轴 / 拉杆）→ 小推车 → 准备安放 → 开战
##
## 拉霸不需要选卡（`can_choose_cards = false`，`choose_card()` 会原样跳过）。
func run_flow(host: Node) -> void:
	bind_host(host)
	await preview_zombie()
	await choose_card()
	## 不选卡的关：卡槽条要自己落下来（原版过场 `TimeSeedBankOnStart`），拉霸机身就画在这条上
	await show_seed_bank()
	await init_lawn_mover()
	await ready_set_plant()
	fast_hint("拉下拉杆，试试手气！")
	begin_slot_machine()
	await start_battle()
	await gain()


## 把「拉霸模式」交给宿主建出来（宿主只认这一个入口，见 `battle_screen._create_slot_system()`）
func begin_slot_machine() -> void:
	if _host != null and is_instance_valid(_host) and _host.has_method("setup_slot_machine"):
		_host.setup_slot_machine()
	else:
		Log.error("拉霸：宿主没有 setup_slot_machine()，机身不会出现")


## 本关用「拉霸奖杯」替代「最后一波清完就赢」
func has_custom_victory() -> bool:
	return true


## 卷轴停稳、阳光到 2000 那一刻由 `SlotMachineMode` 置真
func is_custom_victory_met() -> bool:
	return slot_award_ready


## 进度条改画「已收集阳光 / 2000」（原版 `mProgressMeterWidth` 拉霸分支）
func get_progress_ratio_override() -> float:
	if _host == null or not is_instance_valid(_host) or not _host.has_method("get_seed_bank"):
		return 0.0
	var bank: SeedBank = _host.get_seed_bank()
	if bank == null:
		return 0.0
	return clampf(float(bank.get_available_sun()) / float(maxi(slot_win_sun, 1)), 0.0, 1.0)


## 原版 `ProgressMeterHasFlags()`：连续挑战不画旗帜
func progress_meter_shows_flags() -> bool:
	return false
