extends RefCounted
class_name PlantDef
## 一株植物的静态定义：`plant` 注册表里登记的值。
##
## 只放**数据**，不放行为：播种 / 攻击 / 血量都归未来的植物组件，这里只回答
## 「这株植物叫什么、多少阳光、冷却多久、动画在哪个场景里、有哪些动作」。
##
## 动画部分由 R2GA（`PVZ_reanim2godot_animation`）从 `pak/reanim/<名>.reanim` 转换而来：
##   · 场景：`assets/reanim/plants/<plant_id>/<Reanim>.tscn`（每个部件一个 `Sprite2D`，
##     每个动作一个 `AnimationPlayer`，节点名 `Anim_<Reanim>_<动作>`）；
##   · 动作：`animations` 存的是**动作后缀**（`idle` / `shooting` / …），
##     完整动画名 = `<reanim>_<后缀>`，取它走 `get_animation_name()`；
##   · 场景里另有 R2GA 生成的 `ALL_ANIMS`（整条时间轴）兜底动作，一般不要用。

## 常用动作角色（不在这张别名表里的角色按同名后缀直接找）
const ROLE_IDLE := &"idle"
const ROLE_SHOOT := &"shooting"
const ROLE_SLEEP := &"sleep"
const ROLE_BLINK := &"blink"

## 行为类型：种下之后这株植物每帧做什么（组件工厂按它挂 `PlantBehaviorComponent`）
##
## 只登记**已移植**的行为；表里没写 `behavior` 的植物只是站着（血量 / 被啃 / 铲掉仍生效），
## 不会因为「没行为」报错 —— 数据表是全植物的，行为是分批补的。
const BEHAVIOR_NONE := &""
## 射击：按 `launch_rate` 找同行前方僵尸，开火打 `params.bullet`（豌豆 / 寒冰 / 双发）
## `params.three_rows = true` 时照原版三重射手：同时打本行 + 上下各一行（`PlantShooterComponent`）
const BEHAVIOR_SHOOTER := &"shooter"
## 产阳光：按 `launch_rate` 在自己的位置冒一颗 `params.sun_value` 的阳光
const BEHAVIOR_SUN_PRODUCER := &"sun_producer"
## 定时炸弹：种下 `params.fuse` 秒后爆炸，伤害 / 半径 / 跨行见 `params`（樱桃炸弹）
const BEHAVIOR_BOMB := &"bomb"
## 地雷：埋 `params.arm_time` 秒后起身待发，同行有僵尸踩上来就炸（土豆雷）
const BEHAVIOR_MINE := &"mine"
## 吞食：咬死近身僵尸后嚼 `params.chew_time` 秒（大嘴花）
const BEHAVIOR_CHOMPER := &"chomper"
## 坚果：只有血量 + 三段裂纹脸 / 大碎屑（坚果墙 / 高坚果，裂纹轨与贴图走 `params`）
const BEHAVIOR_NUT := &"nut"
## 跳砸：找身边僵尸 → 抬头看 → 起跳压下来（窝瓜）
const BEHAVIOR_SQUASH := &"squash"
## 全屏冰冻：引信到点冻住全部僵尸后自己消失（冰川菇）
const BEHAVIOR_FREEZE_BOMB := &"freeze_bomb"
## 末日爆炸：大范围烧死 + 原地留弹坑（末日菇）
const BEHAVIOR_DOOM := &"doom"
## 莲叶：水上载体，别的植物可以叠在它上面
const BEHAVIOR_LILY_PAD := &"lily_pad"
## 咬咬碑：落地 → 咀嚼 → 咬掉本格墓碑后消失
const BEHAVIOR_GRAVE_BUSTER := &"grave_buster"
## 迷糊菇：被僵尸吃掉时把那只僵尸策反（本身没有每帧行为）
const BEHAVIOR_HYPNOSIS := &"hypnosis"
## 咖啡豆：叫醒同一格下面睡着的蘑菇后消失
const BEHAVIOR_WAKE := &"wake"
## 地刺：僵尸踩着走过时每 1 秒扎一次（20 伤害，同一行攻击框里的全部僵尸）
const BEHAVIOR_SPIKE := &"spike"
## 火炬树桩：经过自身格的豌豆变火弹、寒冰豌豆变普通豌豆（`PlantTorchwoodComponent`）
const BEHAVIOR_TORCHWOOD := &"torchwood"
## 缠绕水草：抓住踩进本格的僵尸，1 秒后把它拖进水里（`PlantTangleKelpComponent`）
const BEHAVIOR_TANGLE_KELP := &"tangle_kelp"
## 行火烧尽：引信到点烧掉整行僵尸 + 铺一排火（火爆辣椒）
const BEHAVIOR_ROW_FIRE := &"row_fire"
## 照亮迷雾：每帧清掉自己周围的一片雾（路灯花，`PlantPlanternComponent`）
const BEHAVIOR_LIGHT := &"light"
## 吹风：种下 0.5 秒后吹走全部飞行僵尸 + 把雾推走 40 秒（三叶草，`PlantBloverComponent`）
const BEHAVIOR_BLOVER := &"blover"
## 仙人掌：低 / 高两种姿态，只在高姿态打飞行僵尸（`PlantCactusComponent`）
const BEHAVIOR_CACTUS := &"cactus"
## 南瓜头：只是血厚的外壳，罩住同格下面那株（`PlantPumpkinComponent`）
const BEHAVIOR_PUMPKIN := &"pumpkin"
## 磁力菇：吸走附近僵尸的铁桶 / 头盔 / 铁网门（`PlantMagnetComponent`）
const BEHAVIOR_MAGNET := &"magnet"
## 萝卜伞：保护 3×3 格不被蹦极 / 投石车抓走（`PlantUmbrellaComponent`）
const BEHAVIOR_UMBRELLA := &"umbrella"
## 金盏花：定时在自己脚下冒金币 / 银币（`PlantMarigoldComponent`）
const BEHAVIOR_MARIGOLD := &"marigold"
## 吸金磁：全场找最近的钱币吸过来入账（`PlantCoinMagnetComponent`）
const BEHAVIOR_COIN_MAGNET := &"coin_magnet"
## 玉米加农炮：装填 → 就绪闪玉米 → 点击选目标 → 发射一颗玉米炮弹（`PlantCobCannonComponent`）
const BEHAVIOR_COB_CANNON := &"cob_cannon"
## 模仿者：种下是本体，约 2 秒后播 `explode` 变身成被模仿的植物（`PlantImitaterComponent`）
const BEHAVIOR_IMITATER := &"imitater"
## 默认血量（原版 `Plant::PlantInitialize()` 的 `mPlantHealth = 300`，各植物单独覆盖）
const DEFAULT_HEALTH := 300

