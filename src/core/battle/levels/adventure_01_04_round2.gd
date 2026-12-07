extends BattleLevel
## 冒险 1-4（二周目）：前院·白天，10 波（二周目换成 20 波）。
##
## 和首周目那份的区别：不掀最后两行草皮（满 5 行直接开打，没有 `roll_sod()`），
## 不设卡槽改弹选卡；奖励交给 `LootAwards` 判钱袋（不写 `complete_loot`）。

func _init() -> void:
	adventure_level = 4
	display_name = "1-4"
	scene_id = BattleScenes.FRONT_DAY
	wave_count = 10
	## 本关允许出怪（原版 `gZombieAllowedLevels` 第 4 关一行；权重 0 的只由固定规则放）
	allowed_zombies = [&"pvz:normal", &"pvz:flag", &"pvz:cone"]


## 流程：预览僵尸 → 选卡 → 小推车 → 准备安放植物 → 开战 → 结算
func run_flow(host: Node) -> void:
	bind_host(host)
	var zombie_list: Array[StringName] = [&"pvz:normal", &"pvz:cone"]
	await preview_zombie(zombie_list)
	await choose_card()
	await init_lawn_mover()
	await ready_set_plant()
	await start_battle()
	await gain()
