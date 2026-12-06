class_name LootEffects
extends RefCounted
## 战利品这条线上的原版粒子（`.xml` → [TodParticle] 参数表）。
##
## 翻译了 `Coin::Collect()` 真正用到的三支：
##   · `PARTICLE_STARBURST`（`pak/particles/Starburst.xml`）—— 点开任何奖励都炸的一圈星；
##   · `PARTICLE_PRESENT_PICKUP`（`pak/particles/PresentPickup.xml`）—— 纸条在星爆之外再补一层
##     更大、更慢、往下掉的星（原版 `if (mType == COIN_NOTE)`）；
##   · `PARTICLE_SEED_PACKET_PICKUP`（`pak/particles/SeedPacketPickup.xml`）—— 除纸条外的奖励
##     （钱袋 / 奖杯 / 向日葵 / 铁铲 / 种子包…）都会从中心喷出一圈**半尺寸小僵尸头**，
##     往外飞 2 秒（原版 `else if (mType != COIN_NOTE) AddTodParticle(SEED_PACKET_PICKUP)`）。
##
## `PARTICLE_AWARD_PICKUP_ARROW`（`AwardPickupArrow.xml`）不在这——它挂在这件战利品上跟着走，
## 由 [LootDrop] 自己画（柔光呼吸 + 下箭头 0→10→0），点开那一刻一起收掉。
##
## 坐标：传给各方法的 `at` 是 **`UILayer` 的屏幕坐标**（战利品就在那一层）。

## 星爆贴图（`IMAGE_STAR40` / `IMAGE_AWARDRAYS_STAR`）
const STAR40_TEXTURE := "res://pak/particles/Star40.png"
const AWARD_STAR_TEXTURE := "res://pak/particles/AwardRays_star.png"
## 种子包拾取那一圈小僵尸头（`IMAGE_ZombieHead` = `particles/ZombieHead.png`，64x61 单帧）
const ZOMBIE_HEAD_TEXTURE := "res://pak/particles/ZombieHead.png"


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


## 除纸条外的奖励：中心喷一圈半尺寸小僵尸头
## （原版 `else if (!aIsEndlessAward) AddTodParticle(SEED_PACKET_PICKUP)`，挂在奖励中心、`renderOrder - 1`）
##
## 两支发射器只差颜色与出场节奏：黄绿头（15→30→45 个）先出，纯白头（第 10 tick 起 0→11→27→42）
## 跟着补；每颗 120 tick 寿命、离中心 40 px 起、向外飞到 ~340 px，整支 200 tick。
static func seed_packet_pickup(parent: Node, at: Vector2, z_index: int = 0) -> void:
	if parent == null:
		return
	## 第一支：`SpawnMinActive 15,0 15,20 30,20 30,40 45,40`（黄绿头）
	TodParticle.spawn(parent, at, _zombie_heads(z_index, Color(0.9, 0.9, 0.7),
		[[15, 0], [15, 20], [30, 20], [30, 40], [45, 40]]))
	## 第二支：`SpawnMinActive 0,10 11,10 11,30 27,30 27,50 42,50`（纯白头，晚 10 tick 起）
	TodParticle.spawn(parent, at, _zombie_heads(z_index, Color(0.9, 0.9, 0.9),
		[[0, 10], [11, 10], [11, 30], [27, 30], [27, 50], [42, 50]]))


## 一支僵尸头发射器：`SeedPacketPickup.xml` 的公共段
static func _zombie_heads(z_index: int, tint: Color, track: Array) -> Dictionary:
	return {
		"texture": ZOMBIE_HEAD_TEXTURE,
		"cols": 1,
		"rows": 1,
		"frames": 1,
		"count": 0,
		"spawn_min_active": track,
		"radius_min": 40.0,
		"radius_max": 40.0,
		"speed_min": 250.0,
		"speed_max": 250.0,
		"duration": 120,
		"system_duration": 200,
		## `ParticleScale .5 EaseIn 5`：0 → 0.5 在 5 tick 内长起来
		"scale_start_min": 0.0,
		"scale_start_max": 0.0,
		"scale_min": 0.5,
		"scale_max": 0.5,
		"scale_ramp_ticks": 5,
		"even_spacing": 45,
		## `ParticleAlpha 0 1,20 1,90 0`
		"particle_alpha_fade_in": 20,
		"particle_alpha_fade_from": 0.75,
		## `SystemAlpha 1,80 0`
		"alpha_fade_from": 0.4,
		"tint": tint,
		"z_index": z_index,
	}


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
