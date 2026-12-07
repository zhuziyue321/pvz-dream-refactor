class_name BattleLevels
extends RefCounted
## `level` 注册表：冒险 50 关的「id → 关卡脚本」。
##
## 一关一个脚本（`src/core/battle/levels/adventure_XX_YY.gd`，`extends BattleLevel`），
## 场景 / 波数 / 首波 / 特殊标记都写在脚本里 —— 脚本决定这一关的流程参数，
## 也能覆写 `on_wave_started()` 这类钩子做关卡级机制。
##
## 为什么登记脚本路径而不是实例：
##   · 启动期只登记 50 条字符串，不编译 50 个脚本（Dream 那种静态注册表实测要好几秒）；
##   · 关卡脚本有状态（`BattleLevel` 是 `RefCounted`，`configure_flow()` 会写流程），
##     每次进关 `new()` 一份才干净。
##
## 登记时机同场景表 / 流程表：`CoreBattleContent.register_all()`，模组 `on_load()` 之前。
## 取用：`BattleLevels.create(ModLoader.registries, BattleLevels.make_id(1))`
## 或 `BattleLevels.create_adventure(ModLoader.registries, 1, 周目)`。
## 二周目变体（`adventure_01_01_round2.gd`）也登记在同一张表里，但不算进 50 关
##（`create_adventure(..., round > 1)` 才会取到，见 `模块/二周目.md`）。

## 注册表名
const TABLE := &"level"
## 关卡脚本目录
const SCRIPT_DIR := "res://src/core/battle/levels"
## 冒险几大关、每大关几关（原版 5 × 10 = 50）
const AREA_COUNT := 5
const LEVELS_PER_AREA := 10
## 关卡 id 的命名空间前缀
const ID_NAMESPACE := "pvz"
## 二周目关卡变体后缀（`adventure_01_01_round2.gd` → `pvz:adventure_01_01_round2`）
const ROUND_VARIANT_SUFFIX := "_round2"
## 只有 1-1~1-7 的首周目流程不弹选卡（直接设卡槽），二周目才需要另一份脚本；
## 1-8 起正本本来就是「选卡」流程，二周目共用，不建副本。
const ROUND_VARIANT_LAST_LEVEL := 7

