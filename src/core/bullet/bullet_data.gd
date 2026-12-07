extends RefCounted
class_name BulletData
## 全部子弹 / 投掷物的静态数据表（`bullet` 注册表的登记源）。
##
## 数据来源：原版 `Lawn/Projectile.cpp`：
##   · `gProjectileDefinition[]` —— 伤害；
##   · `Projectile::ProjectileInitialize()` —— 初始旋转 / 自转速度 / 缩放 / 特效；
##   · `Projectile::UpdateNormalMotion()` —— 每 tick 速度（原版 100 tick/s，这里存**每 tick**值，
##     运行时乘 100 换成 px/s）；
##   · `Projectile::Draw()` —— 贴图 id，再到 `pak/properties/resources.xml` 查实际文件。
##
## 每颗子弹都有自己的 `.tscn`（`src/core/bullet/scenes/<id>.tscn`）：
## 场景里预置 `Sprite`（静态贴图）或 `Animator`（`ReanimAnimator`），注册表按 `scene` 实例化。
## 表现分两种：
##   · `texture` —— 静态贴图（豌豆 / 西瓜 / 玉米 / 篮球 / 星星 …），旋转与缩放照原版；
##   · `reanim` —— 用 R2GA 从 `pak/reanim/*.reanim` 转出来的动画场景（火豌豆 / 孢子）。
##
## ⚠️ 这张表是**登记顺序**，不要按字母重排。
## ⚠️ 条件编译里的 `PROJECTILE_PIERCE_SPIKE` / `LETTUCE` / `BEE` 不在 pak 里，不登记。

