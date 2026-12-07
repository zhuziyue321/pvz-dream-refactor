extends RefCounted
class_name ZombieDef
## 一种僵尸的静态定义：`zombie` 注册表里登记的值。
##
## 只放**数据**，不放行为：移动 / 啃食 / 掉头 / 掉胳膊都归未来的僵尸组件，这里回答
## 「这是什么僵尸、多少血、什么时候出、动画在哪个场景里、有哪些动作、哪些部件要藏」。
##
## 动画由 R2GA 从 `pak/reanim/<名>.reanim` 转成场景 + 每个动作一份 `.tres`：
## `animations` 存的是**动作后缀**（`walk` / `eat` / `death` …），
## 完整动画名 = `<reanim>_<后缀>`，取它走 `get_animation_name()`。
##
## `hidden` / `shown` 是部件名前缀（节点名 = reanim track 名），对应原版
## `Zombie::SetupReanimLayers()` 的 render group 显隐 —— 普通 / 旗帜 / 路障 / 铁桶 /
## 铁网门 / 鸭圈共用同一份 `Zombie.reanim` 场景，只靠这两张表区分。

## 常用动作角色
const ROLE_IDLE := &"idle"
const ROLE_WALK := &"walk"
const ROLE_EAT := &"eat"
const ROLE_DIE := &"die"
## 原版 `Zombie::PlayDeathAnim()` 的另外两支倒地：一半概率换 `death2`，
## 1% 概率（还要关卡 / 场上人数门槛）换 `superlongdeath`；没有这两段的僵尸退回 `die`
const ROLE_DIE_2 := &"die2"
const ROLE_DIE_LONG := &"die_long"
const ROLE_RISE := &"rise"
## 撑杆跳：起跳前跑（`run`）、腾空（`jump`）；落地后回到 `walk`
const ROLE_RUN := &"run"
const ROLE_JUMP := &"jump"
## 读报僵尸：报纸破了以后没有报纸的两套动作
const ROLE_WALK_NOPAPER := &"walk_nopaper"
const ROLE_EAT_NOPAPER := &"eat_nopaper"
const ROLE_GASP := &"gasp"
## 泳池：潜水僵尸在水里游（`swim`，只露呼吸管）、上浮啃食（`uptoeat` 播完接 `eat`）、
## 跳水（`jumpinpool`）；普通系在水里被淹死时改播 `waterdeath`（只沉不倒地）
const ROLE_SWIM := &"swim"
const ROLE_SURFACE := &"uptoeat"
const ROLE_JUMP_IN_POOL := &"jumpinpool"
const ROLE_WATER_DEATH := &"waterdeath"
## 舞王 / 伴舞：入场太空步、召唤定格、举手的循环
const ROLE_MOONWALK := &"moonwalk"
const ROLE_POINT := &"point"
const ROLE_ARMRAISE := &"armraise"
## 海豚骑士：带着海豚在草地上走（`walkdolphin`）、骑在游着的海豚上（`ride`）、
## 海豚跃过一株（`dolphinjump`，播一次停住，落水后接 `walk`）
const ROLE_WALK_DOLPHIN := &"walkdolphin"
const ROLE_RIDE := &"ride"
const ROLE_DOLPHIN_JUMP := &"dolphinjump"
## 雪橇车滑行：原版 `PlayZombieReanim("anim_push")`（四人推着雪橇滑）
const ROLE_PUSH := &"push"
## 迷雾世界：小丑爆炸（`pop`）、矿工挖 / 钻出 / 落地 / 眩晕、跳跳的高跷弹跳
const ROLE_POP := &"pop"
const ROLE_DIG := &"dig"
const ROLE_DRILL := &"drill"
const ROLE_LANDING := &"landing"
const ROLE_DIZZY := &"dizzy"
const ROLE_POGO := &"pogo"
## 梯子僵尸：扛着梯子走 / 啃（`ladderwalk` / `laddereat`）、架梯（`placeladder`）；
## 梯子架出去以后改回普通 `walk` / `eat`
const ROLE_LADDER_WALK := &"ladderwalk"
const ROLE_LADDER_EAT := &"laddereat"
const ROLE_LADDER_PLACE := &"placeladder"
## 投石车：发射（`shoot`，播一次停住）、装填待机（`idle`）
const ROLE_CATAPULT_SHOOT := &"shoot"
const ROLE_CATAPULT_IDLE := &"idle"
## 巨人 / 红眼：砸击（`smash`）、投掷（`throw`），都是播一次停住
const ROLE_GARG_SMASH := &"smash"
const ROLE_GARG_THROW := &"throw"
## 小鬼：被扔出（`thrown`）、落地（`land`），都是播一次停住
const ROLE_IMP_THROWN := &"thrown"
const ROLE_IMP_LAND := &"land"