## 角色 → 依次尝试的动作后缀。原版不同植物的「同一件事」叫法不一样（`shoot` / `shooting` /
## `shootinghigh`），这里收口成一张表，调用方只写角色名。
const ANIM_ALIASES := {
	## `full_idle` 优先：豌豆系（单发 / 寒冰 / 双发）的 `anim_idle` 只画茎叶，头和身体合在一起的
	## 完整待机是 `anim_full_idle`（原版靠「身体 + 头部两个 reanim 叠着播」实现，R2GA 把两段
	## 分别导成了 `idle` / `head_idle` / `full_idle`）。没有 `full_idle` 的植物退回 `idle`。
	&"idle": [&"full_idle", &"idle", &"bigidle", &"idle_only", &"idle_noflower", &"head_idle"],
	&"shoot": [&"shooting", &"shoot", &"shootinghigh", &"shooting1", &"shooting2", &"shooting3", &"attack"],
	&"sleep": [&"sleep", &"bigsleep"],
	&"blink": [&"blink", &"blink1", &"blink2", &"blink3"],
	&"aquarium_idle": [&"idle_aquarium"],
}

## 带命名空间的植物 id（`pvz:peashooter`）
var id: StringName = &""
## 界面显示名（中文）
var display_name: String = ""
## 一句话说明（颁奖屏「获得新植物」第三行 / 未来的图鉴；对应原版 `[<植物名>_TOOLTIP]`）
##
## 原版这句来自多语言表，本仓库没有那份表，文案写在自己的植物表里；空串时颁奖屏退回「阳光 / 冷却」统计。
var desc: String = ""
## 种子包阳光消耗（原版 `mSeedCost`）
var sun_cost: int = 0
## 冷却时间，**秒**（原版 `mRefreshTime` 是 1/100 秒，登记时已换算）
var refresh_seconds: float = 0.0
## 原版 `PlantSubClass`：`normal` / `shooter`
var subclass: StringName = &"normal"
## 行为类型（`BEHAVIOR_*`；空 = 只有血量 / 动画）
var behavior: StringName = BEHAVIOR_NONE
## 行为参数（`bullet` / `sun_value` / `damage` / `radius` …；键名由各组件自己认）
var params: Dictionary = {}
## 原版 `mLaunchRate`（射击 / 产阳光间隔，单位 1/100 秒）
var launch_rate: int = 0
## 血量（原版 `mPlantHealth`；数据表没写时按 `DEFAULT_HEALTH`）
var health: int = DEFAULT_HEALTH
## reanim 名（`PeaShooterSingle`），动画命名前缀
var reanim_name: String = ""
## 由 R2GA 生成、可直接实例化的动画场景
var scene_path: String = ""
## 可用的动作后缀（`idle` / `shooting` / …），顺序 = R2GA 生成顺序
var animations: Array[StringName] = []
## 卡面姿势：种子包卡面 / 手持幽灵定格在哪条动作的首帧（动作后缀，如 `armed`）；空 = 待机
##
## 原版卡面是 `ReanimatorCache` 的预渲染缓存图，画哪一条由 `MakeCachedPlantFrame()` 与
## `Plant::DrawSeedType()` 的逐植物特判决定（土豆地雷 `anim_armed`、阳光菇 `anim_bigidle`、
## 咖啡豆 `anim_idle` ×0.8、爆炸坚果叠红色）。场上实体照样从 `idle` 起步，这里只影响卡面。
var card_pose: StringName = &""
## 整株绘制倍率（1.0 = 按 reanim 原尺寸画，见 `ReanimAnimator.DRAW_SCALE_PIVOT`）
##
## 原版 `Plant::Draw()` 不做额外缩放，这条只为「原版贴图在 Godot 里量出来明显偏大」的个别
## 植物准备 —— 口径对齐 `../Dream`：那边是给 `BodyCorrect` 手工挂 scale（土豆地雷 0.8、
## 大喷菇 0.9）。卡面 / 手持幽灵 / 场上共用这一份倍率，三处不会打架。
var draw_scale: float = 1.0
## 额外标记（`is_mushroom` / `is_aquatic`）
var flags: Dictionary = {}


