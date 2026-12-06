extends BattleLevel
## 冒险 4-8：后院·浓雾，10 波（原版第 38 关）。
##
## 雾仍从第 4 列起。
## 新僵尸：**跳跳僵尸**（`pvz:pogo`，原版第 38 关起允许）。0.8 秒一次弹跳，
## 普通植物直接跨过去；撞上高坚果崩断高跷、落地按普通僵尸继续走。
## 磁力菇吸走高跷的分支还没接（见 `docs/模块/迷雾僵尸.md` §5），本关靠高坚果挡。
##
## 上一关奖励的**磁力菇**从本关开始进卡池：能吸铁桶 / 橄榄球头盔 / 铁网门，
## 吸完 15 秒复位。
## 首通奖励是卷心菜投手种子包（`LootAwards` 按第 38 关算，不写 `complete_loot`）。

func _init() -> void:
	adventure_level = 38
	display_name = "4-8"
	scene_id = BattleScenes.FOG
	wave_count = 10
	## 本关允许出怪（原版 `gZombieAllowedLevels` 第 38 关一行；权重 0 的只由固定规则放）
	allowed_zombies = [&"pvz:normal", &"pvz:flag", &"pvz:cone", &"pvz:pogo"]


## 流程：预览僵尸 → 选卡 → 小推车 → 准备安放植物 → 开战 → 结算
func run_flow(host: Node) -> void:
	bind_host(host)
	await preview_zombie()
	await choose_card()
	await init_lawn_mover()
	await ready_set_plant()
	await start_battle()
	await gain()
