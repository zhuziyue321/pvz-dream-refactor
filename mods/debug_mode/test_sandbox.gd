extends BattleLevel
## 调试模组的**测试沙盒**关卡：白天前院、一只僵尸也不自动出、选卡分两页挑东西
##
## 玩法（与正常关卡的差别只有这三条）：
##   1. 不出怪：`configure_flow()` 把波次整段关掉（`spawn_waves = false`），
##      草坪上一只僵尸都不会自己走过来 —— 想测什么植物就慢慢种；
##   2. 选卡翻页：第一页是**全部植物卡**（含没买的紫卡 / 模仿者，按登记顺序），
##      第二页是**全部僵尸卡**（`ZombieCardData.CARDS`，也就是我是僵尸那一套）；
##   3. 僵尸卡能直接放到草坪：选中僵尸卡点格子 = 在那一列召唤一只
##      （`can_place_zombie_cards`，落点口径与我是僵尸同一条 `-30px`，见
##      `battle_screen._place_zombie_card()`）—— 僵尸照常走 / 咬植物，不挂脑子。
##
## 不算进度：进关参数带 `custom_level = true`（见 `debug_mode/main.gd`），
## 不写冒险 / 挑战存档、赢了不掉战利品；退出用暂停菜单回主菜单。
##
## 注册：本文件不放在 `levels/` 下（那是 `custom_level` 模组的扫描目录），
## 由 `debug_mode/main.gd` 在 `on_load()` 里登记成 `debug_mode:test_sandbox`。

## 开局阳光：测试不想被费用卡住（原版阳光上限 9990）
const TEST_STARTING_SUN := 9990
## 卡槽格数：植物与僵尸混选，直接给到上限 10
const TEST_CARD_SLOTS := 10


func _init() -> void:
	adventure_level = 0
	display_name = "测试沙盒"
	scene_id = BattleScenes.FRONT_DAY
	flow_id = BattleFlows.ADVENTURE
	## 波数只为了过 `BattleLauncher.prepare()` 的校验：流程不发波，这个数不会真的出怪
	wave_count = 1
	starting_sun = TEST_STARTING_SUN
	card_slot_count = TEST_CARD_SLOTS
	can_choose_cards = true
	can_place_zombie_cards = true
	drop_sky_sun = true
	show_shovel = true


## 流程：选卡 → 小推车入场 → 「准备…安放…植物」→ 开打（之后一直停在战斗段）
##
## 没有 `preview_zombie()`（本关没有出怪表可展示）；`gain()` 会一直等胜利，
## 沙盒里本来就没有胜负，玩家从暂停菜单退出。
func run_flow(_host: Node) -> void:
	bind_host(_host)
	await choose_card()
	await init_lawn_mover()
	await ready_set_plant()
	await start_battle()
	await gain()


## 本关不出僵尸：把波次 / 旗帜波 / 最后一波大字一起关掉（罐子关 / 我是僵尸同一条口子）
func configure_flow(flow: BattleFlow, scene: BattleSceneSetting, round_index: int = 1,
		base_wave_override: int = -1) -> void:
	super.configure_flow(flow, scene, round_index, base_wave_override)
	if flow == null:
		return
	flow.spawn_waves = false
	flow.use_flag_waves = false
	flow.use_final_wave_banner = false
	flow.meter_flags_enabled = false


## 本关没有常规出怪：直接给空表
##
## 不能靠「空表 = 让基类兜底」——基类会把空表当成「按关卡号解锁」，反而出一堆普僵
## （见 `BattleLevel.get_allowed_zombies()`）；这里覆盖掉，一只也不发。
func get_allowed_zombies(_registries: ModRegistries) -> Array[StringName]:
	var none: Array[StringName] = []
	return none


## 选卡分页：第一页全部植物（含紫卡），第二页全部僵尸卡
##
## 不直接调 `super()`：基类第一页只给「已解锁植物 + 买过的紫卡」，沙盒要一次看全。
## 僵尸页按 `ZombieCardData.CARDS` 的顺序（= 我是僵尸的卡片顺序）。
func get_chooser_pages(registries: ModRegistries) -> Array[Dictionary]:
	var plants: Array[CardDef] = []
	for card_id: StringName in CardRegistry.get_ids(registries):
		var card := CardRegistry.find(registries, card_id)
		if card == null or card.is_zombie():
			continue
		## 保龄球专用的坚果卡只走传送带，不进选卡池（与 `CardRegistry.get_available()` 同口径）
		if card.bowling_only:
			continue
		plants.append(card)
	var zombies: Array[CardDef] = []
	for zombie_id: StringName in ZombieCardData.CARDS:
		var zombie_card := CardRegistry.find(registries, zombie_id)
		if zombie_card != null and zombie_card.is_zombie():
			zombies.append(zombie_card)
	var pages: Array[Dictionary] = []
	if not plants.is_empty():
		pages.append({"title": "植物", "cards": plants})
	if not zombies.is_empty():
		pages.append({"title": "僵尸", "cards": zombies})
	return pages
