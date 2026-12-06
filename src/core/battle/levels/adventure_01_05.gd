extends BattleLevel
## 冒险 1-5：前院·白天，**坚果保龄球**（原版 `IsWallnutBowlingLevel()` 的冒险分支 = 第 5 关）。
##
## 8 波、首波 2 秒、出怪点数 ×4、不选卡、不掉天降阳光；
## 传送带只出普通坚果 / 爆炸坚果（85 / 15），点草坪前三列沿该行发射一颗。
##
## 首周目还有一段完整开场演出（原版 `CutScene`）：
##   进关草坪上已经有 3 株豌豆 → 戴夫 7 句开场 → 铲子教学 → 戴夫 6 句「保龄球惊喜」
##   → 预览僵尸 → 开战。
## 关键时序：
##   · 教学期间传送带整条藏在屏幕上方，只单独画铲子（`allow_operation(false)`）；
##   · 戴夫说到「我们去玩保龄球！」时红线才出现（台词 `event`）；
##   · 开战那一拍卡槽落下、传送带与第一波同时启动。
## 重打（已通关）不播开场 / 教学，戴夫只从「我们去玩保龄球！」说起，红线一进关就有。
##
## 一关一个脚本：改这一关的节奏只动本文件；二周目的波数换算在
## `BattleLevel.get_wave_count()`，不要在这里展开。

## 铲子教学摆在草坪上的 3 株豌豆射手（原版预置，**进关就在**）。
##
## 原版 / Dream 的口径是 `plant_cell_pos = (行, 列)` 且**从 1 起算**：
## (2,6) / (3,8) / (4,7)（Dream `PlantCellManager.system_plant_one()` 用 `[x-1][y-1]` 取格）。
## 这里换成地图的 `Vector2i(x = 列, y = 行)`（0 起算），两项都要换位并各减 1：
## (行 2, 列 6) → `Vector2i(5, 1)`；(行 3, 列 8) → `Vector2i(7, 2)`；(行 4, 列 7) → `Vector2i(6, 3)`。
## 照抄数字会整组右下偏一格（2026-12-06 验收问题）。
const PEASHOOTER := &"pvz:peashooter"
const PEASHOOTER_CELLS: Array[Vector2i] = [
	Vector2i(5, 1),
	Vector2i(7, 2),
	Vector2i(6, 3),
]
## 首周目开场 7 句（原版 `[CRAZY_DAVE_2400]`~`2406`，控制词照抄原文）
const DAVE_OPENING: Array = [
	{"text": "你好，我的邻居！"},
	{"text": "我的名字叫疯狂的戴夫。"},
	{"text": "但你叫我疯狂的戴夫就行了。"},
	{"text": "听好，我有个惊喜要给你。"},
	{"text": "但是首先，你必须清理下你的草坪。"},
	{"text": "用你的铲子挖出那些植物！"},
	{"text": "开始挖吧！{MOUTH_SMALL_OH} {SCREAM}"},
]
## 铲光之后 6 句惊喜；第 2 句原版 `on_talk_event = show_bowling_stripe`
const DAVE_SURPRISE: Array = [
	{"text": "好的，干得不错，现在给你个惊喜……"},
	{"text": "我们去玩保龄球！{MOUTH_SMALL_SMILE}", "event": &"show_bowling_stripe"},
	{"text": "{SHOW_WALLNUT}嘿，拿好这个坚果！"},
	{"text": "为什么我要给你坚果？{MOUTH_SMALL_OH}"},
	{"text": "因为我疯了！！！！！{MOUTH_BIG_SMILE}"},
	{"text": "现在出发！快给我赢个冠军回来！！！{MOUTH_BIG_SMILE} {SCREAM}"},
]
## 重打：原版从「我们去玩保龄球！」说起（不重复「干得不错，给你个惊喜」）
const DAVE_SURPRISE_REPLAY: Array = [
	{"text": "我们去玩保龄球！{MOUTH_SMALL_SMILE}", "event": &"show_bowling_stripe"},
	{"text": "{SHOW_WALLNUT}嘿，拿好这个坚果！"},
	{"text": "为什么我要给你坚果？{MOUTH_SMALL_OH}"},
	{"text": "因为我疯了！！！！！{MOUTH_BIG_SMILE}"},
	{"text": "现在出发！快给我赢个冠军回来！！！{MOUTH_BIG_SMILE} {SCREAM}"},
]

## 教学台词（原版 `ADVICE_CLICK_SHOVEL` / `ADVICE_CLICK_PLANT` / `ADVICE_KEEP_DIGGING`）
const HINT_PICK_SHOVEL := "点击拾取铲子！"
const HINT_DIG_PLANT := "点击移除一颗植物！"
const HINT_KEEP_DIGGING := "一直挖吧，直到你的草坪上没有植物！"


