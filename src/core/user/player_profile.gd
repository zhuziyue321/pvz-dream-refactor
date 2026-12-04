class_name PlayerProfile
extends RefCounted
## 一个用户档（原版 `PlayerInfo` 的精简版）
##
## 分工：本类只持有「一个用户」的数据与派生判断；用户列表、当前用户、落盘
## 全部归 `UserManager`。这样以后加关卡记录 / 商品 / 花圃时只动这里。
##
## 当前只保留主菜单和后续存档会用到的基础字段。`from_dict()` 按可选字段读取，
## 老档缺少新字段时走默认值，所以后续加字段不需要写迁移。

## 原版 `PlayerInfo::AddCoins` 的上限
const MAX_COINS := 99999
## 冒险模式总关数（5-10 = 50）
const MAX_LEVEL := 50
## 一个大关 10 小关
const LEVELS_PER_AREA := 10
## 主菜单图鉴 / 商店 / 花园入口的解锁关口（原版 LawnApp::CanShowAlmanac / CanShowStore / CanShowZenGarden）：
## `level` 是「下一关序号」，所以 >=15 表示已通关 2-4、>=25 表示已通关 3-4、>=45 表示已通关 5-4。
const ALMANAC_UNLOCK_LEVEL := 15
const SHOP_UNLOCK_LEVEL := 25
const GARDEN_UNLOCK_LEVEL := 45

var id := 0
var name := ""
## 下一关序号（1 = 1-1，50 = 5-10；通关 5-10 后回到 1 并累加周目）
var level := 1
var coins := 0
## 已通关冒险模式周目数
var finished_adventure := 0
## 三个模式的解锁标记：原版由关卡里的「礼物」掉落设置，不是只看 level
var has_unlocked_minigames := false
var has_unlocked_puzzle_mode := false
var has_unlocked_survival_mode := false


## 序列化成用户档的 JSON 对象（字段名就是落盘字段名）
func to_dict() -> Dictionary:
	return {
		"id": id,
		"name": name,
		"level": level,
		"coins": coins,
		"finished_adventure": finished_adventure,
		"has_unlocked_minigames": has_unlocked_minigames,
		"has_unlocked_puzzle_mode": has_unlocked_puzzle_mode,
		"has_unlocked_survival_mode": has_unlocked_survival_mode,
	}


## 从 JSON 对象还原；缺字段 / 类型不对时一律回默认值
static func from_dict(data: Dictionary) -> PlayerProfile:
	var profile := PlayerProfile.new()
	profile.id = maxi(int(data.get("id", 0)), 0)
	profile.name = str(data.get("name", ""))
	profile.level = clampi(int(data.get("level", 1)), 1, MAX_LEVEL)
	profile.coins = clampi(int(data.get("coins", 0)), 0, MAX_COINS)
	profile.finished_adventure = maxi(int(data.get("finished_adventure", 0)), 0)
	profile.has_unlocked_minigames = bool(data.get("has_unlocked_minigames", false))
	profile.has_unlocked_puzzle_mode = bool(data.get("has_unlocked_puzzle_mode", false))
	profile.has_unlocked_survival_mode = bool(data.get("has_unlocked_survival_mode", false))
	return profile


## 加金币（原版 `AddCoins`：夹在 0~99999）
func add_coins(amount: int) -> void:
	coins = clampi(coins + amount, 0, MAX_COINS)


#region 主菜单需要的派生状态
## 是否已经开打冒险模式：原版 `mShowStartButton = mLevel >= 2`（通关过 1-1）
func is_adventure_started() -> bool:
	return finished_adventure > 0 or level >= 2


## 当前该打的冒险关卡在木牌上的大关号（1-1 -> 1，5-10 -> 5）
func get_adventure_stage() -> int:
	return floori(float(level - 1) / float(LEVELS_PER_AREA)) + 1


## 当前该打的冒险关卡在木牌上的小关号（1-1 -> 1，5-10 -> 10）
func get_adventure_sub_level() -> int:
	return (level - 1) % LEVELS_PER_AREA + 1


## 通关冒险模式后三个模式全开（原版 `GameSelector::SyncProfile` 的 `HasFinishedAdventure()` 分支）
func is_minigames_unlocked() -> bool:
	return finished_adventure > 0 or has_unlocked_minigames


func is_puzzle_mode_unlocked() -> bool:
	return finished_adventure > 0 or has_unlocked_puzzle_mode


func is_survival_mode_unlocked() -> bool:
	return finished_adventure > 0 or has_unlocked_survival_mode


func is_almanac_unlocked() -> bool:
	return finished_adventure > 0 or level >= ALMANAC_UNLOCK_LEVEL


func is_shop_unlocked() -> bool:
	return finished_adventure > 0 or level >= SHOP_UNLOCK_LEVEL


func is_garden_unlocked() -> bool:
	return finished_adventure > 0 or level >= GARDEN_UNLOCK_LEVEL
#endregion
