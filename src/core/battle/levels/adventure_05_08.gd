extends BattleLevel
## 冒险 5-8：屋顶·白天，20 波（二周目 30）。
##
## 屋顶第八关：开局预铺 4 列花盆，没有戴夫开场。
## 本关第一次出**巨人僵尸**（`pvz:gargantuar`，原版 `mStartingLevel = 48`）：
## 不啃植物，走到植物前整格砸掉；半血后会把手里的**小鬼**扔到前面。
## 小鬼 `pvz:imp` 权重 0，只由巨人投掷，不参与随机出怪。
## 行为见 `docs/模块/僵尸.md` §巨人 / 红眼 / 小鬼。
##
## 首通奖励是西瓜投手种子包（`LootAwards` 按第 48 关算，index 39），不写 `complete_loot`。

func _init() -> void:
	adventure_level = 48
	display_name = "5-8"
	scene_id = BattleScenes.ROOF
	wave_count = 20
	## 本关允许出怪（原版 `gZombieAllowedLevels` 第 48 关一行；小鬼权重 0，只由巨人投出）
	allowed_zombies = [&"pvz:normal", &"pvz:flag", &"pvz:cone", &"pvz:gargantuar", &"pvz:imp"]


## 流程：铺花盆 → 预览僵尸 → 选卡 → 小推车 → 准备安放植物 → 开战 → 结算
func run_flow(host: Node) -> void:
	bind_host(host)
	await plant_flower_pot_columns(4)
	await preview_zombie([&"pvz:normal", &"pvz:cone", &"pvz:gargantuar"])
	await choose_card()
	await init_lawn_mover()
	await ready_set_plant()
	await start_battle()
	await gain()
