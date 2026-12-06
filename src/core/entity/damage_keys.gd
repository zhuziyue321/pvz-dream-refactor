class_name DamageKeys
extends RefCounted
## 伤害字典的键表 + 伤害类型注册表 + 读写小工具：一次伤害的**所有信息都装在同一个 Dictionary 里**。
##
## 为什么是字典而不是一个类：模组拿到的事件 payload 就是它，不用再认识第二个类型；
## 字段增删只改这张表，模组还能按同一套命名规则往字典里加自己的信息，不会撞键。
##
## 键规则与注册表一致（`ModId`）：`命名空间:名称`，核心一律 `pvz:`，模组用自己的模组 id 当命名空间
## （如 `example_mod:crit`）。业务代码只认这里的常量，不写字面量键。
##
## 键分三段：
##   · 输入：`pvz:entity` / `pvz:amount` / `pvz:requested` / `pvz:source` / `pvz:flags` /
##     `pvz:type`，以及**摊平的效果键**（`pvz:chill` / `pvz:freeze` / `pvz:butter` ...）
##     —— 模组（事件总线）与宿主（`_modify_damage()`）都可改；
##   · 结算：`pvz:absorbed` / `pvz:applied` / `pvz:health` / `pvz:maximum` —— 管线扣血后写，监听只读；
##   · 宿主私有：`pvz:hit_layers` —— `_modify_damage()` 写、`_on_damaged()` 读，不承诺给模组。
##
## 效果不再塞进 `pvz:effects` 子字典：一个效果就是字典里的一个顶层键，接收方直接 `has()`。
## 例外：取消位 `cancelled` 是**总线协议**（所有可取消事件共用），不是伤害信息，见 `ModEventBus.CANCEL_KEY`。

## 受伤实体（`Entity`；管线只从实体自己的 `take_damage(damage)` 进，归一化时强制写成宿主）
const ENTITY := &"pvz:entity"
## 当前伤害值（模组与宿主钩子都可改；<= 0 视为这一发无效）
const AMOUNT := &"pvz:amount"
## 进入管线时的原始值（只读参考）
const REQUESTED := &"pvz:requested"
## 直接来源对象：子弹 / 啃食的僵尸 / 爆炸物 / null（残血流失这类没有具体来源）
##
## 子弹的发射者不在这里 —— 那是 `Bullet.source`；本键只答「谁直接打的」。
const SOURCE := &"pvz:source"
## 伤害标记（`Entity.DamageFlag` 位标记；可改：模组可加「绕过护盾」等）
const FLAGS := &"pvz:flags"
## 伤害类型 id，取值见下方 `TYPE_*` / `TYPES`（给模组 / 宿主判断用，结算本身只看 `FLAGS`）
const TYPE := &"pvz:type"


#region 伤害类型（`pvz:type` 的取值）
## 核心伤害类型：名称照 `stabledecompile-master` 的原始标识符 —— 去掉 `DAMAGE_` 前缀，
## 方法名取核心动词转小写（`ApplyChill` → `chill`、`DoSquashDamage` → `squash`、`EatPlant` → `eat`），
## 全部按 `pvz:名称` 注册；模组可直接用 `<模组 id>:<名称>` 加新类型，不强制登记。
const TYPE_NORMAL := &"pvz:normal"      ## 普通平伤（豌豆 / 子弹 / 撞击）
const TYPE_BURN := &"pvz:burn"          ## 灰烬：原版 `ApplyBurn()` / `Charred`（烧成炭黑，不留尸）
const TYPE_PIERCE := &"pvz:pierce"      ## 穿透：原版 `PROJECTILE_PIERCE_SPIKE` / `mPiercedZombies`
const TYPE_CHILL := &"pvz:chill"        ## 减速：原版 `ApplyChill()` / `mChilledCounter`
const TYPE_FREEZE := &"pvz:freeze"      ## 冻结：原版 `DAMAGE_FREEZE`
const TYPE_BUTTER := &"pvz:butter"      ## 黄油：原版 `ApplyButter()` / `mButteredCounter`
const TYPE_SPIKE := &"pvz:spike"        ## 地刺类：原版 `DAMAGE_SPIKE`
const TYPE_SQUISH := &"pvz:squish"      ## 碾压：原版 `Squish()` / `CheckSquish()` / `SquishAllInSquare()`
const TYPE_SQUASH := &"pvz:squash"      ## 砸击：原版 `DoSquashDamage()` / `UpdateSquash()`
const TYPE_EAT := &"pvz:eat"            ## 啃食：原版 `EatPlant()` / `DAMAGE_PER_EAT`
const TYPE_EXPLOSION := &"pvz:explosion" ## 爆炸（樱桃 / 地雷 / 西瓜 / 保龄球）
const TYPE_FIRE := &"pvz:fire"          ## 火焰（火豌豆）：原版 `PROJECTILE_FIREBALL`
const TYPE_LOSS := &"pvz:loss"          ## 流失 / 处决（掉头残血、无头撞线；本项目扩展）