## 迷你游戏 / 挑战关：`{id: {script, adventure_level, display_name}}`
## 只登记已经能玩的；选关界面的入口表在 `ChallengeDefs.IMPLEMENTED_LEVELS`
const MINIGAME_LEVELS: Dictionary = {
	&"pvz:minigame_zombotany": {
		"script": "res://src/core/battle/levels/minigame_zombotany.gd",
		"adventure_level": 0,
		"display_name": "植物僵尸",
	},
	&"pvz:minigame_zombotany_2": {
		"script": "res://src/core/battle/levels/minigame_zombotany_2.gd",
		"adventure_level": 0,
		"display_name": "植物僵尸 2",
	},
	&"pvz:minigame_01_bowling": {
		"script": "res://src/core/battle/levels/minigame_01_bowling.gd",
		"adventure_level": 0,
		"display_name": "坚果保龄球",
	},
	&"pvz:minigame_02_bowling2": {
		"script": "res://src/core/battle/levels/minigame_02_bowling2.gd",
		"adventure_level": 0,
		"display_name": "坚果保龄球2",
	},
	&"pvz:minigame_03_slot_machine": {
		"script": "res://src/core/battle/levels/minigame_03_slot_machine.gd",
		"adventure_level": 0,
		"display_name": "拉霸",
	},
	&"pvz:minigame_15_whack_a_zombie": {
		"script": "res://src/core/battle/levels/minigame_15_whack_a_zombie.gd",
		"adventure_level": 0,
		"display_name": "打僵尸",
	},
	&"pvz:minigame_10_little_trouble": {
		"script": "res://src/core/battle/levels/minigame_10_little_trouble.gd",
		"adventure_level": 0,
		"display_name": "小小大僵尸",
	},
	&"pvz:minigame_07_seeing_stars": {
		"script": "res://src/core/battle/levels/minigame_07_seeing_stars.gd",
		"adventure_level": 0,
		"display_name": "观星",
	},
	## 僵尸迷阵 / 旋风（常称宝石迷阵 / 转转看）：同一块盘面，输入不同
	&"pvz:minigame_04_beghouled": {
		"script": "res://src/core/battle/levels/minigame_04_beghouled.gd",
		"adventure_level": 0,
		"display_name": "僵尸迷阵",
	},
	&"pvz:minigame_08_beghouled_twist": {
		"script": "res://src/core/battle/levels/minigame_08_beghouled_twist.gd",
		"adventure_level": 0,
		"display_name": "僵尸迷阵 旋风",
	},
	## 益智「花瓶终结者」九张盘 + 无限（解谜页前两行）
	&"pvz:puzzle_vasebreaker_1": {
		"script": "res://src/core/battle/levels/puzzle_vasebreaker_01.gd",
		"adventure_level": 0,
		"display_name": "花瓶终结者",
	},
	&"pvz:puzzle_vasebreaker_2": {
		"script": "res://src/core/battle/levels/puzzle_vasebreaker_02.gd",
		"adventure_level": 0,
		"display_name": "一路向左",
	},
	&"pvz:puzzle_vasebreaker_3": {
		"script": "res://src/core/battle/levels/puzzle_vasebreaker_03.gd",
		"adventure_level": 0,
		"display_name": "第3个花瓶",
	},
	&"pvz:puzzle_vasebreaker_4": {
		"script": "res://src/core/battle/levels/puzzle_vasebreaker_04.gd",
		"adventure_level": 0,
		"display_name": "连锁反应",
	},
	&"pvz:puzzle_vasebreaker_5": {
		"script": "res://src/core/battle/levels/puzzle_vasebreaker_05.gd",
		"adventure_level": 0,
		"display_name": "金属狂潮",
	},
	&"pvz:puzzle_vasebreaker_6": {
		"script": "res://src/core/battle/levels/puzzle_vasebreaker_06.gd",
		"adventure_level": 0,
		"display_name": "胆怯的制陶工",
	},
	&"pvz:puzzle_vasebreaker_7": {
		"script": "res://src/core/battle/levels/puzzle_vasebreaker_07.gd",
		"adventure_level": 0,
		"display_name": "戏法时刻",
	},
	&"pvz:puzzle_vasebreaker_8": {
		"script": "res://src/core/battle/levels/puzzle_vasebreaker_08.gd",
		"adventure_level": 0,
		"display_name": "连锁反应之二",
	},
	&"pvz:puzzle_vasebreaker_9": {
		"script": "res://src/core/battle/levels/puzzle_vasebreaker_09.gd",
		"adventure_level": 0,
		"display_name": "破坏之王",
	},
	&"pvz:puzzle_vasebreaker_endless": {
		"script": "res://src/core/battle/levels/puzzle_vasebreaker_endless.gd",
		"adventure_level": 0,
		"display_name": "花瓶终结者(无限)",
	},
	## 益智「我是僵尸」九张盘 + 无限（解谜页后两行）
	&"pvz:puzzle_izombie_1": {
		"script": "res://src/core/battle/levels/puzzle_izombie_01.gd",
		"adventure_level": 0,
		"display_name": "僵尸公敌",
	},
	&"pvz:puzzle_izombie_2": {
		"script": "res://src/core/battle/levels/puzzle_izombie_02.gd",
		"adventure_level": 0,
		"display_name": "僵尸公敌2",
	},
	&"pvz:puzzle_izombie_3": {
		"script": "res://src/core/battle/levels/puzzle_izombie_03.gd",
		"adventure_level": 0,
		"display_name": "地道战",
	},
	&"pvz:puzzle_izombie_4": {
		"script": "res://src/core/battle/levels/puzzle_izombie_04.gd",
		"adventure_level": 0,
		"display_name": "完全防御",
	},
	&"pvz:puzzle_izombie_5": {
		"script": "res://src/core/battle/levels/puzzle_izombie_05.gd",
		"adventure_level": 0,
		"display_name": "死亡气球",
	},
	&"pvz:puzzle_izombie_6": {
		"script": "res://src/core/battle/levels/puzzle_izombie_06.gd",
		"adventure_level": 0,
		"display_name": "力拔山河",
	},
	&"pvz:puzzle_izombie_7": {
		"script": "res://src/core/battle/levels/puzzle_izombie_07.gd",
		"adventure_level": 0,
		"display_name": "太空舞步",
	},
	&"pvz:puzzle_izombie_8": {
		"script": "res://src/core/battle/levels/puzzle_izombie_08.gd",
		"adventure_level": 0,
		"display_name": "飞檐走壁",
	},
	&"pvz:puzzle_izombie_9": {
		"script": "res://src/core/battle/levels/puzzle_izombie_09.gd",
		"adventure_level": 0,
		"display_name": "大混战",
	},
	&"pvz:puzzle_izombie_endless": {
		"script": "res://src/core/battle/levels/puzzle_izombie_endless.gd",
		"adventure_level": 0,
		"display_name": "僵尸公敌(无限)",
	},
}


#region id / 路径
## 冒险序号 → 关卡 id（1 → `pvz:adventure_01_01`）
static func make_id(adventure_level: int) -> StringName:
	return StringName("%s:%s" % [ID_NAMESPACE, base_name(adventure_level)])


