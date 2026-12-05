extends RefCounted
class_name ChallengeDefs
## 选关界面（原版 `ChallengeScreen`）的关卡表
##
## 数据来源：`../stabledecompile-master/Lawn/Widget/ChallengeScreen.cpp` 的 `gChallengeDefs`。
## 表里只保留主菜单能进的三页（迷你游戏 / 解谜 / 生存）；原版的 Limbo（极限）页要靠作弊键
## 才显示，和「没有 Debug 快捷键」的裁剪一起不做。
##
## 字段口径（与 C++ 同名）：
##   page  页号，取 `ChallengePage` 枚举的原值（SURVIVAL=0 / CHALLENGE=2 / PUZZLE=4）
##   row   行（0 起）
##   col   列（0 起，每行 5 个）
##   icon  缩略图在素材图集里的单元号（生存页查 `Survival_Thumbnails`，其余查 `Challenge_Thumbnails`）
##   name  关卡名（原版是 `[XXX]` 本地化键，这里直接写中文）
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

## 每关一条
const ENTRIES: Array = [
	#region 生存模式
	{"page": PAGE_SURVIVAL, "row": 0, "col": 0, "icon": 0, "name": "白天"},
	{"page": PAGE_SURVIVAL, "row": 0, "col": 1, "icon": 1, "name": "夜晚"},
	{"page": PAGE_SURVIVAL, "row": 0, "col": 2, "icon": 2, "name": "泳池"},
	{"page": PAGE_SURVIVAL, "row": 0, "col": 3, "icon": 3, "name": "浓雾"},
	{"page": PAGE_SURVIVAL, "row": 0, "col": 4, "icon": 4, "name": "屋顶"},
	{"page": PAGE_SURVIVAL, "row": 1, "col": 0, "icon": 5, "name": "白天\n困难"},
	{"page": PAGE_SURVIVAL, "row": 1, "col": 1, "icon": 6, "name": "夜晚\n困难"},
	{"page": PAGE_SURVIVAL, "row": 1, "col": 2, "icon": 7, "name": "泳池\n困难"},
	{"page": PAGE_SURVIVAL, "row": 1, "col": 3, "icon": 8, "name": "浓雾\n困难"},
	{"page": PAGE_SURVIVAL, "row": 1, "col": 4, "icon": 9, "name": "屋顶\n困难"},
	{"page": PAGE_SURVIVAL, "row": 2, "col": 0, "icon": 10, "name": "白天\n无尽"},
	{"page": PAGE_SURVIVAL, "row": 2, "col": 1, "icon": 0, "name": "夜晚\n无尽"},
	{"page": PAGE_SURVIVAL, "row": 2, "col": 2, "icon": 1, "name": "泳池\n无尽"},
	{"page": PAGE_SURVIVAL, "row": 2, "col": 3, "icon": 2, "name": "浓雾\n无尽"},
	{"page": PAGE_SURVIVAL, "row": 2, "col": 4, "icon": 3, "name": "屋顶\n无尽"},
	#endregion

	#region 迷你游戏
	{"page": PAGE_CHALLENGE, "row": 0, "col": 0, "icon": 0, "name": "豌豆大战"},
	{"page": PAGE_CHALLENGE, "row": 0, "col": 1, "icon": 6, "name": "坚果保龄球"},
	{"page": PAGE_CHALLENGE, "row": 0, "col": 2, "icon": 2, "name": "老虎机"},
	{"page": PAGE_CHALLENGE, "row": 0, "col": 3, "icon": 3, "name": "天降种子"},
	{"page": PAGE_CHALLENGE, "row": 0, "col": 4, "icon": 1, "name": "宝石迷阵"},
	{"page": PAGE_CHALLENGE, "row": 1, "col": 0, "icon": 8, "name": "隐身僵尸"},
	{"page": PAGE_CHALLENGE, "row": 1, "col": 1, "icon": 5, "name": "星星闪"},
	{"page": PAGE_CHALLENGE, "row": 1, "col": 2, "icon": 7, "name": "僵尸水族馆"},
	{"page": PAGE_CHALLENGE, "row": 1, "col": 3, "icon": 20, "name": "宝石迷阵\n转转转"},
	{"page": PAGE_CHALLENGE, "row": 1, "col": 4, "icon": 12, "name": "小僵尸"},
	{"page": PAGE_CHALLENGE, "row": 2, "col": 0, "icon": 15, "name": "传送门大战"},
	{"page": PAGE_CHALLENGE, "row": 2, "col": 1, "icon": 4, "name": "专栏"},
	{"page": PAGE_CHALLENGE, "row": 2, "col": 2, "icon": 17, "name": "雪橇狂欢"},
	{"page": PAGE_CHALLENGE, "row": 2, "col": 3, "icon": 18, "name": "极速僵尸"},
	{"page": PAGE_CHALLENGE, "row": 2, "col": 4, "icon": 16, "name": "打僵尸"},
	{"page": PAGE_CHALLENGE, "row": 3, "col": 0, "icon": 21, "name": "最后一战"},
	{"page": PAGE_CHALLENGE, "row": 3, "col": 1, "icon": 0, "name": "豌豆大战 2"},
	{"page": PAGE_CHALLENGE, "row": 3, "col": 2, "icon": 6, "name": "坚果保龄球\n极限"},
	{"page": PAGE_CHALLENGE, "row": 3, "col": 3, "icon": 14, "name": "弹簧派对"},
	{"page": PAGE_CHALLENGE, "row": 3, "col": 4, "icon": 19, "name": "最终 Boss"},
	#endregion

	#region 解谜模式
	{"page": PAGE_PUZZLE, "row": 0, "col": 0, "icon": 10, "name": "花瓶破坏者 1"},
	{"page": PAGE_PUZZLE, "row": 0, "col": 1, "icon": 10, "name": "花瓶破坏者 2"},
	{"page": PAGE_PUZZLE, "row": 0, "col": 2, "icon": 10, "name": "花瓶破坏者 3"},
	{"page": PAGE_PUZZLE, "row": 0, "col": 3, "icon": 10, "name": "花瓶破坏者 4"},
	{"page": PAGE_PUZZLE, "row": 0, "col": 4, "icon": 10, "name": "花瓶破坏者 5"},
	{"page": PAGE_PUZZLE, "row": 1, "col": 0, "icon": 10, "name": "花瓶破坏者 6"},
	{"page": PAGE_PUZZLE, "row": 1, "col": 1, "icon": 10, "name": "花瓶破坏者 7"},
	{"page": PAGE_PUZZLE, "row": 1, "col": 2, "icon": 10, "name": "花瓶破坏者 8"},
	{"page": PAGE_PUZZLE, "row": 1, "col": 3, "icon": 10, "name": "花瓶破坏者 9"},
	{"page": PAGE_PUZZLE, "row": 1, "col": 4, "icon": 10, "name": "花瓶破坏者\n无尽"},
	{"page": PAGE_PUZZLE, "row": 2, "col": 0, "icon": 11, "name": "我是僵尸 1"},
	{"page": PAGE_PUZZLE, "row": 2, "col": 1, "icon": 11, "name": "我是僵尸 2"},
	{"page": PAGE_PUZZLE, "row": 2, "col": 2, "icon": 11, "name": "我是僵尸 3"},
	{"page": PAGE_PUZZLE, "row": 2, "col": 3, "icon": 11, "name": "我是僵尸 4"},
	{"page": PAGE_PUZZLE, "row": 2, "col": 4, "icon": 11, "name": "我是僵尸 5"},
	{"page": PAGE_PUZZLE, "row": 3, "col": 0, "icon": 11, "name": "我是僵尸 6"},
	{"page": PAGE_PUZZLE, "row": 3, "col": 1, "icon": 11, "name": "我是僵尸 7"},
	{"page": PAGE_PUZZLE, "row": 3, "col": 2, "icon": 11, "name": "我是僵尸 8"},
	{"page": PAGE_PUZZLE, "row": 3, "col": 3, "icon": 11, "name": "我是僵尸 9"},
	{"page": PAGE_PUZZLE, "row": 3, "col": 4, "icon": 11, "name": "我是僵尸\n无尽"},
	#endregion
]

