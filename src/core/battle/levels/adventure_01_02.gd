extends BattleLevel
## 冒险 1-2：前院·白天，6 波。
##
## 一关一个脚本：场景 / 波数 / 特殊标记都写在这里，改这一关的节奏只动本文件。
## 二周目的波数换算在 `BattleLevel.get_wave_count()`，不要在这里展开。
##
## 首周目流程（照 Dream `adventure_01_02.gd` + 原版 `CutScene`）：
## 展示僵尸 → 选卡 → 铺三行草皮 → 小推车入场 → 放开操作 → 向日葵教程 → 开战 → 结算。
## 教程整条写在 `_tutorial_flow()`（红线 7：一关专属机制留在关卡脚本）。

## 向日葵（本关教程主角；1-2 起解锁第二张卡）
const SUNFLOWER := &"pvz:sunflower"


func _init() -> void:
	adventure_level = 2
	display_name = "1-2"
	scene_id = BattleScenes.FRONT_DAY
	wave_count = 6
	## 本关允许出怪（原版 `gZombieAllowedLevels` 第 2 关一行；权重 0 的只由固定规则放）
	allowed_zombies = [&"pvz:normal", &"pvz:flag"]
	## 首周目只有中间三行铺了草皮（原版 1-2 在 1-1 的中间行上再铺两行）
	playable_rows = [1, 2, 3]
	background_override = "res://pak/images/background1unsodded.jpg"
	## 中间一行 1-1 已铺好（固定满宽），本关把三行草皮从左往右铺开
	##（原版 `DrawImageF(IMAGE_SOD1ROW, 239-220, 265)` + `IMAGE_SOD3ROW, 235-220, 149`）
	sod_layers = [
		{
			"texture": "res://assets/image/background/sod1row.png",
			"position": Vector2(19.0, 265.0),
		},
		{
			"texture": "res://assets/image/background/sod3row.png",
			"position": Vector2(15.0, 149.0),
			"reveal": true,
		},
	]
	## 原版 1-2 两卷草皮（上下各一）+ 对应泥点
	sod_rolls = [
		{"offset": Vector2(0.0, -102.0), "particle": Vector2(35.0, 246.0)},
		{"offset": Vector2(0.0, 111.0), "particle": Vector2(35.0, 459.0)},
	]
	## 原版本关通关奖励是樱桃炸弹种子包（掉落系统未接，`gain()` 只记日志）
	complete_loot = "cherry_bomb_seed_packet"


## 原版 1-2 首周目首波要等 50 秒（`ZOMBIE_COUNTDOWN * 2` = 5000 tick），二周目回到 18 秒。
func get_first_wave_delay(round_index: int = 1) -> float:
	if round_index == 1:
		return 50.0
	return super.get_first_wave_delay(round_index)


func run_flow(host: Node) -> void:
	_host = host
	if _has_resume_snapshot():
		## 续玩：草皮早就铺好了，直接铺满，不重播过场
		await roll_sod(true)
		await init_lawn_mover(true)
		if _is_cancelled():
			return
		await start_battle()
		if _is_cancelled():
			return
		await gain(complete_loot)
		return

	var zombie_list: Array[StringName] = [&"pvz:normal"]
	await show_zombie(zombie_list)
	if _is_cancelled():
		return
	## 选卡（`begin_choose_card()` 内部会把镜头归位）
	await choose_card()
	if _is_cancelled():
		return
	## 铺三行草皮：原版镜头归位与起卷同时刻，2 秒铺完再放推车 / 教程
	await roll_sod()
	if _is_cancelled():
		return
	await init_lawn_mover()
	if _is_cancelled():
		return
	## 从这一刻起能点卡 / 种植 / 收阳光，但还没出怪
	await allow_operation()
	if _is_cancelled():
		return

	## 首周目没有「准备…安放…植物」：原版对 `IsFirstTimeAdventureMode && aLevel <= 2`
	## 把 mReadySetPlantTime 置 0（1-1 / 1-2 首轮都不播红字），教学直接开始
	if not is_cleared():
		await _tutorial_flow()
	else:
		await ready_set_plant()
	if _is_cancelled():
		return

	await start_battle()
	if _is_cancelled():
		return
	await gain(complete_loot)


## 向日葵教程：顺序照搬原版 1-2（Dream `adventure_01_02.gd` 的 `_tutorial_flow`）
##
## 开局 50 阳光刚好种第一棵；再掉两颗阳光种第二棵，第三棵靠向日葵自己产
##（教学排开战之前，天降阳光还没启动，所以这里手动补两颗）。
func _tutorial_flow() -> void:
	## 箭头先指到向日葵的种子包上
	await arrow_card(SUNFLOWER)
	await hint("向日葵是非常重要的植物！")
	## 捡起种子包 / 已经种下去了，谁先到都算过（防止手快连点把教程卡死）
	await wait_take_card(SUNFLOWER)
	if _is_cancelled():
		return
	await hint("点击草地种下你的种子！")
	await wait_plant(1, SUNFLOWER)
	if _is_cancelled():
		return
	## 再种两棵，凑够三棵向日葵
	await arrow_card(SUNFLOWER)
	await hint("至少要种下三棵向日葵！")
	await spawn_sun(Vector2(300.0, 220.0), 25)
	await spawn_sun(Vector2(480.0, 300.0), 25)
	await wait_plant(2, SUNFLOWER)
	if _is_cancelled():
		return
	await hide_arrow()
	await hint("干得漂亮！")
	await wait_seconds(2.0)
	if _is_cancelled():
		return
	await hint("")
