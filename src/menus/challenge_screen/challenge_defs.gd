extends RefCounted
class_name ChallengeDefs
## 选关界面（原版 `ChallengeScreen`）的关卡表
##
## 数据来源：`../stabledecompile-master/Lawn/Widget/ChallengeScreen.cpp` 的 `gChallengeDefs`；
## 关卡名取官方中文版 `LawnStrings.txt`（`../Dream/data/strings/lawn_strings.txt`）。
## 表里只保留主菜单能进的三页（迷你游戏 / 解谜 / 生存）；原版的 Limbo（极限）页要靠作弊键
## 才显示，和「没有 Debug 快捷键」的裁剪一起不做。
##
## 字段口径（与 C++ 同名）：
##   page    页号，取 `ChallengePage` 枚举的原值（SURVIVAL=0 / CHALLENGE=2 / PUZZLE=4）
##   row     行（0 起）
##   col     列（0 起，每行 5 个）
##   icon    缩略图在素材图集里的单元号（生存页查 `Survival_Thumbnails`，其余查 `Challenge_Thumbnails`）
##   name    关卡名（原版是 `[XXX]` 本地化键，这里直接写中文）
##   endless 无尽关（原版 `IsSurvivalEndless / IsEndlessScaryPotter / IsEndlessIZombie`）：
##           永远不算「通关」（`HasBeatenChallenge` 对它返回 false），卡片上只显示最高记录
##   blank   空位（没有卡）：生存页第三行只有「泳池(无限)」，另外四格是空位 ——
##           不建卡、不进解锁 / 奖杯 / 记录判定（下标仍占位，保持挑战表 48 项与存档兼容）
##
## 顺序 = 原版数组顺序 = 解锁判定里的「第几关」，不要随手排序。

## 页号（原版 `ChallengePage`）
const PAGE_SURVIVAL := 0
const PAGE_CHALLENGE := 2
const PAGE_PUZZLE := 4

## 缩略图图集：
## 迷你游戏 / 解谜：`Challenge_Thumbnails.jpg`（1760x65 → 22 个 80x65 单元）
## 生存：`Survival_Thumbnails.jpg`（880x65 → 11 个单元；原版 icon 号最大 14，取模兜底）
const THUMBNAIL_SIZE := Vector2(80.0, 65.0)
const SURVIVAL_THUMBNAIL_COUNT := 11

## 生存模式「算通关」要打满的旗数（原版 `GameConstants.h` 的 `SURVIVAL_NORMAL_FLAGS / SURVIVAL_HARD_FLAGS`）
const SURVIVAL_NORMAL_FLAGS := 5
const SURVIVAL_HARD_FLAGS := 10

