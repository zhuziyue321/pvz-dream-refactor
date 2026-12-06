extends BattleLevel
## 冒险 1-3：前院·白天，8 波。
##
## 一关一个脚本：场景 / 波数 / 特殊标记都写在这里，改这一关的节奏只动本文件。
## 二周目的波数换算在 `BattleLevel.get_wave_count()`，不要在这里展开。
##
## 首周目地图：1-2 已经把中间三行铺完，本关**没有铺草动画**（原版
## `CutScene::StartLevelIntro()` 只给 1 / 2 / 4 关设 `mSodTime`），进关就是
## 未铺草皮底图 + 三行草皮（`mSodPosition = 1000` 的静态画面）。


func _init() -> void:
	adventure_level = 3
	display_name = "1-3"
	scene_id = BattleScenes.FRONT_DAY
	wave_count = 8
	## 本关允许出怪（原版 `gZombieAllowedLevels` 第 3 关一行；权重 0 的只由固定规则放）
	allowed_zombies = [&"pvz:normal", &"pvz:flag", &"pvz:cone"]
	## 首周目只有中间三行铺了草皮（与 1-2 同一张地图）
	playable_rows = [1, 2, 3]
	background_override = "res://pak/images/background1unsodded.jpg"
	## 三层都已铺好，没有 `reveal` 层（原版 `mSodPosition` 进关就是 1000）
	sod_layers = [
		{
			"texture": "res://assets/image/background/sod1row.png",
			"position": Vector2(19.0, 265.0),
		},
		{
			"texture": "res://assets/image/background/sod3row.png",
			"position": Vector2(15.0, 149.0),
		},
	]
	## 原版本关通关奖励是坚果墙种子包（掉落系统未接，`gain()` 只记日志）
	complete_loot = "wall_nut_seed_packet"


func run_flow(host: Node) -> void:
	_host = host
	if _has_resume_snapshot():
		await init_lawn_mover(true)
		if _is_cancelled():
			return
		await start_battle()
		if _is_cancelled():
			return
		await gain(complete_loot)
		return

	var zombie_list: Array[StringName] = [&"pvz:normal", &"pvz:cone"]
	await show_zombie(zombie_list)
	if _is_cancelled():
		return
	await choose_card()
	if _is_cancelled():
		return
	await init_lawn_mover()
	if _is_cancelled():
		return
	## 1-3 起首轮也播「准备…安放…植物」（原版只跳过 1-1 / 1-2 首轮）
	await ready_set_plant()
	if _is_cancelled():
		return
	await start_battle()
	if _is_cancelled():
		return
	await gain(complete_loot)