## 核心类型注册表：id → 中文名（调试 / 日志用；模组类型不在表里也能正常进管线）
const TYPES := {
	TYPE_NORMAL: "普通",
	TYPE_BURN: "灰烬",
	TYPE_PIERCE: "穿透",
	TYPE_CHILL: "减速",
	TYPE_FREEZE: "冻结",
	TYPE_BUTTER: "黄油",
	TYPE_SPIKE: "地刺",
	TYPE_SQUISH: "碾压",
	TYPE_SQUASH: "砸击",
	TYPE_EAT: "啃食",
	TYPE_EXPLOSION: "爆炸",
	TYPE_FIRE: "火焰",
	TYPE_LOSS: "流失",
}
#endregion


#region 附加效果（顶层键，值是参数；目前统一按“秒”）
## 减速：原版 `ApplyChill()` / `mChilledCounter`，值 = 持续秒数
const CHILL := &"pvz:chill"
## 冻结：原版 `DAMAGE_FREEZE`，值 = 持续秒数
const FREEZE := &"pvz:freeze"
## 黄油：原版 `ApplyButter()` / `mButteredCounter`，值 = 持续秒数
const BUTTER := &"pvz:butter"
#endregion


## 被护盾 / 无敌吃掉、没落到血量上的量（结算后由管线写）
const ABSORBED := &"pvz:absorbed"
## 真正扣到血量上的量（结算后由管线写）
const APPLIED := &"pvz:applied"
## 结算后剩余血量 / 血量上限（由管线写）
const HEALTH := &"pvz:health"
const MAXIMUM := &"pvz:maximum"
## 宿主私有的命中层便签（`shield` / `helm`，照原版 `mShieldType` / `mHelmType`），不承诺给模组
const HIT_LAYERS := &"pvz:hit_layers"


## 建一本伤害字典：输入键都填好，`pvz:entity` 留给 `take_damage()` 进管线时补
##
## [param effects] 附加效果，**直接摊进顶层**（键用 `DamageKeys.CHILL` 这类，如
## `{DamageKeys.CHILL: 10.0}`）；与核心键重名时以核心键为准。
static func create(amount: int, source: Node = null, flags: int = 0,
		damage_type: StringName = TYPE_NORMAL,
		effects: Dictionary = {}) -> Dictionary:
	var damage := effects.duplicate()
	damage[AMOUNT] = amount
	damage[REQUESTED] = amount
	damage[SOURCE] = source
	damage[FLAGS] = flags
	damage[TYPE] = damage_type
	return damage


## 补齐缺失的核心输入键（`DamageKeys.create()` 或模组自建字典进 `take_damage()` 时用）；
## `ENTITY` 永远写成宿主
##
## 字典可被复用：`REQUESTED` 每次都重置为这次进管线的 `AMOUNT`，上一轮的结算键 / 命中层清掉。
static func normalize(damage: Dictionary, host: Entity) -> void:
	damage[ENTITY] = host
	damage[REQUESTED] = int(damage.get(AMOUNT, 0))
	damage.erase(ABSORBED)
	damage.erase(APPLIED)
	damage.erase(HEALTH)
	damage.erase(MAXIMUM)
	damage.erase(HIT_LAYERS)
	if not damage.has(SOURCE):
		damage[SOURCE] = null
	if not damage.has(FLAGS):
		damage[FLAGS] = 0
	if not damage.has(TYPE):
		damage[TYPE] = TYPE_NORMAL


## 当前伤害值（键缺失按 0）
static func amount(damage: Dictionary) -> int:
	return int(damage.get(AMOUNT, 0))


## 是否带某个 `Entity.DamageFlag`
static func has_flag(damage: Dictionary, flag: int) -> bool:
	return (int(damage.get(FLAGS, 0)) & flag) != 0


## 是否登记过的核心类型（模组自建类型返回 false，但不影响使用）
static func is_known_type(damage_type: StringName) -> bool:
	return TYPES.has(damage_type)


## 类型的中文名（未登记的类型直接回显 id，便于日志排查）
static func type_name(damage_type: StringName) -> String:
	return TYPES.get(damage_type, String(damage_type))


## 取秒数型效果（`CHILL` / `FREEZE` / `BUTTER`）；缺省或类型不对时给 fallback
static func effect_seconds(damage: Dictionary, key: StringName, fallback: float = 0.0) -> float:
	var value: Variant = damage.get(key)
	if value is float or value is int:
		return float(value)
	return fallback


## 宿主记一条命中层（`_modify_damage()` 里用）
static func add_hit_layer(damage: Dictionary, layer: StringName) -> void:
	var layers: Variant = damage.get(HIT_LAYERS)
	if not (layers is Array):
		layers = []
		damage[HIT_LAYERS] = layers
	(layers as Array).append(layer)


## 这一发是否打过某个命中层（`_on_damaged()` 里用）
static func has_hit_layer(damage: Dictionary, layer: StringName) -> bool:
	var layers: Variant = damage.get(HIT_LAYERS)
	return layers is Array and (layers as Array).has(layer)