## 默认走路速度区间（原版 `Zombie::PickRandomSpeed()` 的兜底分支 `RandRangeFloat(0.23f, 0.37f)`）
##
## 单位是**原版 `mVelX`（px/tick，逻辑 100 tick/s）**，每只僵尸出场时在区间里抽一个；
## 其余类型（撑杆 0.66~0.68 / 旗帜 0.45 / 冰车 0.6 …）等各自行为移植时在数据表里覆盖。
const DEFAULT_WALK_SPEED_MIN := 0.23
const DEFAULT_WALK_SPEED_MAX := 0.37

## 原版 `Zombie::CanLoseBodyParts()` 排除的僵尸：这些类型 `mHasHead` 恒 true，不会掉头掉手
## （冰车 / 蹦极 / 投石车 / 巨人 / 红眼 / 雪橇队；飞行与僵王由 flags 判）。
## 其中冰车 / 投石车另有本体 < 200 的残血流失，见 `get_drain_health_threshold()`。
const NO_BODY_PARTS_IDS: Array[StringName] = [
	&"pvz:zomboni",
	&"pvz:bungee",
	&"pvz:catapult",
	&"pvz:gargantuar",
	&"pvz:redeye_gargantuar",
	&"pvz:bobsled",
]

## 原版 `Zombie::GetDrawPos()` 里 `mImageOffsetX/Y` 的按类型再偏移（画的时候整体挪，不影响逻辑坐标）
##
## 撑杆跳 `(-6, -11)`：原版 `mZombieType == ZOMBIE_POLEVAULTER` 那一支，让站姿比普通僵尸高一点。
## 其余类型原版不加偏移，这里也不加（别把这张表当「贴图微调」用）。
const DRAW_OFFSETS := {
	&"pvz:pole_vaulter": Vector2(-6.0, -11.0),
	&"pvz:football": Vector2(0.0, -16.0),
	&"pvz:pogo": Vector2(0.0, 16.0),
	&"pvz:balloon": Vector2(0.0, 17.0),
	&"pvz:yeti": Vector2(0.0, -20.0),
	## 巨人 / 红眼：原版 `Zombie::GetDrawPos()` 的 `mZombieType == ZOMBIE_GARGANTUAR ||
	## mZombieType == ZOMBIE_REDEYE_GARGANTUAR` 分支，整体往上抬 8 px
	&"pvz:gargantuar": Vector2(0.0, -8.0),
	&"pvz:redeye_gargantuar": Vector2(0.0, -8.0),
}

## 角色 → 依次尝试的动作后缀
##
## 特殊种没有通用动作名：舞王 / 蹦极 / 僵王 / 冰车没有 `walk`（`moonwalk` / `bungi_drop` /
## `boss_stomp_1` / `zamboni_drive` 顶替），冰车和蹦极也没有 `idle`。别名表把这些收口，
## 调用方仍然只写 `play_walk()` / `play_idle()`。
const ANIM_ALIASES := {
	&"idle": [&"idle", &"idle2", &"moonwalk", &"armraise", &"drive", &"land", &"walk"],
	&"walk": [&"walk", &"walk2", &"walk_nopaper", &"walkdolphin", &"walk_stopped",
		&"drive", &"drop", &"stomp_1"],
	&"eat": [&"eat", &"eat2", &"eat_nopaper", &"smash", &"grab"],
	&"die": [&"death", &"die", &"death2", &"superlongdeath"],
	&"die2": [&"death2"],
	&"die_long": [&"superlongdeath"],
	&"rise": [&"rise", &"rise2"],
	&"dance": [&"dance", &"moonwalk"],
	&"run": [&"run", &"walk"],
	&"jump": [&"jump", &"walk"],
}

