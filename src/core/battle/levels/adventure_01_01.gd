extends BattleLevel
## 冒险 1-1：前院·白天，4 波，全程只出普通僵尸。
##
## 原版这一关是教程关，整条流程都写在本文件里（一关专属机制留在关卡脚本，红线 7）：
## 展示僵尸 → 选卡 → 相机归位 → 铺草皮 → 小推车入场 → 放开操作 → 新手教程（首次通关）
## → 开战 → 结算。已通关过则不播教程，改播「准备…安放…植物」红字（Dream 同口径）。
##
## 首周目地图只有中间一行铺草皮（`background1unsodded.jpg` + `sod1row.jpg` 从左往右铺开，
## 原版 `Board::Draw()` 的 `mLevel == 1 && IsFirstTimeAdventureMode()` 分支），二周目给满 5 行。

const PEASHOOTER := &"pvz:peashooter"


func _init() -> void:
	adventure_level = 1
	display_name = "1-1"
	scene_id = BattleScenes.FRONT_DAY
	wave_count = 4
	## 本关允许出怪（原版 `gZombieAllowedLevels` 第 1 关一行；旗帜不参与随机）
	allowed_zombies = [&"pvz:normal", &"pvz:flag"]
	## 原版 1-1 开局阳光 150（Dream `adventure_01_01.gd` 的 start_sun）
	starting_sun = 150
	## 原版本关通关奖励是向日葵种子包（掉落系统未接，见 `docs/模块/战斗.md` 的裁剪）
	complete_loot = "sunflower_seed_packet"


func run_flow(host: Node) -> void:
	bind_host(host)
	var zombie_list: Array[StringName] = [&"pvz:normal"]
	var cleared := is_cleared()

	## 首周目地图：未铺草皮底图 + 只开中间一行 + 这一行从左往右铺开
	## （原版 `mLevel == 1 && IsFirstTimeAdventureMode()` 分支，`DrawImageF(IMAGE_SOD1ROW, 239-220, 265)`）。
	## 底图 jpg 外圈是黑底，草皮按 `sod1row_.png` 蒙版烘成 alpha 后放 assets（pak 只读）。
	## 二周目宿主整份忽略：满 5 行草皮、不换底图。
	await set_map_variant({
		"playable_rows": [2],
		"background": "res://pak/images/background1unsodded.jpg",
		"sod_layers": [{
			"texture": "res://assets/image/background/sod1row.png",
			"position": Vector2(19.0, 265.0),
			"reveal": true,
		}],
		## 原版 TimeRollSodStart=6000ms / End=8000ms，2 秒铺完
		"sod_seconds": 2.0,
	})
	if _is_cancelled():
		return

	## 镜头拉到草坪右侧，先看一眼本关要面对的僵尸
	await preview_zombie(zombie_list)
	if _is_cancelled():
		return
	## 选卡；当前工程卡槽按解锁进度自动填好，流程自动放行
	await choose_card()
	if _is_cancelled():
		return
	await camera_back()
	if _is_cancelled():
		return
	## 铺草皮：原版镜头归位（TimePanLeftEnd）与起卷（TimeRollSodStart）同时刻，
	## 2 秒铺完再让推车/教程继续（首周目只有中间一行）
	await roll_sod()
	if _is_cancelled():
		return
	## 小推车从屏幕外滚进来（不等到位，接着走教程）
	await init_lawn_mover()
	if _is_cancelled():
		return
	## 从这一刻起能点卡 / 种植 / 收阳光，但还没出怪
	await allow_operation()
	if _is_cancelled():
		return

	if not cleared:
		await _tutorial_flow()
	else:
		await ready_set_plant()
	if _is_cancelled():
		return

	await start_battle()
	if _is_cancelled():
		return
	## 掉本关奖励（`complete_loot` 只是显式覆盖；重打 / 二周目由宿主按原版规则改判）
	await gain(complete_loot)


## 新手教程：一句话一个 await，顺序照搬原版 1-1 的教学节奏
##（台词取自原版 `ADVICE_*` 条目，Dream `adventure_01_01.gd` 同款）
##
## 两处「闪烁」照 `Board::DrawBackdrop()` / `SeedPacket::Draw()`：
##   · 箭头指着种子包时那张卡按 `GetFlashingColor(mMainCounter, 75)` 刷灰度（箭头事件带起 / 带停）；
##   · 草皮闪 = 原版 `TUTORIAL_LEVEL_1_PLANT_PEASHOOTER` 状态：**拿起卡那一刻进、种下 / 放回出**。
##     所以这里只把这段状态「开 / 关」一次（`sod_flash(true/false)`），
##     真正判「手里是不是拿着教程这张卡」由宿主每帧判 —— 第一株、第二株、4 秒窗口里提前拿卡
##     都是同一个判据，不用在流程里一处一处补。
func _tutorial_flow() -> void:
	## 种草闪烁期从教程开头就开着（手里没卡时草皮不闪）
	await sod_flash(true)
	await arrow_card(PEASHOOTER)
	await hint("点击种子包，把它捡起来！")
	## 捡起种子包 / 已经种下去了，谁先到都算过（防止手快连点把教程卡死）
	await wait_take_card(PEASHOOTER)
	if _is_cancelled():
		return
	## 收箭头 = 停卡面闪烁；手上拿着卡，草皮这一段就开始闪
	await hide_arrow()
	await hint("点击草地种下你的种子！")
	await wait_plant(1, PEASHOOTER)
	if _is_cancelled():
		return
	await hint("干得漂亮！")
	await wait_seconds(4.0)
	if _is_cancelled():
		return
	## 掉一颗阳光，教玩家收（原版这颗太阳只弹提示条、没有箭头；这里自加一枚指过去，
	## 收走即撤，别让箭头一直悬在空处）
	await spawn_sun(Vector2(360.0, 210.0), 25)
	await arrow_sun()
	await hint("点击收集掉落的阳光！")
	await wait_collect_sun()
	if _is_cancelled():
		return
	await hide_arrow()
	## 再掉一颗，让玩家攒够种第二株豌豆射手
	await spawn_sun(Vector2(420.0, 210.0), 25)
	await hint("继续收集阳光！\n你需要他们来种下更多植物！")
	await wait_sun_enough(100)
	if _is_cancelled():
		return
	await hint("太好了！你已经收集到了足够\n进行下一次种植的阳光！")
	## 先让玩家自己动手 4 秒；没动手才补一句「点击豌豆射手」
	## （原版这时 `mTutorialTimer` 到点后重新 `TutorialArrowShow()`：箭头与卡面闪烁一起回来）
	if not await wait_plant_timeout(1, PEASHOOTER, 4.0):
		await arrow_card(PEASHOOTER)
		await hint("点击豌豆射手，再种一棵！")
		await wait_plant(1, PEASHOOTER)
	if _is_cancelled():
		return
	## 两株都种下 = 原版 `TUTORIAL_LEVEL_1_COMPLETED`：离开种草状态，草皮不再闪
	await sod_flash(false)
	await hint("别让僵尸靠近你的房子！")
	await wait_seconds(4.0)
	await hint("")
	await hide_arrow()