func _init() -> void:
	adventure_level = 5
	display_name = "1-5"
	scene_id = BattleScenes.FRONT_DAY
	wave_count = 8
	## 原版坚果保龄球 `mZombieCountDown = 200` tick
	first_wave_delay = 2.0
	## 本关允许出怪（原版 `gZombieAllowedLevels` 第 5 关一行；旗帜只由旗帜波固定放）
	allowed_zombies = [&"pvz:normal", &"pvz:flag", &"pvz:cone"]
	## 保龄球：不选卡、没有阳光账户、点草坪发射而不是种植
	can_choose_cards = false
	starting_sun = 0
	is_bowling = true
	## 原版 `aZombiePoints *= 4`（`Board.cpp` 的 `IsWallnutBowlingLevel` 分支）
	zombie_points_multiplier = 4.0
	## 旗帜波之后 45 秒才来下一波（`ZOMBIE_COUNTDOWN_BEFORE_FLAG`）
	flag_wave_gap = true
	## 传送带：开局一张坚果，之后坚果 85% / 爆炸坚果 15%
	conveyor_mode = true
	conveyor_cards = [&"pvz:wall_nut_bowling", &"pvz:explode_o_nut"]
	conveyor_weights = [
		{"card": &"pvz:wall_nut_bowling", "weight": 85},
		{"card": &"pvz:explode_o_nut", "weight": 15},
	]
	conveyor_initial_cards = [&"pvz:wall_nut_bowling"]
	starting_cards = [&"pvz:wall_nut_bowling"]
	## 不掉天降阳光；铲子要画（首周目铲子教学就靠它）
	drop_sky_sun = false
	show_shovel = true
	## 保龄球关是非滚动过场：进关镜头直接停在草坪（不先拍房子，原版 `camera_init_x = CAM_POS_ORI`）
	camera_init_x = BattleCamera.CAM_POS_ORI
	## 首周目开场草坪上就站着 3 株豌豆射手（原版预置，铲子教学要玩家把它们挖光）；
	## 声明成「开局预置」不占流程一步：过场第一帧它们就在，戴夫 7 句是绕着这几株说的。
	## `first_time = true`：重打是保龄球正赛，草坪要空着，不能再摆
	initial_plants = [{
		"plant": PEASHOOTER,
		"cells": PEASHOOTER_CELLS,
		"first_time": true,
	}]
	## 首通奖励（土豆地雷种子包）不写 `complete_loot`：`LootAwards` 按第 5 关算，
	## 写死会变成第二份事实（见 `模块/战利品.md` §3）


func run_flow(host: Node) -> void:
	bind_host(host)
	## 镜头已由 `camera_init_x` 停在草坪，这里不再从房子滑回来
	## 进关就画铲子（原版 HUD 一进关就有这把铲子；卡槽仍藏着、板子仍锁着）
	await reveal_shovel()
	if _is_cancelled():
		return
	if not is_cleared():
		## 3 株豌豆射手已由 `initial_plants` 在流程起播前摆好，这里直接从戴夫开场白开始
		await dave_dialog(DAVE_OPENING)
		if _is_cancelled():
			return
		## 只开手、不放卡槽：教学期间传送带整条藏在上方，铲子单独画
		await allow_operation(false)
		if _is_cancelled():
			return
		await _shovel_tutorial()
		if _is_cancelled():
			return
		await dave_dialog(DAVE_SURPRISE)
		if _is_cancelled():
			return
		## 兜底：戴夫那句被跳过时也保证红线在（幂等）
		await bowling_stripe(true)
		if _is_cancelled():
			return
	else:
		## 重打：红线一进关就有，戴夫只从「我们去玩保龄球！」说起
		await bowling_stripe(true)
		if _is_cancelled():
			return
		await dave_dialog(DAVE_SURPRISE_REPLAY)
		if _is_cancelled():
			return
	## 本关**没有预览僵尸**：原版坚果保龄球走「非滚动过场」
	## （`CutScene::IsNonScrollingCutscene()`），戴夫离场那一拍把过场时钟直接跳到
	## `TimePanLeftEnd` —— 右移看僵尸、再左移归位这两段都不发生（镜头一直停在草坪）。
	## `PlaceStreetZombies()` 摆的预览群在屏幕右侧外，玩家从来看不到，所以这里也不摆。
	## 传送带三步自己排：装配（卡池 / 权重 / 开局坚果）→ 整条落下 → 小推车 → 皮带开转
	await setup_conveyor()
	if _is_cancelled():
		return
	await show_seed_bank()
	if _is_cancelled():
		return
	await init_lawn_mover()
	if _is_cancelled():
		return
	## 皮带与第一波同一拍起：`start_battle()` 会一直跑到分出胜负，所以滚动排在它前面
	await start_conveyor()
	if _is_cancelled():
		return
	await start_battle(wave_count, allowed_zombies, complete_loot)
	if _is_cancelled():
		return
	await gain()


## 铲子教学：拿铲子 → 铲一株 → 一直铲到草坪上没有植物（原版 `TUTORIAL_SHOVEL_*` 三步）
##
## 传送带在开战之前是停住的（`SeedBank.conveyor_paused`）且整条藏着，教学期间不会掉卡；
## 这一步只教「拿 / 铲」，不碰卡槽。
func _shovel_tutorial() -> void:
	await arrow_shovel()
	await hint(HINT_PICK_SHOVEL)
	await wait_take_shovel()
	if _is_cancelled():
		return
	## 拿起就收箭头（原版进 TUTORIAL_SHOVEL_DIG 时 `TutorialArrowRemove()`）
	await hide_arrow()
	await hint(HINT_DIG_PLANT)
	await wait_dig_plant(1)
	if _is_cancelled():
		return
	await hint(HINT_KEEP_DIGGING)
	await wait_dig_all()
	if _is_cancelled():
		return
	await hint("")