const BULLETS: Array[Dictionary] = [
	{
		"id": &"pvz:pea",
		"scene": "res://src/core/bullet/scenes/pea.tscn",
		"name": "豌豆",
		"damage": 20,
		"motion": &"straight",
		"speed": 3.33,
		"texture": "res://pak/images/ProjectilePea.png",
		"flags": {},
		"damage_flags": 1,              ## 原版 `DAMAGES_GROUND`：打不到腾空 / 钻地 / 气球
	},
	{
		"id": &"pvz:snowpea",
		"scene": "res://src/core/bullet/scenes/snowpea.tscn",
		"name": "寒冰豌豆",
		"damage": 20,
		"motion": &"straight",
		"speed": 3.33,
		"texture": "res://pak/images/ProjectileSnowPea.png",
		"flags": {"chills": true},
		"damage_flags": 1,
	},
	{
		"id": &"pvz:cabbage",
		"scene": "res://src/core/bullet/scenes/cabbage.tscn",
		"name": "卷心菜",
		"damage": 40,
		"motion": &"lobbed",
		"speed": 5.6,
		"scale": 1.6,
		"rotation": -50.4,
		"spin_min": -0.08,
		"spin_max": -0.02,
		"lob_min_z": -30.0,
		"texture": "res://pak/reanim/Cabbagepult_cabbage.png",
		## 原版 `IsSplashDamage()` 只认西瓜 / 冰西瓜 / 火球，卷心菜是单体
		"flags": {},
		## 原版 `GetDamageRangeFlags()` 投手分支：GROUND | SUBMERGED | DOG（13）
		"damage_flags": 13,
	},
	{
		"id": &"pvz:melon",
		"scene": "res://src/core/bullet/scenes/melon.tscn",
		"name": "西瓜",
		"damage": 80,
		"motion": &"lobbed",
		"speed": 5.6,
		"scale": 1.6,
		"rotation": -72.0,
		"spin_min": -0.08,
		"spin_max": -0.02,
		"lob_min_z": -35.0,
		"texture": "res://pak/reanim/Melonpult_melon.png",
		"flags": {"splash": true},
		"damage_flags": 13,
	},
	{
		"id": &"pvz:puff",
		"scene": "res://src/core/bullet/scenes/puff.tscn",
		"name": "孢子",
		"damage": 20,
		"motion": &"puff",
		"speed": 3.33,
		## 原版 `Projectile::Draw()` 的 `PROJECTILE_PUFF` 分支：静态图
		## `IMAGE_PUFFSHROOM_PUFF1`，出场 30 tick 内从 0.3 线性放到 1.0
		## （`TodAnimateCurveFloat(0, 30, mProjectileAge, 0.3, 1.0, LINEAR)`）
		"texture": "res://pak/particles/PuffShroom_puff1.png",
		"scale_from": 0.3,
		"scale_ramp": 0.3,
		## 原版构造函数里 `AttachParticle(..., mPosX + 13, mPosY + 13, PARTICLE_PUFFSHROOM_TRAIL)`
		"trail": {
			"texture": "res://pak/particles/PuffShroom_puff2.png",
			"spawn_rate": 20.0,
			"duration_min": 20.0,
			"duration_max": 20.0,
			"system_duration": 20,
			"radius_min": 0.0,
			"radius_max": 10.0,
			"speed_min": 10.0,
			"speed_max": 10.0,
			"accel_y": 5.0,
			"random_launch_spin": true,
			"spin_min": -600.0,
			"spin_max": 600.0,
			"scale_track": [[0.3, 0.0, "linear"], [1.0, 0.1], [1.0, 0.7], [0.0, 1.0]],
			"alpha_track": [[1.0, 0.0, "linear"], [1.0, 0.4], [0.0, 0.8]],
		},
		"trail_offset": [13.0, 13.0],
		## 原版 `Projectile::CheckForCollision()`：`MOTION_PUFF` 到 75 tick 就消失（3.33 px/tick ≈ 3 格）
		"lifetime": 0.75,
		"flags": {},
		## 原版 `GetDamageRangeFlags()` 蘑菇分支：GROUND | SUBMERGED | DOG（9）
		"damage_flags": 9,
	},
	{
		"id": &"pvz:wintermelon",
		"scene": "res://src/core/bullet/scenes/wintermelon.tscn",
		"name": "冰西瓜",
		"damage": 80,
		"motion": &"lobbed",
		"speed": 5.6,
		"scale": 1.6,
		"rotation": -72.0,
		"spin_min": -0.08,
		"spin_max": -0.02,
		"lob_min_z": -35.0,
		"texture": "res://pak/reanim/WinterMelon_projectile.png",
		"flags": {"splash": true, "chills": true},
		"damage_flags": 13,
	},
	{
		"id": &"pvz:fireball",
		"scene": "res://src/core/bullet/scenes/fireball.tscn",
		"name": "火豌豆",
		"damage": 40,
		"motion": &"straight",
		"speed": 3.33,
		"reanim": "res://assets/reanim/projectiles/firepea/FirePea.tscn",
		"animation": &"ALL_ANIMS",
		## 原版 AddReanimation(0,0) 后 SetPosition(mPosX - 25, mPosY - 25)
		"reanim_offset": [-25.0, -25.0],
		"flags": {"splash": true, "burns": true},
		## 原版火豌豆按豌豆算：`DAMAGES_GROUND`（1）
		"damage_flags": 1,
	},
	{
		"id": &"pvz:star",
		"scene": "res://src/core/bullet/scenes/star.tscn",
		"name": "星星",
		"damage": 20,
		"motion": &"star",
		"speed": 3.33,
		"spin_min": 0.05,
		"spin_max": 0.1,
		"texture": "res://pak/images/Projectile_star.png",
		## 杨桃一次发 5 颗：左 / 下 / 上 / 右下 30° / 右上 30°；命中一颗就收场（原版不穿透）
		"star_angles": [180.0, 90.0, -90.0, 30.0, -30.0],
		"flags": {},
		"damage_flags": 1,
	},
	{
		"id": &"pvz:spike",
		"scene": "res://src/core/bullet/scenes/spike.tscn",
		"name": "尖刺",
		"damage": 20,
		"motion": &"straight",
		"speed": 3.33,
		"texture": "res://pak/images/ProjectileCactus.png",
		"flags": {},
	},
	{
		"id": &"pvz:cattail_spike",
		"scene": "res://src/core/bullet/scenes/cattail_spike.tscn",
		"name": "猫尾草尖刺",
		## 原版 `PROJECTILE_SPIKE` 的 `MOTION_HOMING`：3.33 px/tick 追踪，贴图 `Cattail_spike`
		"damage": 20,
		"motion": &"homing",
		"speed": 3.33,
		"texture": "res://pak/reanim/Cattail_spike.png",
		"flags": {},
		## 原版香蒲 `GetDamageRangeFlags()` = 11：地面 / 空中 / 狗
		"damage_flags": 11,
	},
	{
		"id": &"pvz:basketball",
		"scene": "res://src/core/bullet/scenes/basketball.tscn",
		"name": "篮球",
		"damage": 75,
		"motion": &"lobbed",
		"speed": 5.6,
		"scale": 1.1,
		"spin_min": 0.05,
		"spin_max": 0.1,
		## 从屋顶车顶往低处植物砸，落点比出膛低 200+ px：入地门限放宽到 400
		"lob_ground_z": 400.0,
		"texture": "res://pak/reanim/Zombie_catapult_basketball.png",
		## 僵尸投掷物：只打植物（`BulletCollision` 走植物那一条链路）
		"flags": {&"hits_plants": true},
	},
	{
		"id": &"pvz:kernel",
		"scene": "res://src/core/bullet/scenes/kernel.tscn",
		"name": "玉米粒",
		"damage": 20,
		"motion": &"lobbed",
		"speed": 5.6,
		"scale": 1.6,
		"spin_min": -0.2,
		"spin_max": -0.08,
		"lob_min_z": -30.0,
		"texture": "res://pak/reanim/Cornpult_kernal.png",
		## 玉米粒只是 20 点平伤；黄油才是 40 + 定身（原版 25% 概率）
		"flags": {},
		"damage_flags": 13,
	},
	{
		"id": &"pvz:cobbig",
		"scene": "res://src/core/bullet/scenes/cobbig.tscn",
		"name": "玉米加农炮",
		## 原版 `KillAllZombiesInRadius(mRow, x, y, 115, 1, false, flags)`：圈内每只 1800、
		## 半径 115、上下各扩一行。命中结算在同一颗弹落地时走（`Bullet._explode_cob()`）
		"damage": 1800,
		"motion": &"cob",
		"speed": 5.6,
		"scale": 0.9,
		"rotation": 90.0,
		"lob_vz": -8.0,
		"lob_acc": 0.0,
		"texture": "res://pak/reanim/CobCannon_cob.png",
		"flags": {},
	},
	{
		"id": &"pvz:butter",
		"scene": "res://src/core/bullet/scenes/butter.tscn",
		"name": "黄油",
		"damage": 40,
		"motion": &"lobbed",
		"speed": 5.6,
		"scale": 1.6,
		"rotation": -50.4,
		"spin_min": -0.08,
		"spin_max": -0.02,
		"lob_min_z": -32.0,
		"texture": "res://pak/reanim/Cornpult_butter.png",
		"flags": {"butters": true},
		"damage_flags": 13,
	},
	{
		"id": &"pvz:zombie_pea",
		"scene": "res://src/core/bullet/scenes/zombie_pea.tscn",
		"name": "僵尸豌豆",
		"damage": 20,
		"motion": &"backwards",
		"speed": 3.33,
		"texture": "res://pak/images/ProjectilePea.png",
		"flags": {"hits_plants": true},
	},
]
