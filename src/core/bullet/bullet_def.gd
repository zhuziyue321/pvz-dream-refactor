extends RefCounted
class_name BulletDef
## 一种子弹 / 投掷物的静态定义：`bullet` 注册表里登记的值。
##
## 只放数据：外观（贴图 / R2GA 动画场景）、伤害、运动类型与参数、生命周期、效果标记。
## 运行时的位移 / 旋转 / 命中 / 阵营结算都在 `Bullet`（`extends Entity`）里。
##
## ⚠️ `speed` / `spin_*` / 抛物线的初速与加速度都是**原版每 tick**口径（100 tick/s），
##    `Bullet` 运行时乘 100 换成 px/s，别在这里提前换算。

## 运动类型（照原版 `ProjectileMotion`）
const MOTION_STRAIGHT := &"straight"
const MOTION_LOBBED := &"lobbed"
const MOTION_THREEPEATER := &"threepeater"
const MOTION_PUFF := &"puff"
const MOTION_BACKWARDS := &"backwards"
const MOTION_STAR := &"star"
const MOTION_HOMING := &"homing"
## 玉米加农炮：从炮口飞到目标点（1.2 秒弧线），落地按 115 半径结算 1800 伤害
const MOTION_COB := &"cob"

## 带命名空间的 id（`pvz:pea`）
var id: StringName = &""
## 显示名（中文）
var display_name: String = ""
## 原版 `mDamage`
var damage: int = 0
## 运动类型
var motion: StringName = MOTION_STRAIGHT
## 水平速度（px/tick，正数向右）
var speed_per_tick: float = 3.33
## 初始旋转（度，正 = 顺时针）
var rotation_deg: float = 0.0
## 每 tick 自转区间（度/tick；实例在区间内取随机）
var spin_min: float = 0.0
var spin_max: float = 0.0
## 贴图缩放（原版 `aScaleX/aScaleY`）
var scale_factor: float = 1.0
## 出场时的缩放（原版孢子 0.3 → 1.0）；<= 0 = 不渐变
var scale_from: float = 0.0
## 从 `scale_from` 长到 `scale_factor` 的秒数（原版孢子 30 tick）
var scale_ramp: float = 0.0
## 拖尾粒子参数表（原版 `AttachParticle()` 的 `PARTICLE_*`）；空 = 没有拖尾
var trail: Dictionary = {}
## 拖尾相对弹体原点的偏移（原版 `AttachParticle(..., 13, 13)`）
var trail_offset: Vector2 = Vector2.ZERO
## 子弹自己的场景（`res://src/core/bullet/scenes/<id>.tscn`），注册表按它实例化
var scene_path: String = ""
## 静态贴图（`res://`）；与 `reanim_path` 二选一
var texture_path: String = ""
## R2GA 动画场景（`res://`）；火豌豆 / 孢子用
var reanim_path: String = ""
## 动画场景里要播的动画名（`ALL_ANIMS` / `Puff_puff`）
var animation: StringName = &""
## 动画场景相对子弹原点的偏移（原版 SetPosition 的 -25/-25）
var reanim_offset: Vector2 = Vector2.ZERO
## 抛物线初速（px/tick，`mVelZ`；默认 -7）
var lob_vz: float = -7.0
## 抛物线加速度（px/tick²，`mAccZ`；默认 0.115）
var lob_acc: float = 0.115
## 抛物线落地的「可命中高度」（px，`mPosZ` 超过它才允许撞僵尸；原版按弹种 -30 ~ -35）
var lob_min_z: float = -30.0
## 抛物线「过地面」的深度（px，`mPosZ` 超过它就收场；原版 80）
##
## 僵尸投石车的篮球从屋顶高处往低处的植物砸，落点比出膛点低 200+ px，
## 所以这个弹种要单独放宽（见 `bullet_data.gd` 的 `pvz:basketball`）。
var lob_ground_z: float = 80.0
## 存活秒数（0 = 不自动过期）
var lifetime: float = 0.0
## 杨桃的 5 个发射角度（度）
var star_angles: PackedFloat32Array = PackedFloat32Array()
## 效果标记：`splash` / `chills` / `burns` / `stuns` / `butters` / `pierces` / `hits_plants`
var flags: Dictionary = {}
## 伤害范围位（`DamageRangeFlags`）：哪些状态的僵尸吃这一发（原版 `Projectile::GetDamageFlags()`）
##
## 豌豆 / 寒冰 / 双发是 `DAMAGES_GROUND`（1）—— 打不到腾空的撑杆跳、钻地、气球；
## 没写走 `ALL`（还没接的特殊位移交给 `Zombie.effected_by_damage()` 兜）。
var damage_flags: int = DamageRangeFlags.ALL


