extends BattleLevel
## 冒险 4-1：后院·浓雾，10 波（原版第 31 关，**浓雾第一关**）。
##
## 场地仍是后院（6 行 / 第 3、4 行是水），叠一层逐格浓雾：本关雾从**第 6 列**起
## （原版 `Board::LeftFogColumn()` 第 31 关 = 6），右侧 3 列全被雾团盖住。浓雾场
## 按原版 `StageIsNight()` 算夜晚（`BattleScenes.FOG` 的 `is_day = false`）：天不掉阳光、
## 蘑菇不睡觉。雾的逐格推进 / 路灯花清洞 / 三叶草吹散见 `docs/模块/迷雾.md`。
##
## 本关没有新植物可用（路灯花是通关奖励），雾里只能靠眼力和火力硬顶；
## 新僵尸是**小丑僵尸**（`pvz:jack_in_the_box`，原版第 31 关起允许）。
##
## 首周目开场戴夫讲 3 句（原版 `CRAZY_DAVE_801`~`803`，文本照 `../Dream` 的
## `data/dave/dialog/adventure_04_01_opening.tres`）。重打不再播。
## 首通奖励是路灯花种子包（`LootAwards` 按第 31 关算，不写 `complete_loot`）。

## 首周目开场 3 句（原版 `CRAZY_DAVE_801`~`803`）
const DAVE_OPENING: Array = [
	{"text": "你知道，他们曾叫我“迷雾男”。"},
	{"text": "因为我曾停留在雾中并突然跳出来，吓呆了一大群人！"},
	{"text": "噢，那都是过去的事了。"},
]


func _init() -> void:
	adventure_level = 31
	display_name = "4-1"
	scene_id = BattleScenes.FOG
	wave_count = 10
	## 本关允许出怪（原版 `gZombieAllowedLevels` 第 31 关一行；权重 0 的只由固定规则放）
	allowed_zombies = [&"pvz:normal", &"pvz:flag", &"pvz:cone", &"pvz:jack_in_the_box"]


## 流程：戴夫开场（仅首周目）→ 预览僵尸 → 选卡 → 小推车 → 准备安放植物 → 开战 → 结算
func run_flow(host: Node) -> void:
	bind_host(host)
	## 戴夫在镜头还对着房子时讲完（与 2-1 / 3-1 同口径，排在镜头右移看僵尸之前）
	if not is_cleared():
		await dave_dialog(DAVE_OPENING)
	await preview_zombie()
	await choose_card()
	await init_lawn_mover()
	await ready_set_plant()
	await start_battle()
	await gain()
