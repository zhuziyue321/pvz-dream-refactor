extends BattleLevel
## 冒险 5-4：屋顶·白天，30 波（二周目 40）。
##
## 屋顶第四关：开局预铺 4 列花盆，没有戴夫开场。
## 出怪是屋顶的硬仗：普 / 旗 / 路障 + 橄榄球 / 跳跳 / 梯子；跳跳与梯子都能越过
## 前排植物，梯子架好后还会给后面的僵尸开路，行为见 `docs/模块/僵尸.md` §梯子、
## §跳跳。波数比前两关多 10，二周目 40。
##
## 首通奖励是**洒水壶**（`LootAwards` 对第 44 关特判返回 `LootRegistry.WATERING_CAN`），
## 不是植物种子包，同样不写 `complete_loot`。

func _init() -> void:
	adventure_level = 44
	display_name = "5-4"
	scene_id = BattleScenes.ROOF
	wave_count = 30
	## 本关允许出怪（原版 `gZombieAllowedLevels` 第 44 关一行）
	allowed_zombies = [&"pvz:normal", &"pvz:flag", &"pvz:cone", &"pvz:football",
		&"pvz:pogo", &"pvz:ladder"]


## 流程：铺花盆 → 预览僵尸 → 选卡 → 小推车 → 准备安放植物 → 开战 → 结算
func run_flow(host: Node) -> void:
	bind_host(host)
	await plant_flower_pot_columns(4)
	await preview_zombie([&"pvz:normal", &"pvz:cone", &"pvz:football",
		&"pvz:pogo", &"pvz:ladder"])
	await choose_card()
	await init_lawn_mover()
	await ready_set_plant()
	await start_battle()
	await gain()