static func from_dict(data: Dictionary) -> BulletDef:
	var def := BulletDef.new()
	def.id = StringName(data.get("id", ""))
	def.display_name = String(data.get("name", ""))
	def.damage = int(data.get("damage", 0))
	def.motion = StringName(data.get("motion", "straight"))
	def.speed_per_tick = float(data.get("speed", 3.33))
	def.rotation_deg = float(data.get("rotation", 0.0))
	def.spin_min = float(data.get("spin_min", 0.0))
	def.spin_max = float(data.get("spin_max", 0.0))
	def.scale_factor = float(data.get("scale", 1.0))
	def.scale_from = float(data.get("scale_from", 0.0))
	def.scale_ramp = float(data.get("scale_ramp", 0.0))
	var trail_data: Variant = data.get("trail", {})
	if trail_data is Dictionary:
		def.trail = (trail_data as Dictionary).duplicate()
	var trail_at: Variant = data.get("trail_offset", [])
	if trail_at is Array and (trail_at as Array).size() >= 2:
		def.trail_offset = Vector2(float(trail_at[0]), float(trail_at[1]))
	def.scene_path = String(data.get("scene", ""))
	def.texture_path = String(data.get("texture", ""))
	def.reanim_path = String(data.get("reanim", ""))
	def.animation = StringName(data.get("animation", ""))
	var offset: Variant = data.get("reanim_offset", [])
	if offset is Array and (offset as Array).size() >= 2:
		def.reanim_offset = Vector2(float(offset[0]), float(offset[1]))
	def.lob_vz = float(data.get("lob_vz", -7.0))
	def.lob_acc = float(data.get("lob_acc", 0.115))
	def.lob_min_z = float(data.get("lob_min_z", -30.0))
	def.lob_ground_z = float(data.get("lob_ground_z", 80.0))
	def.lifetime = float(data.get("lifetime", 0.0))
	var angles: Variant = data.get("star_angles", [])
	if angles is Array:
		for angle: Variant in angles:
			def.star_angles.append(float(angle))
	var raw_flags: Variant = data.get("flags", {})
	if raw_flags is Dictionary:
		def.flags = (raw_flags as Dictionary).duplicate()
	def.damage_flags = int(data.get("damage_flags", DamageRangeFlags.ALL))
	return def


## 每 tick 自转角度（区间内随机，区间相同就是定值）
func spin_per_tick() -> float:
	if is_equal_approx(spin_min, spin_max):
		return spin_min
	return randf_range(spin_min, spin_max)


func is_splash() -> bool:
	return bool(flags.get(&"splash", false))


func chills() -> bool:
	return bool(flags.get(&"chills", false))


func burns() -> bool:
	return bool(flags.get(&"burns", false))


func stuns() -> bool:
	return bool(flags.get(&"stuns", false))


func butters() -> bool:
	return bool(flags.get(&"butters", false))


func pierces() -> bool:
	return bool(flags.get(&"pierces", false))


func hits_plants() -> bool:
	return bool(flags.get(&"hits_plants", false))


func get_stats() -> Dictionary:
	return {
		"id": String(id),
		"name": display_name,
		"damage": damage,
		"motion": String(motion),
		"uses_reanim": reanim_path != "",
	}
