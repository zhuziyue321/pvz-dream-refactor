class_name BattleEventSetMapVariant
extends BattleTimelineEvent
## 套用关卡级地图变体（原版 `Board::Draw()` 的 unsodded 分支）：
## 未铺草皮底图 + 本周目能种的行 + 草皮层（固定 / 揭示）。
##
## 原版这层是进关静态画面，本作把它做成流程的**第一步**（`bind-host` 之后、`preview_zombie()`
## 之前），一关的地形就只写在关卡脚本的 `run_flow()` 里，`_init()` 只剩节奏参数。
##
## 变体字典每项都可省：
##   · `playable_rows: Array[int]` —— 能种 / 出怪的行，空 = 全部行；
##   · `background: String` —— 未铺草皮底图（`res://pak/images/background1unsodded.jpg`）；
##   · `sod_layers: Array[Dictionary]` —— 草皮层 `{texture, position, reveal, width, src_x}`；
##   · `sod_rolls: Array[Dictionary]` —— 铺草卷 + 泥点 `{offset, particle}`，空 = 1-1 单卷口径；
##   · `sod_seconds: float` —— 铺满秒数，缺省 2 秒（原版 6000~8000ms）。
##
## 二周目起宿主整份忽略（原版 `IsFirstTimeAdventureMode()` 只覆盖首周目前四关）。
## 草皮层只搭不起播：有 `reveal = true` 的层还要在流程里调 `roll_sod()`。

## 地图变体（口径见类注释）
var variant: Dictionary = {}


func run(host: Node) -> void:
	if host != null and host.has_method("apply_map_variant"):
		host.apply_map_variant(variant)
	await wait_seconds(host, 0.0)