## 带命名空间的僵尸 id（`pvz:normal`）
var id: StringName = &""
## 界面显示名（中文）
var display_name: String = ""
## reanim 名（`Zombie`），动画命名前缀
var reanim_name: String = ""
## 由 R2GA 生成、可直接实例化的动画场景
var scene_path: String = ""
## 可用的动作后缀（`walk` / `eat` / …），顺序 = R2GA 生成顺序
var animations: Array[StringName] = []
## 原版 `mZombieValue`（出怪价值）
var value: int = 0
## 原版 `mStartingLevel`
var starting_level: int = 0
## 原版 `mFirstAllowedWave`
var first_wave: int = 0
## 原版 `mPickWeight`（出怪权重）
var pick_weight: int = 0
## 本体血量（原版 `mBodyHealth`，不含头盔 / 护盾）
var body_health: int = 0
## 走路速度下界 / 上界（原版 `mVelX`，px/tick；出场时在这个区间里随机抽）
var walk_speed_min: float = DEFAULT_WALK_SPEED_MIN
var walk_speed_max: float = DEFAULT_WALK_SPEED_MAX
## 走路动画每帧占几个逻辑 tick（原版 `mAnimTicksPerFrame`）
##
## 0 = 原版 `PickRandomSpeed()` 的默认分支：速度 < 0.3 走 12，否则 15。
## 定速类型（旗帜 0.45 / 撑杆跳 0.66~0.68 / 橄榄球 …）原版不进那个分支、仍是 12；
## 撑杆跳在 `ZombieInitialize()` 里单独改成 6，所以这里按类型覆盖。
var ticks_per_frame: int = 0
## 倒地动画帧率（原版 `Zombie::PlayDeathAnim()` 的 `aDeathAnimRate`）
##
## 0 = 原版默认分支 `RandRangeFloat(24.0, 30.0)`（每次死亡现抽）；
## 橄榄球 / 蹦极 24、巨人 14、矿工 18、雪人 14、僵王 18 … 这些定速类型显式写。
var death_rate: float = 0.0
## 啃食动画帧率（原版 `Zombie::UpdateAnimSpeed()` 的 `ApplyAnimRate`）
##
## 0 = 普通僵尸的 36 fps；撑杆跳 20（`UpdateAnimSpeed()` 里单独一条类型分支）。
var eat_rate: float = 0.0
## 啃食动画里的两个咬合时间点（原版 `Zombie::Animate()` 的 `aLeftHandTime` / `aRightHandTime`）
##
## 空 = 0.14 / 0.68（普通僵尸的 `Zombie_eat` 骨架）；撑杆跳 0.38 / 0.80（手臂长、动作慢）。
var chew_phases: Array[float] = []
## 头盔血量上限（原版 `mHelmHealth`；0 = 没有头盔：路障 370 / 铁桶 1100）
var helmet_health: int = 0
## 头盔种类（`cone` / `bucket`）：决定藏哪个部件、掉落粒子和破损贴图
var helmet_kind: StringName = &""
## 护盾血量上限（原版 `mShieldHealth`；0 = 没有护盾：铁网门 1100）
var shield_health: int = 0
## 护盾种类（`door` / `newspaper` / `ladder`）：同上
var shield_kind: StringName = &""
## 撑杆跳起跳判定框（原版 `mZombieAttackRect = Rect(-29, 0, 70, 115)`）；
## `Vector2.ZERO` 尺寸 = 不是撑杆跳，按普通攻击框
var vault_rect: Rect2 = Rect2()
## 啃食 / 咬合判定框（原版 `mZombieAttackRect`）；空矩形 = 普通僵尸 `Rect(50, 0, 20, 115)`
##
## 读报僵尸读报时是 `Rect(20, 0, 50, 115)`（报纸伸得更远），橄榄球是 `Rect(50, 0, 57, 115)`。
var attack_rect: Rect2 = Rect2()
## 受击 / 子弹碰撞框（原版 `mZombieRect`）；空矩形 = 普通僵尸 `Rect(36, 0, 42, 115)`
##
## 橄榄球比普通僵尸宽（`Rect(50, 0, 57, 115)`），子弹更容易擦到。
var zombie_rect: Rect2 = Rect2()
## 空中形态的受击 / 啃食框（只给气球僵尸；空尺寸 = 与地面形态共用）
##
## 原版气球 `mZombieRect = Rect(36, 30, 42, 115)` / `mZombieAttackRect = Rect(20, 30, 50, 115)`，
## 整只抬高了 30 px；落地后回到普通框。
var air_zombie_rect: Rect2 = Rect2()
var air_attack_rect: Rect2 = Rect2()
## 额外标记：`is_boss` / `is_aquatic` / `is_flying` / `is_pole_vaulter` / `has_flag_pole`
var flags: Dictionary = {}
## 默认隐藏的部件名前缀（原版 render group HIDDEN）
var hidden_prefixes: PackedStringArray = PackedStringArray()
## 强制显示的部件名前缀（压过 `hidden_prefixes`）
var shown_prefixes: PackedStringArray = PackedStringArray()
## 头部换图（原版 `SetImageOverride("anim_head1", ...)`）；空 = 用 reanim 自带贴图
##
## 红眼巨人借普通巨人的 reanim，只把头换成 `Zombie_gargantuar_head_redeye.png`。
var head_override: String = ""
## 掉头后头部换图（原版 `SetImageOverride("anim_head1", ..._HEAD2_REDEYE)`）
var head_override_damaged: String = ""

