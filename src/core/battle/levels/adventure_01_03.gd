extends BattleLevel
## 冒险 1-3：前院·白天，8 波。
##
## 一关一个脚本：场景 / 波数 / 特殊标记都写在这里，改这一关的节奏只动本文件。
## 二周目的波数换算在 `BattleLevel.get_wave_count()`，不要在这里展开。
##
## 首周目地图：1-2 已经把中间三行铺完，本关**没有铺草动画**（原版
## `CutScene::StartLevelIntro()` 只给 1 / 2 / 4 关设 `mSodTime`），进关就是
## 未铺草皮底图 + 三行草皮（`mSodPosition = 1000` 的静态画面）。
##
## 本关没有任何特殊演出（无教程 / 无铺草 / 无戴夫）：流程只多一步「套地图变体」，
## 套完直接交给基类的 `run_common_flow()`（预览僵尸 → 选卡 → 小推车 → 准备安放植物 →
## 开战 → 结算）—— 这一关的流程整条仍只有一份事实。


func _init() -> void:
	adventure_level = 3
	display_name = "1-3"
	scene_id = BattleScenes.FRONT_DAY
	wave_count = 8
	## 本关允许出怪（原版 `gZombieAllowedLevels` 第 3 关一行；权重 0 的只由固定规则放）
	allowed_zombies = [&"pvz:normal", &"pvz:flag", &"pvz:cone"]
	## 原版本关通关奖励是坚果墙种子包（掉落系统未接，`gain()` 只记日志）
	complete_loot = "wall_nut_seed_packet"


## 首周目地图（原版 `mLevel == 3`）：未铺草皮底图 + 中间三行可种，
## 三层草皮进关就是满宽（`mSodTime = 0`）—— 没有 `reveal` 层，所以流程里不用 `roll_sod()`。
func run_flow(host: Node) -> void:
	bind_host(host)
	await set_map_variant({
		"playable_rows": [1, 2, 3],
		"background": "res://pak/images/background1unsodded.jpg",
		"sod_layers": [
			{
				"texture": "res://assets/image/background/sod1row.png",
				"position": Vector2(19.0, 265.0),
			},
			{
				"texture": "res://assets/image/background/sod3row.png",
				"position": Vector2(15.0, 149.0),
			},
		],
	})
	if _is_cancelled():
		return
	await run_common_flow(host)
