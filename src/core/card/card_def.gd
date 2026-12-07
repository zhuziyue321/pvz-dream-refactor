class_name CardDef
extends RefCounted
## 一张种子包卡片（`card` 注册表里的值）：卡槽栏显示什么、多少钱、冷却多久。
##
## 本类只带**卡片自己的**数据，不是植物定义：卡面动画、阳光、冷却是从 `PlantDef`
## 抄过来的快照，卡片 id 目前与植物 id 同源（`pvz:peashooter`），等有僵尸卡 / 特殊按钮卡
## 再加 `kind` 与各自的来源字段。
##
## 卡面：直接用植物动画场景 `source_scene`（R2GA 产物），播 `thumbnail_animation`
## 那一帧的动画。走哪条动作由植物表的 `card_pose` 决定（默认待机），对应原版
## `ReanimatorCache` 的逐植物特判；原版卡面是静态缓存图，这里会动，见 `docs/模块/卡槽.md` 的差异一节。
##
## 初始冷却照原版 `SeedPacket::SetPacketType()`：
##   · 升级植物（机枪 / 双子 / 忧郁 / 香蒲 / 冰瓜 / 吸金磁 / 地刺王 / 玉米加农炮 / 模仿者）→ 35 秒；
##   · 冷却 30 秒的普通卡 → 20 秒；
##   · 其余开局就能点。

## 原版 `Plant::IsUpgrade()` 的九张升级植物（`pvz:` 命名空间）
const UPGRADE_PLANTS: Array[StringName] = [
	&"pvz:gatling_pea",
	&"pvz:twin_sunflower",
	&"pvz:gloom_shroom",
	&"pvz:cattail",
	&"pvz:winter_melon",
	&"pvz:gold_magnet",
	&"pvz:spike_rock",
	&"pvz:cob_cannon",
	&"pvz:imitater",
]
## 原版 `SetPacketType()` 里「冷却 30 秒的卡开局变 20 秒」的判定
const SHORT_REFRESH_TICKS := 3000
const SHORT_REFRESH_INITIAL := 20.0
const UPGRADE_INITIAL := 35.0

## 卡片种类：植物卡（默认） / 僵尸卡（我是僵尸）
enum Kind {
	PLANT,
	ZOMBIE,
}

## 带命名空间的卡片 id（植物卡与植物 id 同源；僵尸卡与僵尸 id 同源）
var id: StringName = &""
## 卡片种类
var kind: Kind = Kind.PLANT
## 卡面动画的来源植物 id（僵尸卡留空）
var plant_id: StringName = &""
## 卡面动画的来源僵尸 id（我是僵尸的僵尸卡）
var zombie_id: StringName = &""
## 界面显示名
var display_name: String = ""
## 阳光消耗
var sun_cost: int = 0
## 种下之后的冷却时间（秒）
var refresh_seconds: float = 0.0
## 卡面动画场景（R2GA 生成的 `PackedScene` 路径）
var source_scene: String = ""
## 卡面播放的完整动画名（`PeaShooterSingle_full_idle` 之类）
var thumbnail_animation: StringName = &""
## 来源植物定义（只读引用；模组卡可以没有）
var plant_def: PlantDef = null
## 模仿者复制的那张卡：非空 = 这是「模仿者卡」，`plant_id` 已经是被模仿的植物
var imitater_target: StringName = &""
## 模仿者复制出来的卡（卡面要洗淡、底板仍按普通卡画）
var is_imitater_copy := false
## 僵尸卡的卡面缩放 / 落点（原版 `DrawSeedPacket()` 的僵尸分支；植物卡不用）
var zombie_thumbnail_scale := 0.35
var zombie_thumbnail_offset := Vector2(-3.0, -7.0)
## 只在坚果保龄球的传送带上出现的卡（坚果 / 爆炸坚果 / 巨型坚果）：不进选卡池 / 卡槽
var bowling_only := false


## 是不是僵尸卡（我是僵尸的卡槽：点草坪放僵尸，不种植物）
func is_zombie() -> bool:
	return kind == Kind.ZOMBIE