## 植物僵尸的「头」种类（迷你游戏 植物僵尸 / 植物僵尸 2）
##
## 原版 `ZombieType::ZOMBIE_PEA_HEAD` 等六种，`ZombieInitialize()` 里各挂一份植物 reanim。
## 空 = 普通僵尸。取值见 `WAR_AND_PEAS_HEADS`：`pea` / `wallnut` / `jalapeno` /
## `tallnut` / `gatling` / `squash`。见 `docs/模块/植物僵尸.md`。
var zombotany_head: StringName = &""


static func from_dict(data: Dictionary) -> ZombieDef:
	var def := ZombieDef.new()
	def.id = StringName(data.get("id", ""))
	def.display_name = String(data.get("name", ""))
	def.reanim_name = String(data.get("reanim", ""))
	def.scene_path = String(data.get("scene", ""))
	def.animations.assign(data.get("animations", []))
	def.value = int(data.get("value", 0))
	def.starting_level = int(data.get("level", 0))
	def.first_wave = int(data.get("wave", 0))
	def.pick_weight = int(data.get("weight", 0))
	def.body_health = int(data.get("health", 0))
	def.walk_speed_min = float(data.get("speed_min", DEFAULT_WALK_SPEED_MIN))
	def.walk_speed_max = float(data.get("speed_max", DEFAULT_WALK_SPEED_MAX))
	if def.walk_speed_min > def.walk_speed_max:
		## 写反了当数据错误修回来（速度 0 / 负数没有意义，夹到最小值）
		var swap := def.walk_speed_min
		def.walk_speed_min = def.walk_speed_max
		def.walk_speed_max = swap
	def.walk_speed_min = maxf(def.walk_speed_min, 0.01)
	def.walk_speed_max = maxf(def.walk_speed_max, def.walk_speed_min)
	def.ticks_per_frame = maxi(int(data.get("ticks_per_frame", 0)), 0)
	def.death_rate = maxf(float(data.get("death_rate", 0.0)), 0.0)
	def.eat_rate = maxf(float(data.get("eat_rate", 0.0)), 0.0)
	def.chew_phases = _to_floats(data.get("chew_phases", []))
	def.helmet_health = maxi(int(data.get("helmet_health", 0)), 0)
	def.helmet_kind = StringName(data.get("helmet", ""))
	def.shield_health = maxi(int(data.get("shield_health", 0)), 0)
	def.shield_kind = StringName(data.get("shield", ""))
	def.vault_rect = _to_rect(data.get("vault_rect", []))
	def.attack_rect = _to_rect(data.get("attack_rect", []))
	def.zombie_rect = _to_rect(data.get("zombie_rect", []))
	def.air_zombie_rect = _to_rect(data.get("air_zombie_rect", []))
	def.air_attack_rect = _to_rect(data.get("air_attack_rect", []))
	var raw_flags: Variant = data.get("flags", {})
	if raw_flags is Dictionary:
		def.flags = (raw_flags as Dictionary).duplicate()
	def.hidden_prefixes = _to_names(data.get("hidden", []))
	def.shown_prefixes = _to_names(data.get("shown", []))
	def.head_override = String(data.get("head_override", ""))
	def.head_override_damaged = String(data.get("head_override_damaged", ""))
	def.zombotany_head = StringName(data.get("zombotany", ""))
	return def


