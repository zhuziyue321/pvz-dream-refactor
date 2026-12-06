extends BattleLevel
## 冒险 5-7：屋顶·白天，30 波（二周目 40）。
##
## 屋顶第七关：开局预铺 4 列花盆，没有戴夫开场。
## 出怪把梯子与投石车混在一起：梯子给后面的僵尸开路，投石车隔着一排植物砸后排；
## 蹦极也会从天上下来偷植物（本关允许蹦极，行为见 `docs/模块/僵尸.md` §蹦极、§梯子、§投石车）。
## 波数比 5-6 多 10，二周目 40。
##
## 首通奖励是金盏花种子包（`LootAwards` 按第 47 关算，index 38），不写 `complete_loot`。

func _init() -> void:
	adventure_level = 47
	display_name = "5-7"
	scene_id = BattleScenes.ROOF
	wave_count = 30
	## 本关允许出怪（原版 `gZombieAllowedLevels` 第 47 关一行）
	allowed_zombies = [&"pvz:normal", &"pvz:flag", &"pvz:cone", &"pvz:bungee",
		&"pvz:ladder", &"pvz:catapult"]


## 流程：铺花盆 → 预览僵尸 → 选卡 → 小推车 → 准备安放植物 → 开战 → 结算
func run_flow(host: Node) -> void:
	bind_host(host)
	await plant_flower_pot_columns(4)
	await preview_zombie([&"pvz:normal", &"pvz:cone", &"pvz:ladder", &"pvz:catapult"])
	await choose_card()
	await init_lawn_mover()
	await ready_set_plant()
	await start_battle()
	await gain()
