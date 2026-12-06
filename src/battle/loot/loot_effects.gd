class_name LootEffects
extends RefCounted
## 战利品这条线上的原版粒子（`.xml` → [TodParticle] 参数表）。
##
## 翻译了 `Coin::Collect()` 真正用到的两支：
##   · `PARTICLE_STARBURST`（`pak/particles/Starburst.xml`）—— 点开任何奖励都炸的一圈星；
##   · `PARTICLE_PRESENT_PICKUP`（`pak/particles/PresentPickup.xml`）—— 纸条在星爆之外再补一层
##     更大、更慢、往下掉的星（原版 `if (mType == COIN_NOTE)`）。
##
## `PARTICLE_AWARD_PICKUP_ARROW`（`AwardPickupArrow.xml`）不在这——它挂在这件战利品上跟着走，
## 由 [LootDrop] 自己画（柔光呼吸 + 下箭头 0→10→0），点开那一刻一起收掉。
## `PARTICLE_SEED_PACKET_PICKUP`（`SeedPacketPickup.xml`）还没接：它由 `IMAGE_ZombieHead` 拼一圈
## 螺旋上升的小头，本项目还没确认那张图的取图区域，先不硬上。
##
## 坐标：传给 [method burst] 的 `at` 是 **`UILayer` 的屏幕坐标**（战利品就在那一层）。

## 星爆贴图（`IMAGE_STAR40` / `IMAGE_AWARDRAYS_STAR`）
const STAR40_TEXTURE := "res://pak/particles/Star40.png"
const AWARD_STAR_TEXTURE := "res://pak/particles/AwardRays_star.png"


## 点开奖励的星爆（原版 `Coin::Collect()` 末尾那一发 `AddTodParticle(STARBURST)`）
static func burst(parent: Node, at: Vector2, z_index: int = 0) -> void:
	if parent == null:
		return
	for emitter: Dictionary in _emitters(z_index, false):
		TodParticle.spawn(parent, at, emitter)


## 纸条专用的第二层星（原版 `if (mType == COIN_NOTE) AddTodParticle(PRESENT_PICKUP)`）
static func present_pickup(parent: Node, at: Vector2, z_index: int = 0) -> void:
	if parent == null:
		return
	for emitter: Dictionary in _emitters(z_index, true):
		TodParticle.spawn(parent, at, emitter)


## 三个发射器：25 黄星 / 20 白蓝星 / 5 黄光芒星（`tint` = 原版 `ParticleRed/Green/Blue`）
##
## [param heavy] = `PresentPickup` 那支：更慢更大、往下沉（`Acceleration Y 5.0`）。
static func _emitters(z_index: int, heavy: bool) -> Array[Dictionary]:
	return [
		_emitter(STAR40_TEXTURE, 25, Color(1.0, 0.9, 0.2), z_index, heavy),
		_emitter(STAR40_TEXTURE, 20, Color(1.0, 1.0, 0.7), z_index, heavy),
		_emitter(AWARD_STAR_TEXTURE, 5, Color(1.0, 0.65, 0.0), z_index, heavy),
	]


## 一个发射器：两个 xml 的公共段 + 这一支的数量 / 颜色
static func _emitter(texture: String, count: int, tint: Color, z_index: int,
		heavy: bool) -> Dictionary:
	return {
		"texture": texture,
		"cols": 1,
		"rows": 1,
		"frames": 1,
		"count": count,
		"radius_min": 1.0,
		"radius_max": 50.0 if heavy else 75.0,
		"speed_min": 300.0 if heavy else 500.0,
		"speed_max": 600.0 if heavy else 1800.0,
		"duration": 50,
		"system_duration": 50,
		"scale_min": 0.2 if heavy else 0.1,
		"scale_max": 0.5 if heavy else 0.3,
		"random_angle": true,
		"friction_x": 0.05,
		"friction_y": 0.05,
		"accel_y": 5.0 if heavy else 0.5,
		"spin_min": -720.0,
		"spin_max": 720.0,
		"random_launch_spin": true,
		"alpha_fade_from": 0.8,
		"additive": true,
		"tint": tint,
		"z_index": z_index,
	}