## 从僵尸定义生成一张僵尸卡（我是僵尸专用）
##
## [param sun_cost] 原版 `Plant::GetSeedCost()` 的僵尸分支；[param scale] / [param offset]
## 是卡面缓存图（`ReanimatorCache::MakeCachedZombieFrame()`）套进 50x70 后的缩放与落点。
static func from_zombie_def(def: ZombieDef, sun_cost: int,
		scale: float = 0.35, offset: Vector2 = Vector2(-3.0, -7.0)) -> CardDef:
	var card := CardDef.new()
	if def == null:
		return card
	card.kind = Kind.ZOMBIE
	card.id = def.id
	card.zombie_id = def.id
	card.display_name = def.display_name
	card.sun_cost = sun_cost
	card.refresh_seconds = 0.0
	card.source_scene = def.scene_path
	card.thumbnail_animation = def.get_animation_name(ZombieDef.ROLE_IDLE)
	if card.thumbnail_animation == &"":
		card.thumbnail_animation = def.get_animation_name(ZombieDef.ROLE_WALK)
	card.zombie_thumbnail_scale = scale
	card.zombie_thumbnail_offset = offset
	return card


## 从植物定义生成卡片（卡 id 与植物 id 同源）
static func from_plant_def(def: PlantDef) -> CardDef:
	var card := CardDef.new()
	if def == null:
		return card
	card.id = def.id
	card.plant_id = def.id
	card.display_name = def.display_name
	card.sun_cost = def.sun_cost
	card.refresh_seconds = def.refresh_seconds
	card.source_scene = def.scene_path
	card.thumbnail_animation = _resolve_thumbnail_animation(def)
	card.plant_def = def
	card.bowling_only = def.is_bowling_only()
	return card


## 卡面定格在哪条动画：植物表 `card_pose` 点名的动作，没点名就是待机
##
## 原版卡面不是「植物当前状态」，而是 `ReanimatorCache` 挑好的一条定格（土豆地雷用
## `anim_armed`，因为它的待机只有一撮土；阳光菇用大形态 `anim_bigidle`）。点名了但这条
## 动作在这株植物上不存在时退回待机，别让卡面空着。
static func _resolve_thumbnail_animation(def: PlantDef) -> StringName:
	var pose := def.card_pose
	if pose != &"" and pose != PlantDef.ROLE_IDLE:
		var pose_anim := def.get_animation_name(pose)
		if pose_anim != &"":
			return pose_anim
		Log.warn("CardDef：%s 没有卡面动作 %s，退回待机"
			% [String(def.id), String(pose)])
	return def.get_animation_name(PlantDef.ROLE_IDLE)


## 升级植物（紫卡）：原版卡面换紫色底板，开局带 35 秒冷却
##
## 模仿者的复制卡不算紫卡：原版它的 `mPacketType` 仍是 `SEED_IMITATER`（普通底板），
## 只是卡面植物换成被模仿的那张、整张洗淡。
func is_upgrade() -> bool:
	return not is_imitater_copy and UPGRADE_PLANTS.has(plant_id)


## 开局自带的冷却（秒）；0 = 开局就能点
##
## 模仿者复制卡按**被模仿的那张**的规则算（原版 `SeedPacket::SetPacketType()` 用
## `mImitaterType` 查 `Plant::GetRefreshTime()`）。
func get_initial_cooldown() -> float:
	var source := imitater_target if is_imitater_copy else plant_id
	if UPGRADE_PLANTS.has(source):
		return UPGRADE_INITIAL
	if roundi(refresh_seconds * 100.0) == SHORT_REFRESH_TICKS:
		return SHORT_REFRESH_INITIAL
	return 0.0


## 造一张「模仿者复制卡」：卡面 / 价格 / 冷却全取被模仿的卡，只是 id 记成模仿者
##
## 原版 `SeedPacket` 拿 `mPacketType = SEED_IMITATER` + `mImitaterType` 两个字段画卡：
## 底板仍按普通卡，卡面植物换成 `mImitaterType` 并洗淡，价格 / 冷却也取它。
static func make_imitater_copy(target: CardDef) -> CardDef:
	if target == null or target.plant_id == &"":
		return null
	var card := CardDef.new()
	card.id = &"pvz:imitater"
	card.plant_id = target.plant_id
	card.display_name = target.display_name
	card.sun_cost = target.sun_cost
	card.refresh_seconds = target.refresh_seconds
	card.source_scene = target.source_scene
	card.thumbnail_animation = target.thumbnail_animation
	card.plant_def = target.plant_def
	card.imitater_target = target.plant_id
	card.is_imitater_copy = true
	return card


## 卡面底板样式：升级卡 1、普通卡 2（= `pak/images/seeds.png` 的帧号）
##
## 普通卡在 `SeedPacketWidget` 里会先试 2 倍图 `SeedPacket_Larger.png`（原版
## `IMAGE_SEEDPACKET_LARGER` 缩一半画），本 pak 没有升级卡的 2 倍图，仍用第 1 帧。
func get_packet_style() -> int:
	return 1 if is_upgrade() else 2


func is_valid() -> bool:
	return id != &"" and not display_name.is_empty()
