class_name BossParticles
extends RefCounted
## 僵王专用的一次性粒子（原版 `BossExplosion.xml` / `Fireball_Trail.xml`）。
##
## 参数逐项照 `pak/particles/*.xml`（贴图、帧数、秒数都不另做美术）；`.xml` 里的量是
## 「每 tick」口径（100 tick/秒），各键含义与换算见 [TodParticle] 文件头。
##
## 两个用途：
##   · [method explode]：`BossStartDeath()` 那一发大爆炸（原版 `PARTICLE_BOSS_EXPLOSION`，
##     板坐标 `(700, 150)`、渲染层 400000 压在最上）；
##   · [method ground_mark] / [method embers]：火球 / 冰球滚动时的地面碎石与火星
##     （原版 `Fireball_Trail.xml` 挂在球 reanim 上的两个发射器）。
##
## 原版 `BossExplosion.xml` 还有一支 `Flash`（全屏白闪 + 橙红染色），本作没有整屏着色通道，
## 只做前四个发射器。

## 原版渲染层 400000：压在僵王（4000）之上、胜利白场（4095）之下
const TOP_Z_INDEX := 4090
## 原版 `PARTICLE_BOSS_EXPLOSION` 的摆放点（板坐标，`BossStartDeath()` 里写死）
const EXPLOSION_AT := Vector2(700.0, 150.0)

## `BossExplosion.xml` 的 `Parts`：1~3 块机甲碎片，盒状撒在 ±35 px 内，抛 600 px/s 后下坠
const EXPLOSION_PARTS := {
	"texture": "res://pak/particles/Zomboss_particles.png",
	"cols": 5,
	"frames": 5,
	"count_min": 1,
	"count_max": 3,
	"box_x": [-35.0, 35.0],
	"box_y": [0.0, 0.0],
	"duration_min": 80.0,
	"duration_max": 80.0,
	"system_duration": 100,
	"alpha_fade_from": 0.9,
	"angle_min": 130.0,
	"angle_max": 200.0,
	"speed_min": 600.0,
	"speed_max": 600.0,
	"accel_y": 13.0,
	"scale_start_min": 0.7,
	"scale_start_max": 0.9,
	"scale_min": 0.7,
	"scale_max": 0.9,
	"spin_min": -720.0,
	"spin_max": 720.0,
	"random_launch_spin": true,
	"z_index": TOP_Z_INDEX,
}

## `BossExplosion1`：半透明大亮斑，50 tick 内从 0.7~0.9 涨到 1 倍并淡出
const EXPLOSION_CORE_1 := {
	"texture": "res://pak/particles/BossExplosion1.png",
	"count": 1,
	"duration": 50.0,
	"system_duration": 50,
	"alpha_track": [[0.5, 0.0], [0.0, 0.5]],
	"scale_start_min": 0.7,
	"scale_start_max": 0.9,
	"scale_min": 1.0,
	"scale_max": 1.0,
	"scale_ramp_ticks": 25.0,
	"z_index": TOP_Z_INDEX,
}

## `BossExplosion2`：实心亮斑，80% 寿命后才淡
const EXPLOSION_CORE_2 := {
	"texture": "res://pak/particles/BossExplosion2.png",
	"count": 1,
	"duration": 50.0,
	"system_duration": 50,
	"alpha_track": [[1.0, 0.0], [0.0, 0.8]],
	"scale_start_min": 0.7,
	"scale_start_max": 0.8,
	"scale_min": 0.85,
	"scale_max": 0.85,
	"scale_ramp_ticks": 15.0,
	"z_index": TOP_Z_INDEX,
}

## `BossExplosion3`：先淡入再淡出，边转边涨
const EXPLOSION_CORE_3 := {
	"texture": "res://pak/particles/BossExplosion3.png",
	"count": 1,
	"duration": 50.0,
	"system_duration": 50,
	"alpha_track": [[0.0, 0.0], [1.0, 0.3], [0.0, 0.8]],
	"scale_start_min": 0.5,
	"scale_start_max": 0.7,
	"scale_min": 0.7,
	"scale_max": 0.9,
	"spin_min": -20.0,
	"spin_max": 20.0,
	"z_index": TOP_Z_INDEX,
}