static func _to_names(raw: Variant) -> PackedStringArray:
	var out := PackedStringArray()
	if raw is Array:
		for item: Variant in raw:
			out.append(String(item))
	return out


## `[0.38, 0.8]` → `Array[float]`；结构不对时返回空数组（= 用默认时间点）
static func _to_floats(raw: Variant) -> Array[float]:
	var out: Array[float] = []
	if raw is Array:
		for item: Variant in raw:
			out.append(float(item))
	return out


## `[x, y, w, h]` → `Rect2`；结构不对时返回空矩形（= 没有单独判定框）
static func _to_rect(raw: Variant) -> Rect2:
	if raw is Array and (raw as Array).size() == 4:
		var values: Array = raw
		return Rect2(float(values[0]), float(values[1]), float(values[2]), float(values[3]))
	return Rect2()


## 这个角色有没有可用动画（走别名表）
func has_animation(role: StringName) -> bool:
	return get_animation_name(role) != &""


## 角色 → 完整动画名（`<reanim>_<后缀>`）；没有时返回空 `StringName`
##
## 别名表里没有的角色按同名后缀直接找，所以 `&"pogo"` / `&"drop"` 这类
## 单种僵尸专属动作也能直接点名播。
func get_animation_name(role: StringName) -> StringName:
	if animations.is_empty():
		return &""
	var candidates: Array = ANIM_ALIASES.get(role, [role])
	for suffix: StringName in candidates:
		if animations.has(suffix):
			return StringName(reanim_name + "_" + String(suffix))
	return &""


## 全部可用动作的完整动画名（调试 / 动画预览用）
func get_animation_full_names() -> Array[StringName]:
	var names: Array[StringName] = []
	for suffix: StringName in animations:
		names.append(StringName(reanim_name + "_" + String(suffix)))
	return names


func is_boss() -> bool:
	return bool(flags.get(&"is_boss", false))


func is_aquatic() -> bool:
	return bool(flags.get(&"is_aquatic", false))


func is_flying() -> bool:
	return bool(flags.get(&"is_flying", false))


func is_pole_vaulter() -> bool:
	return bool(flags.get(&"is_pole_vaulter", false))


## 潜水僵尸（原版 `ZOMBIE_SNORKEL`）：泳池行走到水边跳水，之后只露呼吸管
func is_snorkel() -> bool:
	return bool(flags.get(&"is_snorkel", false))


## 蹦极僵尸（原版 `ZOMBIE_BUNGEE`）：没有 walk / idle / death，空降后抓走一格植物
func is_bungee() -> bool:
	return id == &"pvz:bungee"


## 梯子僵尸（原版 `ZOMBIE_LADDER`）：扛梯子只架在坚果 / 高坚果 / 南瓜头上
func is_ladder() -> bool:
	return id == &"pvz:ladder"


## 投石车僵尸（原版 `ZOMBIE_CATAPULT`）：停在 650 之前往植物扔篮球，20 发打完再走
func is_catapult() -> bool:
	return id == &"pvz:catapult"


## 巨人 / 红眼（原版 `ZOMBIE_GARGANTUAR` / `ZOMBIE_REDEYE_GARGANTUAR`）：砸扁植物、半血投小鬼
func is_gargantuar() -> bool:
	return id == &"pvz:gargantuar" or id == &"pvz:redeye_gargantuar"


## 小鬼僵尸（原版 `ZOMBIE_IMP`）：被巨人扔出后落地行走
func is_imp() -> bool:
	return id == &"pvz:imp"


## 冰车（原版 `ZOMBIE_ZAMBONI`）：开过去碾植物、车头铺冰道，没有 `_ground` 轨道
func is_zamboni() -> bool:
	return bool(flags.get(&"is_zamboni", false))


## 雪橇车（原版 `ZOMBIE_BOBSLED`）：只在冰道上滑，滑完起跳下车变普通僵尸
func is_bobsled() -> bool:
	return bool(flags.get(&"is_bobsled", false))


