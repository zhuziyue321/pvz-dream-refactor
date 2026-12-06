extends BattleLevel
## 冒险 3-8：后院·泳池，20 波。海豚骑士（`pvz:dolphin_rider`）首登场。
##
## 一关一个脚本：场景 / 波数 / 特殊标记都写在这里，改这一关的节奏只动本文件。
## 二周目的波数换算在 `BattleLevel.get_wave_count()`，不要在这里展开。
##
## 出怪表照原版 `gZombieAllowedLevels` 第 28 关：路障 + 海豚骑士。
## 海豚骑士只从水道行出（`ZombieWaves.POOL_ONLY_IDS`）：带海豚走进水里、骑过去，
## 遇到第一株植物就跃过去，落水后按普通水里走继续啃。见 `docs/模块/关卡3-6~3-9.md`。

func _init() -> void:
	adventure_level = 28
	display_name = "3-8"
	scene_id = BattleScenes.BACKYARD
	wave_count = 20
	## 本关允许出怪（原版 `gZombieAllowedLevels` 第 28 关一行；权重 0 的只由固定规则放）
	allowed_zombies = [&"pvz:normal", &"pvz:flag", &"pvz:cone", &"pvz:dolphin_rider"]


## 流程：预览僵尸 → 选卡 → 小推车 → 准备安放植物 → 开战 → 结算
## （本关没有专属演出；要加教程 / 演出 / 改节奏，就在这几步中间插）
func run_flow(host: Node) -> void:
	bind_host(host)
	await preview_zombie()
	await choose_card()
	await init_lawn_mover()
	await ready_set_plant()
	await start_battle()
	await gain()