## `Fireball_Trail.xml` 的 `ground`：球滚过留下的碎石（1 块，5~6 秒才消失）
const FIRE_GROUND_MARK := {
	"texture": "res://pak/particles/Zombie_boss_fireball_groundparticles.png",
	"cols": 4,
	"frames": 4,
	"count": 1,
	"duration_min": 500.0,
	"duration_max": 600.0,
	"system_duration": 600,
	"alpha_track": [[0.0, 0.0], [1.0, 0.05], [0.0, 0.95]],
	"scale_start_min": 0.1,
	"scale_start_max": 0.1,
	"scale_min": 0.5,
	"scale_max": 1.1,
	"scale_ramp_ticks": 100.0,
}

## 冰球的地面碎冰：同一套参数，换 `iceball` 的 4 帧贴图
const ICE_GROUND_MARK := {
	"texture": "res://pak/particles/Zombie_boss_iceball_groundparticles.png",
	"cols": 4,
	"frames": 4,
	"count": 1,
	"duration_min": 500.0,
	"duration_max": 600.0,
	"system_duration": 600,
	"alpha_track": [[0.0, 0.0], [1.0, 0.05], [0.0, 0.95]],
	"scale_start_min": 0.1,
	"scale_start_max": 0.1,
	"scale_min": 0.5,
	"scale_max": 1.1,
	"scale_ramp_ticks": 100.0,
}

## `Fireball_Trail.xml` 的 `embers`：加色火星，圆发射器 0~30 px、120°~240° 甩出
const FIRE_EMBERS := {
	"texture": "res://pak/particles/Zombie_boss_fireball_additiveparticle.png",
	"count": 1,
	"duration_min": 10.0,
	"duration_max": 40.0,
	"system_duration": 40,
	"alpha_fade_from": 0.8,
	"radius_min": 0.0,
	"radius_max": 30.0,
	"angle_min": 120.0,
	"angle_max": 240.0,
	"speed_min": 15.0,
	"speed_max": 60.0,
	"scale_start_min": 0.2,
	"scale_start_max": 0.7,
	"scale_min": 0.2,
	"scale_max": 0.7,
	"friction_x": 0.1,
	"additive": true,
	"tint": Color(1.0, 0.75, 0.3),
}

## 冰球的火星：原版用冰球自己的 6 帧小冰晶贴图，非加色
const ICE_EMBERS := {
	"texture": "res://pak/particles/Zombie_boss_iceball_particles.png",
	"cols": 6,
	"frames": 6,
	"count": 1,
	"duration_min": 10.0,
	"duration_max": 40.0,
	"system_duration": 40,
	"alpha_fade_from": 0.8,
	"radius_min": 0.0,
	"radius_max": 30.0,
	"angle_min": 120.0,
	"angle_max": 240.0,
	"speed_min": 15.0,
	"speed_max": 60.0,
	"scale_start_min": 0.15,
	"scale_start_max": 0.3,
	"scale_min": 0.15,
	"scale_max": 0.3,
	"tint": Color(0.75, 0.9, 1.0),
}


## 死亡那一发：四个发射器同点起（原版一个 `BossExplosion.xml` 就是四支一起播）
static func explode(parent: Node, at: Vector2) -> void:
	if parent == null:
		return
	for definition: Dictionary in [
			EXPLOSION_PARTS, EXPLOSION_CORE_1, EXPLOSION_CORE_2, EXPLOSION_CORE_3]:
		TodParticle.spawn(parent, at, definition)


## 球滚过的一块地面碎石 / 碎冰
static func ground_mark(parent: Node, at: Vector2, fire: bool) -> void:
	TodParticle.spawn(parent, at, FIRE_GROUND_MARK if fire else ICE_GROUND_MARK)


## 球身上甩出的一小撮火星 / 冰晶
static func embers(parent: Node, at: Vector2, fire: bool) -> void:
	TodParticle.spawn(parent, at, FIRE_EMBERS if fire else ICE_EMBERS)