## 每关一条
const ENTRIES: Array = [
	#region 生存模式
	{"page": PAGE_SURVIVAL, "row": 0, "col": 0, "icon": 0, "name": "白天"},
	{"page": PAGE_SURVIVAL, "row": 0, "col": 1, "icon": 1, "name": "黑夜"},
	{"page": PAGE_SURVIVAL, "row": 0, "col": 2, "icon": 2, "name": "泳池"},
	{"page": PAGE_SURVIVAL, "row": 0, "col": 3, "icon": 3, "name": "浓雾"},
	{"page": PAGE_SURVIVAL, "row": 0, "col": 4, "icon": 4, "name": "屋顶"},
	{"page": PAGE_SURVIVAL, "row": 1, "col": 0, "icon": 5, "name": "白天(困难)"},
	{"page": PAGE_SURVIVAL, "row": 1, "col": 1, "icon": 6, "name": "黑夜(困难)"},
	{"page": PAGE_SURVIVAL, "row": 1, "col": 2, "icon": 7, "name": "泳池(困难)"},
	{"page": PAGE_SURVIVAL, "row": 1, "col": 3, "icon": 8, "name": "浓雾(困难)"},
	{"page": PAGE_SURVIVAL, "row": 1, "col": 4, "icon": 9, "name": "屋顶(困难)"},
	{"page": PAGE_SURVIVAL, "row": 2, "col": 0, "icon": 0, "blank": true},
	{"page": PAGE_SURVIVAL, "row": 2, "col": 1, "icon": 1, "blank": true},
	{"page": PAGE_SURVIVAL, "row": 2, "col": 2, "icon": 2, "name": "泳池(无限)", "endless": true},
	{"page": PAGE_SURVIVAL, "row": 2, "col": 3, "icon": 3, "blank": true},
	{"page": PAGE_SURVIVAL, "row": 2, "col": 4, "icon": 4, "blank": true},
	#endregion

	#region 迷你游戏
	{"page": PAGE_CHALLENGE, "row": 0, "col": 0, "icon": 0, "name": "植物僵尸"},
	{"page": PAGE_CHALLENGE, "row": 0, "col": 1, "icon": 6, "name": "坚果保龄球"},
	{"page": PAGE_CHALLENGE, "row": 0, "col": 2, "icon": 2, "name": "拉霸"},
	{"page": PAGE_CHALLENGE, "row": 0, "col": 3, "icon": 3, "name": "种子雨"},
	{"page": PAGE_CHALLENGE, "row": 0, "col": 4, "icon": 1, "name": "僵尸迷阵"},
	{"page": PAGE_CHALLENGE, "row": 1, "col": 0, "icon": 8, "name": "隐形战争"},
	{"page": PAGE_CHALLENGE, "row": 1, "col": 1, "icon": 5, "name": "观星"},
	{"page": PAGE_CHALLENGE, "row": 1, "col": 2, "icon": 7, "name": "僵尸水族馆"},
	{"page": PAGE_CHALLENGE, "row": 1, "col": 3, "icon": 20, "name": "僵尸迷阵 旋风"},
	{"page": PAGE_CHALLENGE, "row": 1, "col": 4, "icon": 12, "name": "小小大僵尸"},
	{"page": PAGE_CHALLENGE, "row": 2, "col": 0, "icon": 15, "name": "斗转星移"},
	{"page": PAGE_CHALLENGE, "row": 2, "col": 1, "icon": 4, "name": "排山倒海"},
	{"page": PAGE_CHALLENGE, "row": 2, "col": 2, "icon": 17, "name": "全面冻结"},
	{"page": PAGE_CHALLENGE, "row": 2, "col": 3, "icon": 18, "name": "僵尸快跑"},
	{"page": PAGE_CHALLENGE, "row": 2, "col": 4, "icon": 16, "name": "打僵尸"},
	{"page": PAGE_CHALLENGE, "row": 3, "col": 0, "icon": 21, "name": "坚不可摧"},
	{"page": PAGE_CHALLENGE, "row": 3, "col": 1, "icon": 0, "name": "植物僵尸2"},
	{"page": PAGE_CHALLENGE, "row": 3, "col": 2, "icon": 6, "name": "坚果保龄球2"},
	{"page": PAGE_CHALLENGE, "row": 3, "col": 3, "icon": 14, "name": "蹦蹦舞会"},
	{"page": PAGE_CHALLENGE, "row": 3, "col": 4, "icon": 19, "name": "僵尸博士的复仇"},
	#endregion

	#region 解谜模式
	{"page": PAGE_PUZZLE, "row": 0, "col": 0, "icon": 10, "name": "花瓶终结者"},
	{"page": PAGE_PUZZLE, "row": 0, "col": 1, "icon": 10, "name": "一路向左"},
	{"page": PAGE_PUZZLE, "row": 0, "col": 2, "icon": 10, "name": "第3个花瓶"},
	{"page": PAGE_PUZZLE, "row": 0, "col": 3, "icon": 10, "name": "连锁反应"},
	{"page": PAGE_PUZZLE, "row": 0, "col": 4, "icon": 10, "name": "金属狂潮"},
	{"page": PAGE_PUZZLE, "row": 1, "col": 0, "icon": 10, "name": "胆怯的制陶工"},
	{"page": PAGE_PUZZLE, "row": 1, "col": 1, "icon": 10, "name": "戏法时刻"},
	{"page": PAGE_PUZZLE, "row": 1, "col": 2, "icon": 10, "name": "连锁反应之二"},
	{"page": PAGE_PUZZLE, "row": 1, "col": 3, "icon": 10, "name": "破坏之王"},
	{"page": PAGE_PUZZLE, "row": 1, "col": 4, "icon": 10, "name": "花瓶终结者(无限)", "endless": true},
	{"page": PAGE_PUZZLE, "row": 2, "col": 0, "icon": 11, "name": "僵尸公敌"},
	{"page": PAGE_PUZZLE, "row": 2, "col": 1, "icon": 11, "name": "僵尸公敌2"},
	{"page": PAGE_PUZZLE, "row": 2, "col": 2, "icon": 11, "name": "地道战"},
	{"page": PAGE_PUZZLE, "row": 2, "col": 3, "icon": 11, "name": "完全防御"},
	{"page": PAGE_PUZZLE, "row": 2, "col": 4, "icon": 11, "name": "死亡气球"},
	{"page": PAGE_PUZZLE, "row": 3, "col": 0, "icon": 11, "name": "力拔山河"},
	{"page": PAGE_PUZZLE, "row": 3, "col": 1, "icon": 11, "name": "太空舞步"},
	{"page": PAGE_PUZZLE, "row": 3, "col": 2, "icon": 11, "name": "飞檐走壁"},
	{"page": PAGE_PUZZLE, "row": 3, "col": 3, "icon": 11, "name": "大混战"},
	{"page": PAGE_PUZZLE, "row": 3, "col": 4, "icon": 11, "name": "僵尸公敌(无限)", "endless": true},
	#endregion
]

