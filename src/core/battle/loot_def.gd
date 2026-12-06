class_name LootDef
extends RefCounted
## 一种战利品（`loot` 注册表里的值）：关卡结束时掉在草坪上的那个奖励物。
##
## 两种形态（原版 `CoinType` 的关卡奖励那几支）：
##   · [constant Kind.ITEM]：有现成贴图的奖励物（奖杯 / 铁铲 / 大图鉴 / 车钥匙 / 玉米卷 / 洒水壶），
##     礼物盒打开后浮出这张贴图（`pak/images/trophy_hi_res.png` 这类）；
##   · [constant Kind.SEED_PACKET]：种子包类（"拿到一株新植物"），礼物盒打开后浮出植物的
##     idle 首帧（与卡面同一套 `PlantAnimator` + 卡面缩放表，见 `SeedPacketWidget`）。
##
## 注册表里登记的只有数据，掉落物的生产在 `battle_screen._spawn_loot_drop()`：
## 本类不认识节点，也不认识 `BattleManager`。

## 战利品的形态
enum Kind {
	ITEM,			## 贴图类（奖杯 / 铁铲 / …）
	SEED_PACKET,	## 种子包类（对应一株植物）
}

## 带命名空间的 id（`pvz:trophy` / `pvz:sunflower_seed_packet`）
var id: StringName = &""
## 界面显示名（结算面板与日志用）
var display_name: String = ""
## 形态
var kind: Kind = Kind.ITEM
## 贴图路径（`Kind.ITEM` 用；`res://` 绝对路径）
var texture_path: String = ""
## 贴图缩放（原版 `IMAGE_TROPHY_HI_RES` 这类 2 倍图按 0.5 画）
var texture_scale: float = 1.0
## 种子包对应的植物 id（`Kind.SEED_PACKET` 用）
var plant_id: StringName = &""
## 点开时的音效（空串 = 不播）
var sound_path: String = ""
## 点开时入账的金币（原版关卡奖励本身不给钱，默认 0；模组可配）
var coins: int = 0


## 数据是否可用（登记前自检）
func is_valid() -> bool:
	if id == &"" or display_name.is_empty():
		return false
	if kind == Kind.SEED_PACKET:
		return plant_id != &""
	return texture_path != ""
