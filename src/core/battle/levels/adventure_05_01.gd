extends BattleLevel
## 冒险 5-1：屋顶·白天，10 波（原版第 41 关，**屋顶第一关**）。
##
## 屋顶是裸斜面：没有花盆什么都种不下。本关开局先沿第 1~4 列整列铺 20 个花盆
## （原版 `CutScene` 的 `plant_flower_pot_columns(4)`），通关奖励是花盆种子包，
## 之后玩家才能自己带盆上屋顶。斜坡的 y 由 `BattleMap.grid_to_pixel()` /
## `get_zombie_y()` 给，规则见 `docs/模块/战斗.md`。
##
## 新僵尸是**蹦极僵尸**（`pvz:bungee`，原版 `mStartingLevel = 41` /
## `mFirstAllowedWave = 10`）：只在最后一波进随机池，空降偷走一格最上面的植物，
## 行为见 `docs/模块/僵尸.md` §蹦极。
##
## 首周目开场戴夫讲 4 句（原版 `CRAZY_DAVE_901`~`904`，文本照 `../Dream` 的
## `data/dave/dialog/adventure_05_01_opening.tres`）。重打不再播。
## 首通奖励是花盆种子包（`LootAwards` 按第 41 关算，不写 `complete_loot`）。

## 首周目开场 4 句（原版 `CRAZY_DAVE_901`~`904`）
const DAVE_OPENING: Array = [
	{"text": "哇——！他们甚至在你的屋顶上找到条路！"},
	{"text": "真是些有恒心的僵尸。"},
	{"text": "考虑到你屋顶的角度，你会需要用到卷心菜投手的。"},
	{"text": "记住这点，你会平安无事的！"},
]
## 开局预铺几列花盆（从第 1 列起；屋顶 5 行）
const FLOWER_POT_COLUMNS := 4
const ROOF_ROWS := 5


func _init() -> void:
	adventure_level = 41
	display_name = "5-1"
	scene_id = BattleScenes.ROOF
	wave_count = 10
	## 本关允许出怪（原版 `gZombieAllowedLevels` 第 41 关一行）
	allowed_zombies = [&"pvz:normal", &"pvz:flag", &"pvz:cone", &"pvz:bungee"]


## 流程：铺花盆 → 戴夫开场（仅首周目）→ 预览僵尸 → 选卡 → 小推车 →
## 准备安放植物 → 开战 → 结算
##
## 花盆必须排在戴夫开口之前：屋顶没有盆就无处可种，玩家在台词期间就该看见种植位。
func run_flow(host: Node) -> void:
	bind_host(host)
	await system_plant(&"pvz:flower_pot", _flower_pot_cells())
	if not is_cleared():
		await dave_dialog(DAVE_OPENING)
	await preview_zombie([&"pvz:normal", &"pvz:cone"])
	await choose_card()
	await init_lawn_mover()
	await ready_set_plant()
	await start_battle()
	await gain()


## 第 1~4 列 × 5 行（`Vector2i(x = 列, y = 行)`，0 起算）
func _flower_pot_cells() -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for col in FLOWER_POT_COLUMNS:
		for lane in ROOF_ROWS:
			cells.append(Vector2i(col, lane))
	return cells