static func from_dict(data: Dictionary) -> PlantDef:
	var def := PlantDef.new()
	def.id = StringName(data.get("id", ""))
	def.display_name = String(data.get("name", ""))
	def.desc = String(data.get("desc", ""))
	def.sun_cost = int(data.get("sun", 0))
	def.refresh_seconds = float(data.get("refresh", 0.0))
	def.subclass = StringName(data.get("subclass", "normal"))
	def.behavior = StringName(data.get("behavior", ""))
	def.launch_rate = int(data.get("launch_rate", 0))
	def.health = int(data.get("health", DEFAULT_HEALTH))
	def.reanim_name = String(data.get("reanim", ""))
	def.scene_path = String(data.get("scene", ""))
	def.animations.assign(data.get("animations", []))
	def.card_pose = StringName(data.get("card_pose", ""))
	def.draw_scale = maxf(float(data.get("draw_scale", 1.0)), 0.01)
	var raw_flags: Variant = data.get("flags", {})
	if raw_flags is Dictionary:
		def.flags = (raw_flags as Dictionary).duplicate()
	var raw_params: Variant = data.get("params", {})
	if raw_params is Dictionary:
		def.params = (raw_params as Dictionary).duplicate()
	return def


## 有没有行为组件
func has_behavior() -> bool:
	return behavior != BEHAVIOR_NONE


## 行为参数（没写用 [param fallback]）
func get_param(key: StringName, fallback: Variant = null) -> Variant:
	return params.get(key, fallback)


## 占几列（原版玉米加农炮 `mWidth = 140`，横跨两格；其余植物 1）
func get_column_span() -> int:
	return maxi(int(get_param(&"columns", 1)), 1)


## 这个角色有没有可用动画（走别名表）
func has_animation(role: StringName) -> bool:
	return get_animation_name(role) != &""


## 角色 → 完整动画名（`<reanim>_<后缀>`）；没有时返回空 `StringName`
##
## 别名表里没有的角色按同名后缀直接找，所以 `&"explode"` / `&"bite"` 这类
## 单株植物专属动作也能直接点名播。
func get_animation_name(role: StringName) -> StringName:
	if animations.is_empty():
		return &""
	var candidates: Array = ANIM_ALIASES.get(role, [role])
	for suffix: StringName in candidates:
		if animations.has(suffix):
			return StringName(reanim_name + "_" + String(suffix))
	return &""


## 全部可用动作的完整动画名（给调试面板 / 动画预览用）
func get_animation_full_names() -> Array[StringName]:
	var names: Array[StringName] = []
	for suffix: StringName in animations:
		names.append(StringName(reanim_name + "_" + String(suffix)))
	return names


func is_mushroom() -> bool:
	return bool(flags.get(&"is_mushroom", false))


func is_aquatic() -> bool:
	return bool(flags.get(&"is_aquatic", false))


## 只能出现在坚果保龄球传送带上的植物（坚果 / 爆炸坚果 / 巨型坚果）：
## 原版这几张卡没有 `SEED_*` 的普通解锁位，选卡界面 / 卡槽不该出现
func is_bowling_only() -> bool:
	return bool(flags.get(&"bowling_only", false))


func get_stats() -> Dictionary:
	return {
		"id": String(id),
		"name": display_name,
		"sun": sun_cost,
		"refresh": refresh_seconds,
		"subclass": String(subclass),
		"animations": animations.size(),
	}
