extends RefCounted
class_name AchievementsDefs
## 成就墙数据（原版 `AchievementsScreen` 的 `gAchievements` 表）
##
## 只搬「名字 + 一句说明 + 判定口径」；判定需要的玩法统计（击杀数、通关数……）等
## 关卡系统接上后再补，所以 `PlayerProfile.earned_achievements` 目前只会是空表。
## 表顺序 = 原版 `AchievementId` 顺序 = 图标图集里的单元号，不要排序。

## 图标图集 `acheesements_icons.png` 是 512x256，一格 64x64，一行 8 个
const ICON_SIZE := Vector2(64.0, 64.0)
const ICON_COLUMNS := 8

## 每行两个成就（原版 `Draw` 的排版）
const SLOT_ORIGIN := Vector2(120.0, 58.0)
const SLOT_COLUMN_STEP := 290.0
const SLOT_ROW_STEP := 57.0

const ENTRIES: Array = [
	{"name": "甜蜜的家", "desc": "完成冒险模式"},
	{"name": "豌豆诺贝尔奖", "desc": "拿到金向日葵"},
	{"name": "中国商店", "desc": "把商店里的东西全买一遍"},
	{"name": "土豆雷", "desc": "种下第一个土豆雷"},
	{"name": "爆破专家", "desc": "一颗樱桃炸弹炸掉 10 个僵尸"},
	{"name": "园艺学家", "desc": "集齐 49 种植物"},
	{"name": "泳池不放豌豆", "desc": "不用豌豆射手通关泳池"},
	{"name": "保龄球高手", "desc": "一关里用坚果砸掉 5 个僵尸"},
	{"name": "屋顶守则", "desc": "屋顶关不用投手"},
	{"name": "僵尸学家", "desc": "干掉雪人僵尸"},
	{"name": "一分钱掰两半", "desc": "累计攒到 1000 金币"},
	{"name": "阳光灿烂", "desc": "累计收集 8000 阳光"},
	{"name": "爆米花派对", "desc": "一关干掉 2 个巨人僵尸"},
	{"name": "蘑菇早晨", "desc": "只用蘑菇通关夜晚"},
	{"name": "无菌之夜", "desc": "夜晚关不用蘑菇"},
	{"name": "小游戏大师", "desc": "通关全部小游戏"},
	{"name": "解谜大师", "desc": "通关全部解谜"},
	{"name": "高塔智慧", "desc": "生存模式打到第 10 波"},
	{"name": "胡须模式", "desc": "开启胡须模式"},
	{"name": "最后一战", "desc": "通关最后一战"},
]


## 图标在图集里的单元区域
static func icon_region(index: int) -> Rect2:
	var column := index % ICON_COLUMNS
	var row := index / ICON_COLUMNS
	return Rect2(Vector2(float(column) * ICON_SIZE.x, float(row) * ICON_SIZE.y), ICON_SIZE)