## 冒险序号 → 脚本文件名（1 → `adventure_01_01`）
static func base_name(adventure_level: int) -> String:
	if adventure_level < 1:
		return ""
	var area := floori(float(adventure_level - 1) / float(LEVELS_PER_AREA)) + 1
	var sub := (adventure_level - 1) % LEVELS_PER_AREA + 1
	return "adventure_%02d_%02d" % [area, sub]


## 冒险序号 → 脚本路径（`res://src/core/battle/levels/adventure_01_01.gd`）
static func script_path(adventure_level: int) -> String:
	var base := base_name(adventure_level)
	if base.is_empty():
		return ""
	return "%s/%s.gd" % [SCRIPT_DIR, base]


## 二周目变体的文件名（1 → `adventure_01_01_round2`；与正本同目录）
static func round_variant_base_name(adventure_level: int) -> String:
	var base := base_name(adventure_level)
	if base.is_empty() or adventure_level > ROUND_VARIANT_LAST_LEVEL:
		return ""
	return base + ROUND_VARIANT_SUFFIX


## 二周目变体的注册 id（1 → `pvz:adventure_01_01_round2`）
static func make_round_variant_id(adventure_level: int) -> StringName:
	var base := round_variant_base_name(adventure_level)
	if base.is_empty():
		return &""
	return StringName("%s:%s" % [ID_NAMESPACE, base])


## 二周目变体的脚本路径；没有变体（1-8 及以后 / 序号非法）返回空串
static func round_variant_script_path(adventure_level: int) -> String:
	var base := round_variant_base_name(adventure_level)
	if base.is_empty():
		return ""
	return "%s/%s.gd" % [SCRIPT_DIR, base]


## 全部冒险关卡 id（1-1 … 5-10，按序号）
static func get_all_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	for adventure_level in range(1, AREA_COUNT * LEVELS_PER_AREA + 1):
		ids.append(make_id(adventure_level))
	return ids
#endregion


#region 登记
## 登记 50 关；返回成功条数。脚本缺失只跳过那一关（并报错），不影响其它关
static func register_into(registries: ModRegistries) -> int:
	if registries == null:
		Log.error("BattleLevels：注册表集合不可用，关卡登记被跳过")
		return 0
	var registered := 0
	for adventure_level in range(1, AREA_COUNT * LEVELS_PER_AREA + 1):
		var path := script_path(adventure_level)
		if path.is_empty() or not ResourceLoader.exists(path):
			Log.error("BattleLevels：第 %d 关的脚本缺失（%s），本关不会出现在注册表里"
				% [adventure_level, path])
			continue
		var level_id := make_id(adventure_level)
		if registries.register(TABLE, level_id, {
			"script": path,
			"adventure_level": adventure_level,
			"display_name": display_name_of(adventure_level),
		}):
			registered += 1
		## 二周目变体（可选）：只登记 1-1~1-7 里真的存在的那几份；
		## 不进 `get_all_ids()` / 选关页，「50 关」的口径不被它撑大（同 Dream 的 `_round_variant_path_by_id`）。
		var variant_path := round_variant_script_path(adventure_level)
		if not variant_path.is_empty() and ResourceLoader.exists(variant_path):
			var variant_id := make_round_variant_id(adventure_level)
			if registries.register(TABLE, variant_id, {
				"script": variant_path,
				"adventure_level": adventure_level,
				"display_name": display_name_of(adventure_level),
			}):
				registered += 1
	for key: Variant in MINIGAME_LEVELS:
		var level_id := StringName(key)
		var data: Dictionary = MINIGAME_LEVELS[level_id]
		if registries.register(TABLE, level_id, data.duplicate()):
			registered += 1
	## 生存 15 关：id / 名字只由 `SurvivalProgress` 一处给，脚本名从 id 推
	var survival_ids := SurvivalProgress.get_all_level_ids()
	for survival_index in survival_ids.size():
		var level_id := survival_ids[survival_index]
		var path := survival_script_path(level_id)
		if path.is_empty() or not ResourceLoader.exists(path):
			Log.error("BattleLevels：生存关卡 %s 的脚本缺失（%s）" % [String(level_id), path])
			continue
		if registries.register(TABLE, level_id, {
			"script": path,
			"adventure_level": 0,
			"display_name": SurvivalProgress.display_name_of(
				SurvivalProgress.entry_index_of(level_id)),
		}):
			registered += 1
	return registered


## 生存关卡 id → 脚本路径（`pvz:survival_01_normal` → `…/survival_01_normal.gd`）
static func survival_script_path(level_id: StringName) -> String:
	var text := String(level_id)
	var prefix := ID_NAMESPACE + ":"
	if not text.begins_with(prefix):
		return ""
	return "%s/%s.gd" % [SCRIPT_DIR, text.trim_prefix(prefix)]


