class_name LootDef
extends RefCounted
## 一种战利品（`loot` 注册表里的值）：关卡结束时掉在草坪上的那个奖励物。
##
## 数据形状逐项对齐原版 `CoinType` 里属于「关卡奖励」的那几支（`Coin::IsLevelAward()`）：
##   · [member award] 决定掉落物长什么样、点开后进哪一版颁奖屏（`AwardScreen::Draw()` 的分支）；
##   · [constant Kind.ITEM]：有现成贴图的奖励物（奖杯 / 铁铲 / 大图鉴 / 车钥匙 / 玉米卷 / 洒水壶 /
##     纸条 / 钱袋 / 银·金向日葵），落地后直接是这张贴图，不套礼盒；
##   · [constant Kind.SEED_PACKET]：种子包类（"拿到一株新植物"），落地后画卡面那张种子包，
##     点开后颁奖屏按 2 倍画整张卡（`AwardScreen::DrawAwardSeed()`）。
##
## 注册表里登记的只有数据，掉落物的生产在 `battle_screen._spawn_loot_drop()`：
## 本类不认识节点，也不认识 `BattleManager`。

## 战利品的形态
enum Kind {
	ITEM,			## 贴图类（奖杯 / 铁铲 / …）
	SEED_PACKET,	## 种子包类（对应一株植物）
}

## 原版 `CoinType` 的关卡奖励分支（`Coin::IsLevelAward()` 那十一支的语义子集）
enum Award {
	SEED_PACKET,		## `COIN_FINAL_SEED_PACKET`：新植物种子包
	TROPHY,				## `COIN_TROPHY`：奖杯（挑战/小游戏首通）
	SHOVEL,				## `COIN_SHOVEL`：铁铲（1-4）
	ALMANAC,			## `COIN_ALMANAC`：郊区年鉴（2-4）
	CAR_KEYS,			## `COIN_CARKEYS`：戴夫的车钥匙（3-4）
	TACO,				## `COIN_TACO`：戴夫的玉米卷（4-4）
	WATERING_CAN,		## `COIN_WATERING_CAN`：洒水壶（5-4）
	NOTE,				## `COIN_NOTE`：僵尸纸条（1-9 / 2-9 / 3-9 / 4-9 / 5-9）
	MONEY_BAG,			## `COIN_AWARD_MONEY_BAG`：钱袋（重玩 / 已通关的挑战）
	SILVER_SUNFLOWER,	## `COIN_AWARD_SILVER_SUNFLOWER`：银向日葵奖杯（5-10 首通）
	GOLD_SUNFLOWER,		## `COIN_AWARD_GOLD_SUNFLOWER`：金向日葵奖杯（第 48 座奖杯）
	CREDITS_NOTE,		## `AWARD_CREDITS_ZOMBIENOTE`：通关后那封「制作名单」纸条（不是掉落物）
	## 原版 `AwardScreen` 有但本项目还没接的分支：`AWARD_HELP_ZOMBIENOTE`（帮助纸条）、
	## `AWARD_ACHIEVEMENTONLY`（只放成就），等对应界面做出来再加。
}

## 带命名空间的 id（`pvz:trophy` / `pvz:sunflower_seed_packet`）
var id: StringName = &""
## 界面显示名（颁奖屏与日志用）
var display_name: String = ""
## 形态
var kind: Kind = Kind.ITEM
## 原版 `CoinType` 分支（决定颁奖屏画哪一版）
var award: Award = Award.TROPHY
## 贴图路径（`Kind.ITEM` 用；`res://` 绝对路径）
var texture_path: String = ""
## 贴图缩放（原版 `IMAGE_TROPHY_HI_RES` 这类 2 倍图按 0.5 画）
var texture_scale: float = 1.0
## 贴图取图区域（`Sunflower_trophy.png` 这种两帧横排图；空 = 整张）
var texture_region: Rect2 = Rect2()
## 种子包对应的植物 id（`Kind.SEED_PACKET` 用）
var plant_id: StringName = &""
## 点开时的音效（空串 = 不播）
var sound_path: String = ""
## 纸条编号（`Award.NOTE` 用）：1..4 = `ZombieNote1..4`，5 = 最终纸条
var note_index: int = 0
## 落地后头顶挂「拾取光效」（原版 `Coin::CoinGetsBouncyArrow()`）
var glow: bool = false
## 点开入账的金币（原版靠散出的金银币 / 钻石折钱：钱袋 25 / 奖杯 100 / 银向日葵 300 / 金向日葵 500）
var coins: int = 0


## 数据是否可用（登记前自检）
func is_valid() -> bool:
	if id == &"" or display_name.is_empty():
		return false
	if kind == Kind.SEED_PACKET:
		return plant_id != &""
	return texture_path != ""
