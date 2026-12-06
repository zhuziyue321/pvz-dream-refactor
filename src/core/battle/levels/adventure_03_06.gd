extends BattleLevel
## 冒险 3-6：后院·泳池，20 波。冰车（`pvz:zomboni`）与雪橇车（`pvz:bobsled`）首登场。
##
## 一关一个脚本：场景 / 波数 / 特殊标记都写在这里，改这一关的节奏只动本文件。
## 二周目的波数换算在 `BattleLevel.get_wave_count()`，不要在这里展开。
##
## 冰车开过的地方会留下冰道（`BattleMap.lay_ice()`），雪橇车只能沿着冰道滑：
## 离开冰道每 tick 掉 6 点（600/秒），没冰就散架。两者 `first_wave` 都是 10，
## 所以本关的雪橇车天然跟在冰车后面出厂。机制细节与已知差异见
## `docs/模块/关卡3-6~3-9.md`。

func _init() -> void:
	adventure_level = 26
	display_name = "3-6"
	scene_id = BattleScenes.BACKYARD
	wave_count = 20
	## 本关允许出怪（原版 `gZombieAllowedLevels` 第 26 关一行；权重 0 的只由固定规则放）
	allowed_zombies = [&"pvz:normal", &"pvz:flag", &"pvz:cone", &"pvz:zomboni", &"pvz:bobsled"]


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