## 页标题（原版 `[PICK_CHALLENGE]` / `[SCARY_POTTER]` / `[PICK_AREA]`）
const PAGE_TITLE := {
	PAGE_CHALLENGE: "挑 战",
	PAGE_PUZZLE: "解 谜",
	PAGE_SURVIVAL: "生 存",
}

## 每页奖杯总数（原版 `ChallengeScreen::Draw` 里的 10 / 20 / 18）
const PAGE_TROPHY_TOTAL := {
	PAGE_CHALLENGE: 20,
	PAGE_PUZZLE: 18,
	PAGE_SURVIVAL: 10,
}


## 某页的全部关卡下标（按原版数组顺序）
static func indices_of_page(page: int) -> Array[int]:
	var result: Array[int] = []
	for i in ENTRIES.size():
		if int((ENTRIES[i] as Dictionary)["page"]) == page:
			result.append(i)
	return result


## 某一关在该页里的序号（原版 `mRow * 5 + mCol`，解锁门槛按它算）
static func index_in_page(entry_index: int) -> int:
	var entry: Dictionary = ENTRIES[entry_index]
	return int(entry["row"]) * 5 + int(entry["col"])


## 缩略图图集里该用哪个单元（生存页只有 11 个单元，超出取模）
static func icon_of(entry_index: int) -> int:
	var entry: Dictionary = ENTRIES[entry_index]
	var icon := int(entry["icon"])
	if int(entry["page"]) == PAGE_SURVIVAL:
		return icon % SURVIVAL_THUMBNAIL_COUNT
	return icon