## 海豚骑士（原版 `ZOMBIE_DOLPHIN_RIDER`）：带着海豚走 / 骑 / 跃过一株后落水行走
func is_dolphin_rider() -> bool:
	return bool(flags.get(&"is_dolphin_rider", false))


## 夜晚三种：读报 / 橄榄球 / 舞王（伴舞由舞王召唤，不单独出怪）
func is_newspaper() -> bool:
	return id == &"pvz:newspaper"


func is_football() -> bool:
	return id == &"pvz:football"


func is_dancer() -> bool:
	return id == &"pvz:dancer"


## 迷雾世界五种：小丑 / 气球 / 矿工 / 跳跳 / 雪人
func is_jackbox() -> bool:
	return id == &"pvz:jack_in_the_box"


func is_balloon() -> bool:
	return id == &"pvz:balloon"


func is_digger() -> bool:
	return id == &"pvz:digger"


func is_pogo() -> bool:
	return id == &"pvz:pogo"


func is_yeti() -> bool:
	return id == &"pvz:yeti"


func is_backup_dancer() -> bool:
	return id == &"pvz:backup_dancer"


## 植物僵尸（原版 `ZOMBIE_PEA_HEAD` 一族，挑战 15 / 31）：头是植物 reanim
func is_zombotany() -> bool:
	return zombotany_head != &""


## 坚果头 / 高坚果头：原版拿 `SetHelmType(HELMTYPE_WALLNUT / TALLNUT)` 当头盔，
## 没有 `anim_cone` / `anim_bucket`，靠植物头自身的裂纹贴图表现破损
func is_nut_helmet() -> bool:
	return helmet_kind == &"wallnut" or helmet_kind == &"tallnut"


## 原版 `Zombie::CanLoseBodyParts()`：会不会掉胳膊 / 掉头
##
## 排除冰车 / 蹦极 / 投石车 / 巨人 / 红眼巨人 / 僵王 / 飞行 / 带雪橇的雪橇队；
## 这些类型 `mHasHead` 恒 true，不会掉头（冰车 / 投石车的 <200 流失另算）。
func can_lose_body_parts() -> bool:
	return not is_boss() and not is_flying() and not NO_BODY_PARTS_IDS.has(id)


## 原版 `Zombie::Update()` 的 `isDying` 附加线：冰车 / 投石车本体 < 200 也开始残血流失
##
## 这两种不能掉头（`mHasHead` 恒 true），但原版单独补了 `mBodyHealth < 200` 的 dying 分支；
## 返回 0 表示只看掉头。
func get_drain_health_threshold() -> int:
	if id == &"pvz:zomboni" or id == &"pvz:catapult":
		return 200
	return 0


## 原版 `Zombie::CheckForBoardEdge()` 的 `aEdgeX`（进屋 / 无头撞线的判定线）
##
## 普通 -100；巨人 / 红眼 / 撑杆跳 -150；投石车 / 橄榄球 / 冰车 -175；
## 舞王 / 伴舞 / 潜水 -130。无头僵尸的 1800 撞线是这条 + 70。
func get_board_edge() -> float:
	match id:
		&"pvz:gargantuar", &"pvz:redeye_gargantuar", &"pvz:pole_vaulter":
			return -150.0
		&"pvz:catapult", &"pvz:football", &"pvz:zomboni":
			return -175.0
		&"pvz:backup_dancer", &"pvz:dancer", &"pvz:snorkel":
			return -130.0
		_:
			return -100.0


## 旗帜僵尸：要往 `Zombie_flaghand` 上挂旗杆（原版 `AttachReanim`）
func has_flag_pole() -> bool:
	return bool(flags.get(&"has_flag_pole", false))


## 按类型取绘制偏移；没有就是 `Vector2.ZERO`
static func get_draw_offset(zombie_id: StringName) -> Vector2:
	return DRAW_OFFSETS.get(zombie_id, Vector2.ZERO)


func has_helmet() -> bool:
	return helmet_health > 0 and helmet_kind != &""


func has_shield() -> bool:
	return shield_health > 0 and shield_kind != &""


func get_stats() -> Dictionary:
	return {
		"id": String(id),
		"name": display_name,
		"health": body_health,
		"speed_min": walk_speed_min,
		"speed_max": walk_speed_max,
		"value": value,
		"level": starting_level,
		"weight": pick_weight,
		"animations": animations.size(),
	}