## 冒险序号 → 显示名（`1-1`）；只用于登记值，不做本地化
static func display_name_of(adventure_level: int) -> String:
	if adventure_level < 1:
		return ""
	var area := floori(float(adventure_level - 1) / float(LEVELS_PER_AREA)) + 1
	var sub := (adventure_level - 1) % LEVELS_PER_AREA + 1
	return "%d-%d" % [area, sub]
#endregion


#region 取用
## 某关的登记内容（`{script, adventure_level, display_name}`）；没登记返回空字典
static func find_definition(registries: ModRegistries, level_id: Variant) -> Dictionary:
	if registries == null:
		return {}
	var table := registries.get_registry(TABLE)
	if table == null:
		Log.warn("BattleLevels：`%s` 表还不存在（核心内容没登记？）" % String(TABLE))
		return {}
	var entry: Variant = table.get_entry(level_id)
	if entry is Dictionary:
		return (entry as Dictionary).duplicate()
	return {}


## 造一份关卡实例；没登记 / 脚本坏 / 数据不合法都返回 null（已打日志）。
## [param level_id] 可以传 `pvz:adventure_01_01` 或冒险序号 `1`。
static func create(registries: ModRegistries, level_id: Variant) -> BattleLevel:
	var key := _normalize_id(level_id)
	if key.is_empty():
		Log.error("BattleLevels：非法的关卡 id（%s）" % str(level_id))
		return null
	var definition := find_definition(registries, key)
	if definition.is_empty():
		Log.error("BattleLevels：没有登记关卡 %s" % key)
		return null
	var script_path_value := String(definition.get("script", ""))
	if script_path_value.is_empty():
		Log.error("BattleLevels：关卡 %s 没写 script 路径" % key)
		return null
	var script := AssetRegistry.get_resource(script_path_value) as Script
	if script == null:
		Log.error("BattleLevels：关卡脚本取不到（%s → %s）" % [key, script_path_value])
		return null
	var level := script.new() as BattleLevel
	if level == null:
		Log.error("BattleLevels：关卡脚本不是 BattleLevel 子类（%s）" % script_path_value)
		return null
	level.level_id = StringName(key)
	if not level.is_valid():
		Log.error("BattleLevels：关卡 %s 的数据不完整（display_name=%s scene_id=%s wave=%d）"
			% [key, level.display_name, String(level.scene_id), level.wave_count])
		return null
	var expected := int(definition.get("adventure_level", 0))
	if expected > 0 and level.adventure_level != expected:
		Log.error("BattleLevels：关卡 %s 的 adventure_level 登记为 %d、脚本里是 %d，修正后再用"
			% [key, expected, level.adventure_level])
		return null
	return level


## 按冒险序号造关卡（`create` 的语法糖）
##
## [param round_index] > 1 且这一关登记了 `_round2` 变体时取变体（周目差异各写一份脚本，
## 不在正本里写 `if 周目`）；没有变体（1-8 及以后 / 变体文件缺失）回退正本。
static func create_adventure(registries: ModRegistries, adventure_level: int,
		round_index: int = 1) -> BattleLevel:
	if adventure_level < 1 or adventure_level > AREA_COUNT * LEVELS_PER_AREA:
		Log.error("BattleLevels：冒险序号越界（%d）" % adventure_level)
		return null
	if round_index > 1:
		var variant_id := make_round_variant_id(adventure_level)
		if not variant_id.is_empty() and not find_definition(registries, variant_id).is_empty():
			return create(registries, variant_id)
	return create(registries, make_id(adventure_level))


## 这一关有没有登记二周目变体（给「进关预览 / 调试」这类只读口径用）
static func has_round_variant(registries: ModRegistries, adventure_level: int) -> bool:
	var variant_id := make_round_variant_id(adventure_level)
	return not variant_id.is_empty() and not find_definition(registries, variant_id).is_empty()


## 已登记的关卡 id（登记顺序）；表不存在返回空数组
static func get_registered_ids(registries: ModRegistries) -> Array[StringName]:
	var ids: Array[StringName] = []
	if registries == null:
		return ids
	var table := registries.get_registry(TABLE)
	if table == null:
		return ids
	ids.assign(table.get_ids())
	return ids
#endregion


#region 内部
## `1` / `"1"` / `"pvz:adventure_01_01"` 统一成完整 key；其余返回空串
static func _normalize_id(level_id: Variant) -> String:
	if level_id is int or level_id is float:
		return String(make_id(int(level_id)))
	var text := String(level_id)
	if text.is_empty():
		return ""
	if text.contains(":"):
		return text
	if text.is_valid_int():
		return String(make_id(text.to_int()))
	return ""
#endregion