## 页标题（原版 `[PICK_CHALLENGE]` / `[SCARY_POTTER]` / `[PICK_AREA]`）
const PAGE_TITLE := {
	PAGE_CHALLENGE: "迷你游戏",
	PAGE_PUZZLE: "益智模式",
	PAGE_SURVIVAL: "生存模式",
}

## 每页奖杯总数（原版 `ChallengeScreen::Draw` 里的 10 / 20 / 18）
const PAGE_TROPHY_TOTAL := {
	PAGE_CHALLENGE: 20,
	PAGE_PUZZLE: 18,
	PAGE_SURVIVAL: 10,
}


## 某页的全部关卡下标（按原版数组顺序；空位不算关）
static func indices_of_page(page: int) -> Array[int]:
	var result: Array[int] = []
	for i in ENTRIES.size():
		var entry: Dictionary = ENTRIES[i]
		if int(entry["page"]) != page or is_blank(i):
			continue
		result.append(i)
	return result


## 这一格是不是空位（原版生存页第三行只放「泳池(无限)」，其余四格没有卡）
static func is_blank(entry_index: int) -> bool:
	return bool((ENTRIES[entry_index] as Dictionary).get("blank", false))


## 某一关在该页里的序号（原版 `mRow * 5 + mCol`，解锁门槛按它算）
static func index_in_page(entry_index: int) -> int:
	var entry: Dictionary = ENTRIES[entry_index]
	return int(entry["row"]) * 5 + int(entry["col"])


## 是否无尽关（原版 `IsSurvivalEndless / IsEndlessScaryPotter / IsEndlessIZombie`）
static func is_endless(entry_index: int) -> bool:
	return bool((ENTRIES[entry_index] as Dictionary).get("endless", false))


## 解谜页：该关在「花瓶破坏者 / 我是僵尸」组内的序号（0..9，与原版 GameMode 差值同口径）
static func puzzle_local_index(entry_index: int) -> int:
	var entry: Dictionary = ENTRIES[entry_index]
	return (int(entry["row"]) % 2) * 5 + int(entry["col"])


## 解谜页：是否属于「我是僵尸」组（后两行；原版 `IsIZombieLevel`）
static func is_izombie_group(entry_index: int) -> bool:
	return int((ENTRIES[entry_index] as Dictionary)["row"]) >= 2


## 缩略图图集里该用哪个单元（生存页只有 11 个单元，超出取模）
static func icon_of(entry_index: int) -> int:
	var entry: Dictionary = ENTRIES[entry_index]
	var icon := int(entry["icon"])
	if int(entry["page"]) == PAGE_SURVIVAL:
		return icon % SURVIVAL_THUMBNAIL_COUNT
	return icon
