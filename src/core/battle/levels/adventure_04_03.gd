extends BattleLevel
## 冒险 4-3：后院·浓雾，10 波（原版第 33 关）。
##
## 雾仍从第 5 列起。本关开始出**气球僵尸**（`pvz:balloon`，原版第 33 关起允许）：
## 飞行段只吃 `DAMAGES_FLYING`（仙人掌高姿态的尖刺 / 三叶草 / 爆炸），豌豆直接穿过去；
## 打爆 20 点飞行血后落地变普通僵尸。上一关奖励的仙人掌从本关开始进卡池。
##
## 首通奖励是三叶草种子包（`LootAwards` 按第 33 关算，不写 `complete_loot`）。

func _init() -> void:
	adventure_level = 33
	display_name = "4-3"
	scene_id = BattleScenes.FOG
	wave_count = 10
	## 本关允许出怪（原版 `gZombieAllowedLevels` 第 33 关一行；权重 0 的只由固定规则放）
	allowed_zombies = [&"pvz:normal", &"pvz:flag", &"pvz:cone", &"pvz:balloon"]


## 流程：预览僵尸 → 选卡 → 小推车 → 准备安放植物 → 开战 → 结算
func run_flow(host: Node) -> void:
	bind_host(host)
	await preview_zombie()
	await choose_card()
	await init_lawn_mover()
	await ready_set_plant()
	await start_battle()
	await gain()
