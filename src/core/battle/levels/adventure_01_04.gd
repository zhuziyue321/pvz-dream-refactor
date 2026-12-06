extends BattleLevel
## 冒险 1-4：前院·白天，10 波。
##
## 一关一个脚本：场景 / 波数 / 特殊标记都写在这里，改这一关的节奏只动本文件。
## 二周目的波数换算在 `BattleLevel.get_wave_count()`，不要在这里展开。
##
## 首周目地图：1-2 / 1-3 已经铺好上三行，本关把**剩下两行**铺满 ——
## 原版先画固定的 `IMAGE_SOD3ROW`，再用正常底图 `IMAGE_BACKGROUND1`
## 从草坪左沿（源 x=232）往右揭开，2 秒铺完（`DrawImageF` 的 level == 4 分支）。


func _init() -> void:
	adventure_level = 4
	display_name = "1-4"
	scene_id = BattleScenes.FRONT_DAY
	wave_count = 10
	## 本关允许出怪（原版 `gZombieAllowedLevels` 第 4 关一行；权重 0 的只由固定规则放）
	allowed_zombies = [&"pvz:normal", &"pvz:flag", &"pvz:cone"]
	background_override = "res://pak/images/background1unsodded.jpg"
	## 上三行已铺好（固定层），最后两行用正常底图揭开（`src_x` = 底图草坪左沿）
	sod_layers = [
		{
			"texture": "res://assets/image/background/sod3row.png",
			"position": Vector2(15.0, 149.0),
		},
		{
			"texture": "res://pak/images/background1.jpg",
			"position": Vector2(12.0, 0.0),
			"reveal": true,
			"width": 773.0,
			"src_x": 232.0,
		},
	]
	## 原版 1-4 两卷草皮（最上 / 最下沿各一）+ 对应泥点
	sod_rolls = [
		{"offset": Vector2(-3.0, -198.0), "particle": Vector2(32.0, 150.0)},
		{"offset": Vector2(-3.0, 203.0), "particle": Vector2(32.0, 511.0)},
	]
	## 原版本关通关奖励是铲子（解锁判定在 `PlayerProfile.is_shovel_unlocked()`）
	complete_loot = "shovel"


func run_flow(host: Node) -> void:
	_host = host
	if _has_resume_snapshot():
		## 续玩：草皮已经铺满，直接落位
		await roll_sod(true)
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
	## 镜头归位之后铺满最后两行（原版 `TimePanLeftEnd == TimeRollSodStart`）
	await roll_sod()
	if _is_cancelled():
		return
	await init_lawn_mover()
	if _is_cancelled():
		return
	await ready_set_plant()
	if _is_cancelled():
		return
	await start_battle()
	if _is_cancelled():
		return
	await gain(complete_loot)
