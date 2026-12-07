class_name ZombieParticles
extends RefCounted
## 僵尸掉部件的粒子 + 音效：原版 `Zombie::DropHead()` 与 `SetupReanimForLostArm()` 的尾部。
##
## | 掉什么 | 粒子表 | 贴图 | 音效 |
## | ------ | ------ | ---- | ---- |
## | 头 | `pak/particles/ZombieHead.xml` | `ZombieHead.png`（64x61 单帧） | `limbs_pop.ogg` |
## | 胳膊 | `pak/particles/ZombieArm.xml` | `ZombieArm.png`（26x50 单帧） | `limbs_pop.ogg` |
##
## 出生点照原版 `GetTrackPosition()`：取身体 reanim 里对应 track 的当前位置
## （`Anim_head1` / `Zombie_outerarm_lower`），找不到 track 才退回按原版手调偏移的近似值。
## 头掉下来后翻滚落地弹一下（`GroundConstraint 90` + `CollisionReflect .3`），
## 胳膊飞得更近、落地弹得更高（`GroundConstraint 60` + `CollisionReflect .5`），0.6 秒消失。
##
## 音效只有一种（原版两处都 `PlayFoley(FOLEY_LIMBS_POP)`）；粒子只负责视觉，
## 不跟着僵尸移动 —— 与原版一致（掉下来就留在原地）。

## 原版 `FOLEY_LIMBS_POP`
const LIMBS_POP_FOLEY := "res://pak/sounds/limbs_pop.ogg"

## 头部 track（原版 `GetTrackPosition("anim_head1")`；R2GA 后节点名首字母大写）
const HEAD_TRACK := &"Anim_head1"
## 外臂下段 track（原版 `SetupReanimForLostArm()` default 分支取的 `Zombie_outerarm_lower`）
const ARM_TRACK := &"Zombie_outerarm_lower"
## 找不到 track 时的近似落点（相对僵尸原点；原版 mPos + imageOffset + 手调偏移）
const HEAD_FALLBACK := Vector2(11.0, -58.0)
const ARM_FALLBACK := Vector2(45.0, 78.0)

## `particles/ZombieHead.xml` 逐字段翻译
const HEAD := {
	"texture": "res://pak/particles/ZombieHead.png",
	"cols": 1,
	"rows": 1,
	"row": 0,
	"frames": 1,
	"count": 1,                  ## SpawnMinActive
	"duration": 180,             ## ParticleDuration
	"system_duration": 180,      ## SystemDuration
	"scale_min": 0.8,            ## ParticleScale .8
	"scale_max": 0.8,
	"radius_min": 0.0,
	"radius_max": 0.0,
	"speed_min": 330.0,          ## LaunchSpeed 330
	"speed_max": 330.0,
	"angle_min": 150.0,          ## LaunchAngle [150 185]
	"angle_max": 185.0,
	"friction_x": 0.0,
	"friction_y": 0.0,
	"accel_x": 0.0,              ## Field Acceleration Y 17
	"accel_y": 17.0,
	"spin_min": -720.0,          ## ParticleSpinSpeed [-720 720]
	"spin_max": 720.0,
	"random_launch_spin": false, ## RandomLaunchSpin 0
	"ground_y": 90.0,            ## GroundConstraint Y 90
	"bounce": 0.3,               ## CollisionReflect .3
	"collision_spin_min": -3.0,  ## CollisionSpin [-3 -6]
	"collision_spin_max": -6.0,
	"alpha_fade_from": 0.95,     ## SystemAlpha 1,95 0,100
}

## `particles/ZombieHeadPool.xml` 逐字段翻译：泳池里掉头不喷普通头，而是往水面砸一颗
## 「水花头」—— 没有 `GroundConstraint`、没有反弹，飞起来直接落进水里化掉
const HEAD_POOL := {
	"texture": "res://pak/particles/ZombieHead.png",
	"cols": 1,
	"rows": 1,
	"row": 0,
	"frames": 1,
	"count": 1,                  ## SpawnMinActive 1
	"duration": 50,              ## SystemDuration 50（没写 ParticleDuration）
	"system_duration": 50,
	"scale_min": 0.8,            ## ParticleScale .8
	"scale_max": 0.8,
	"radius_min": 0.0,
	"radius_max": 0.0,
	"speed_min": 330.0,          ## LaunchSpeed 330
	"speed_max": 330.0,
	"angle_min": 150.0,          ## LaunchAngle [150 185]
	"angle_max": 185.0,
	"friction_x": 0.0,
	"friction_y": 0.0,
	"accel_x": 0.0,              ## Field Acceleration Y 17
	"accel_y": 17.0,
	"spin_min": -720.0,          ## ParticleSpinSpeed [-720 720]
	"spin_max": 720.0,
	"random_launch_spin": false, ## RandomLaunchSpin 0
	"alpha_fade_from": 0.8,      ## SystemAlpha 1,80 0,100
}

## `particles/ZombieArm.xml` 逐字段翻译（没写 `ParticleDuration`，用 `SystemDuration`）
const ARM := {
	"texture": "res://pak/particles/ZombieArm.png",
	"cols": 1,
	"rows": 1,
	"row": 0,
	"frames": 1,
	"count": 1,
	"system_duration": 60,       ## SystemDuration
	"scale_min": 0.8,
	"scale_max": 0.8,
	"radius_min": 0.0,
	"radius_max": 0.0,
	"speed_min": 40.0,           ## LaunchSpeed 40
	"speed_max": 40.0,
	"angle_min": 90.0,           ## LaunchAngle [90 185]
	"angle_max": 185.0,
	"friction_x": 0.0,
	"friction_y": 0.0,
	"accel_x": 0.0,              ## Field Acceleration Y 15
	"accel_y": 15.0,
	"spin_min": 0.0,             ## ParticleSpinSpeed [0 360]
	"spin_max": 360.0,
	"random_launch_spin": false,
	"ground_y": 60.0,            ## GroundConstraint Y 60
	"bounce": 0.5,               ## CollisionReflect .5
	"collision_spin_min": 3.0,   ## CollisionSpin [3 6]
	"collision_spin_max": 6.0,
	"alpha_fade_from": 0.9,      ## SystemAlpha 1,90 0,100
}


## `particles/Dust_Foot.xml` 逐字段翻译（撑杆跳跑动扬尘；6~8 颗、0.2 秒）
##
## 原版用 `Field Position X 0 EaseOut [10 20] / Y 0 EaseOut [-10 0]` 让尘土往右上方飘，
## 这里没有 Position 场，折成「角度 100~110°、速度 10~22」的初速（方向 x 正 / y 略负）。
## `ParticleAlpha [.4 .6],20 0` 的起始随机值也折成固定 0.5（`alpha_track`）。
const DUST_FOOT := {
	"texture": "res://pak/particles/Dust_puffs.png",
	"cols": 3,                   ## ImageFrames 3
	"rows": 1,
	"row": 0,
	"frames": 3,
	"count_min": 6,              ## SpawnMinActive [6 8]
	"count_max": 8,
	"duration": 20,              ## ParticleDuration 20
	"system_duration": 20,
	"box_x": [0.0, 10.0],        ## EmitterBoxX [0 10]
	"box_y": [0.0, 4.0],         ## EmitterBoxY [0 4]
	"scale_start_min": 0.2,      ## ParticleScale [.2 .3] [.6 .8],70
	"scale_start_max": 0.3,
	"scale_min": 0.6,
	"scale_max": 0.8,
	"scale_ramp_ticks": 14.0,    ## 70% of 20 tick
	"alpha_track": [[0.5, 0.0], [0.0, 0.2]],
	"tint": Color(0.5, 0.4, 0.1),## ParticleRed .5 / Green .4 / Blue .1
	"random_angle": false,
	"angle_min": 100.0,
	"angle_max": 110.0,
	"speed_min": 10.0,
	"speed_max": 22.0,
	"friction_x": 0.0,
	"friction_y": 0.0,
	"accel_x": 0.0,
	"accel_y": 0.0,
	"random_launch_spin": true,  ## RandomLaunchSpin 1
	"spin_min": -200.0,          ## ParticleSpinSpeed [-200 200]
	"spin_max": 200.0,
}

## 扬尘的出生点（原版 `mX + 81, mY + 106`，相对僵尸原点）
const DUST_FOOT_OFFSET := Vector2(81.0, 106.0)

## 伴舞从地里升起：`particles/DancerRise.xml` 的「土块飞溅」一支
##
## 原版同一系统里还有一簇大土块（`DIRTBIG`，2 秒后落定）；这里只保留飞溅那支，
## 大土块在草坪上滞留 2 秒会盖住僵尸，视觉噪音比原版大。
const DANCER_RISE := {
	"texture": "res://pak/images/dirtsmall.png",
	"cols": 8,                   ## ImageFrames 8
	"rows": 2,
	"row": 1,                    ## ImageRow 1
	"frames": 8,
	"count_min": 10,             ## SpawnRate 50,70 0,90 → 首批约 10~14
	"count_max": 14,
	"duration_min": 30,          ## ParticleDuration [30 40]
	"duration_max": 40,
	"system_duration": 40,
	"box_x": [-25.0, 25.0],      ## EmitterBoxX
	"box_y": [-30.0, 0.0],       ## EmitterBoxY
	"speed_min": 100.0,          ## LaunchSpeed [100 200]
	"speed_max": 200.0,
	"random_angle": true,        ## LaunchAngle [120 240]
	"angle_min": 120.0,
	"angle_max": 240.0,
	"friction_x": 0.02,          ## Field Friction .02
	"friction_y": 0.02,
	"accel_x": 0.0,
	"accel_y": 5.0,              ## Field Acceleration Y 5
	"random_launch_spin": true,  ## RandomLaunchSpin 1
	"spin_min": -1720.0,         ## ParticleSpinSpeed [-1720 1720]
	"spin_max": 1720.0,
	"scale_min": 0.7,            ## ParticleScale [.7 .9]
	"scale_max": 0.9,
	"particle_alpha_fade_from": 0.7,  ## ParticleAlpha 1,70 0
}
## 升起时的音效（原版 `FOLEY_GRAVESTONE_RUMBLE`）
const GRAVESTONE_RUMBLE_FOLEY := "res://pak/sounds/gravestone_rumble.ogg"


## 升起时在「僵尸脚下 + (60, 110)」撒一把土（原版 `PARTICLE_DANCER_RISE` 的出生点）
static func dancer_rise(parent: Node, at: Vector2, z_index_: int) -> void:
	if parent == null:
		return
	var definition: Dictionary = DANCER_RISE.duplicate()
	definition["z_index"] = z_index_ - 1
	TodParticle.spawn(parent, at, definition, GRAVESTONE_RUMBLE_FOLEY)

## `particles/TallNutBlock.xml` 逐字段翻译（撑杆跳撞高坚果那一下的星星）
const TALL_NUT_BLOCK := {
	"texture": "res://pak/particles/Star40.png",
	"cols": 1,
	"rows": 1,
	"row": 0,
	"frames": 1,
	"count": 6,                  ## SpawnMinActive 6 / SpawnMaxLaunched 6
	"duration": 20,              ## ParticleDuration [20 20]
	"system_duration": 200,      ## SystemDuration 200
	"radius_min": 10.0,          ## EmitterRadius [10 50]
	"radius_max": 50.0,
	"speed_min": 100.0,          ## LaunchSpeed [100 100]
	"speed_max": 100.0,
	"random_angle": true,        ## LaunchAngle 恒 0 → 圆发射器随机方向
	"angle_min": 0.0,
	"angle_max": 0.0,
	"scale_min": 0.2,            ## ParticleScale [.2 .4]
	"scale_max": 0.4,
	"alpha_track": [[1.0, 0.0], [0.0, 0.4]],  ## ParticleAlpha 1,40 0
	"alpha_fade_from": 0.8,      ## SystemAlpha 1,80 0
	"tint": Color(1.0, 0.9, 0.0),## ParticleRed 1 / Green .9 / Blue 0
	"friction_x": 0.0,           ## Field Friction X/Y 0
	"friction_y": 0.0,
	"accel_x": 0.0,              ## Field Acceleration Y 0
	"accel_y": 0.0,
	"random_launch_spin": true,  ## RandomLaunchSpin 1
	"spin_min": -1400.0,         ## ParticleSpinSpeed [-1400 1400]
	"spin_max": 1400.0,
}


## `particles/ZombieTrafficCone.xml` / `ZombiePail.xml` / `ZombieDoor.xml`
## 的共同骨架（三者只有角度 / 寿命 / 落地高度 / 贴图不同）
const GEAR := {
	"cols": 1,
	"rows": 1,
	"row": 0,
	"frames": 1,
	"count": 1,
	"scale_min": 0.8,
	"scale_max": 0.8,
	"radius_min": 0.0,
	"radius_max": 0.0,
	"speed_min": 200.0,
	"speed_max": 200.0,
	"friction_x": 0.0,
	"friction_y": 0.0,
	"accel_x": 0.0,
	"accel_y": 17.0,
	"spin_min": -400.0,
	"spin_max": -200.0,
	"random_launch_spin": false,
	"bounce": 0.3,
	"collision_spin_min": -6.0,
	"collision_spin_max": -3.0,
}

## 头盔 / 护盾 / 杆的静态贴图（原版 `IMAGE_REANIM_ZOMBIE_*` / `IMAGE_ZOMBIEPOLE`）
const REANIM_TEXTURES := {
	&"cone": ["res://pak/reanim/Zombie_cone1.png", "res://pak/reanim/Zombie_cone2.png",
		"res://pak/reanim/Zombie_cone3.png"],
	&"bucket": ["res://pak/reanim/Zombie_bucket1.png", "res://pak/reanim/Zombie_bucket2.png",
		"res://pak/reanim/Zombie_bucket3.png"],
	&"door": ["res://pak/reanim/Zombie_screendoor1.png", "res://pak/reanim/Zombie_screendoor2.png",
		"res://pak/reanim/Zombie_screendoor3.png"],
	&"football": ["res://pak/reanim/Zombie_football_helmet.png",
		"res://pak/reanim/Zombie_football_helmet2.png",
		"res://pak/reanim/Zombie_football_helmet3.png"],
	&"newspaper": ["res://pak/reanim/Zombie_paper_paper1.png",
		"res://pak/reanim/Zombie_paper_paper2.png",
		"res://pak/reanim/Zombie_paper_paper3.png"],
	&"pole": ["res://pak/reanim/Zombie_polevaulter_pole.png"],
	## 矿工安全帽（原版 `HELMTYPE_DIGGER`：`Zombie_digger_hardhat` 三档）
	&"digger_hardhat": ["res://pak/reanim/Zombie_digger_hardhat.png",
		"res://pak/reanim/Zombie_digger_hardhat2.png",
		"res://pak/reanim/Zombie_digger_hardhat3.png"],
}

## 破损分档 / 掉落粒子的部件 track
const TRACKS := {
	&"cone": &"Anim_cone",
	&"bucket": &"Anim_bucket",
	&"door": &"Anim_screendoor",
	&"football": &"Zombie_football_helmet",
	&"newspaper": &"Zombie_paper_paper",
	&"pole": &"Zombie_polevaulter_pole",
	&"digger_hardhat": &"Zombie_digger_hardhat",
}

## 头盔掉落：按破损档取 `cone1/2/3`、`bucket1/2/3`（原版 `DropHelm()` 的 `OverrideImage`）
static func drop_gear(zombie: Zombie, kind: StringName, damage_index: int) -> void:
	var definition := _gear_definition(kind, damage_index)
	if definition.is_empty():
		return
	_spawn(zombie, definition, StringName(TRACKS.get(kind, &"")), Vector2.ZERO, "")


## 撑杆跳落地掉杆：借用 `ZombieHead.xml` 的翻滚 + `IMAGE_ZOMBIEPOLE` 覆盖
## （原版 `DropZombiePole()` 的 `PARTICLE_ZOMBIE_HEAD` + `OverrideImage`）
static func drop_pole(zombie: Zombie) -> void:
	var definition: Dictionary = HEAD.duplicate()
	definition["texture"] = REANIM_TEXTURES[&"pole"][0]
	_spawn(zombie, definition, TRACKS[&"pole"], Vector2.ZERO, "")


## 掉头：喷一颗头 + `limbs_pop`（原版 `Zombie::DropHead()` 末尾）
##
## 泳池里换成 `ZombieHeadPool.xml`（没有落地约束 / 反弹，落水即化）。
static func drop_head(zombie: Zombie) -> void:
	var definition: Dictionary = HEAD_POOL if zombie != null and zombie.is_in_pool() else HEAD
	_spawn(zombie, definition, HEAD_TRACK, HEAD_FALLBACK)


## 撑杆跳跑动时脚下的尘土（原版 `PARTICLE_DUST_FOOT`，`UpdateZombieWalking()` 每圈
## 0.16 / 0.67 各撒一把，位置 `(mX + 81, mY + 106)`；不挂在僵尸身上，落地就不动）
##
## z 排在僵尸下一层（原版传的是 `mRenderOrder - 1`）：压着植物、压在僵尸身后。
static func dust_foot(zombie: Zombie) -> void:
	if zombie == null or not zombie.is_inside_tree():
		return
	var parent := zombie.get_parent()
	if parent == null:
		return
	var definition: Dictionary = DUST_FOOT.duplicate()
	definition["z_index"] = zombie.z_index - 1
	TodParticle.spawn(parent, zombie.position + DUST_FOOT_OFFSET, definition)


## 撑杆跳撞上高坚果 / 巨型坚果的那一下（原版 `PARTICLE_TALL_NUT_BLOCK`，在
## `(植物 mX + 60, 植物 mY - 20)` 炸一把星星，z 压在本行僵尸之上 = `mRenderOrder + 1`）
##
## [param at] 已经是草坪层坐标（调用方拿植物的 `position` 算）
static func tall_nut_block(zombie: Zombie, at: Vector2) -> void:
	if zombie == null or not zombie.is_inside_tree():
		return
	var parent := zombie.get_parent()
	if parent == null:
		return
	var definition: Dictionary = TALL_NUT_BLOCK.duplicate()
	definition["z_index"] = zombie.z_index + 1
	TodParticle.spawn(parent, at, definition)


## 掉胳膊：喷一条手臂 + `limbs_pop`（原版 `SetupReanimForLostArm()` 尾部；
## 泳池里的僵尸原版不喷，`Zombie._drop_arm()` 已经按 `is_in_pool()` 挡掉，这里只管陆地那一支）。
## `track` 是手臂粒子出生点：default 分支取 `Zombie_outerarm_lower`，撑杆跳取自己的下臂。
static func drop_arm(zombie: Zombie, track: StringName = ARM_TRACK) -> void:
	_spawn(zombie, ARM, track, ARM_FALLBACK)


## 子弹命中僵尸的溅射 / 撞击音：具体分弹种演出交给 `BulletImpactEffect`
## （原版 `Projectile::DoImpact()` 的 `AddAttachedParticle()` + `PlayImpactSound()`）
static func hit(zombie: Zombie, bullet: Bullet) -> void:
	BulletImpactEffect.play(zombie, bullet)


#region 内部
## 头盔 / 护盾按破损档取贴图（0 完好 / 1 一档破 / 2 二档破）
static func get_gear_texture(kind: StringName, damage_index: int) -> String:
	var list: Array = REANIM_TEXTURES.get(kind, [])
	if list.is_empty():
		return ""
	return String(list[clampi(damage_index, 0, list.size() - 1)])


## 三种掉落粒子的差异（逐字段照 `pak/particles/Zombie*.xml`）
static func _gear_definition(kind: StringName, damage_index: int) -> Dictionary:
	if not REANIM_TEXTURES.has(kind) or kind == &"pole":
		return {}
	var definition: Dictionary = GEAR.duplicate()
	definition["texture"] = get_gear_texture(kind, damage_index)
	match kind:
		&"cone":
			definition["angle_min"] = 100.0
			definition["angle_max"] = 140.0
			definition["system_duration"] = 50
			definition["alpha_fade_from"] = 0.8
			definition["ground_y"] = 90.0
		&"bucket":
			definition["angle_min"] = 120.0
			definition["angle_max"] = 180.0
			definition["system_duration"] = 50
			definition["alpha_fade_from"] = 0.8
			definition["ground_y"] = 90.0
		&"door":
			definition["angle_min"] = 120.0
			definition["angle_max"] = 180.0
			definition["system_duration"] = 40
			definition["alpha_fade_from"] = 0.6
			definition["ground_y"] = 30.0
		&"football":
			## `ZombieHelmet.xml`：50 tick、落地 90、反弹 .3、自转 -200~-400
			definition["angle_min"] = 120.0
			definition["angle_max"] = 180.0
			definition["system_duration"] = 50
			definition["alpha_fade_from"] = 0.8
			definition["ground_y"] = 90.0
		&"digger_hardhat":
			## 借 `ZombieHelmet.xml` 一套（原版 `DropHelm()` 对硬帽没有单独粒子表）
			definition["angle_min"] = 120.0
			definition["angle_max"] = 180.0
			definition["system_duration"] = 50
			definition["alpha_fade_from"] = 0.8
			definition["ground_y"] = 90.0
		&"newspaper":
			## `ZombieNewspaper.xml`：40 tick、无落地约束、自转 -200~-400
			definition["angle_min"] = 120.0
			definition["angle_max"] = 180.0
			definition["system_duration"] = 40
			definition["alpha_fade_from"] = 0.6
	return definition


## 在僵尸所在层（草坪层）原地播粒子；僵尸没入树 / 没父节点时静默跳过
static func _spawn(zombie: Zombie, definition: Dictionary, track: StringName,
		fallback: Vector2, foley: String = LIMBS_POP_FOLEY) -> void:
	if zombie == null or not zombie.is_inside_tree():
		return
	var parent := zombie.get_parent()
	if parent == null:
		return
	var at := zombie.position + _track_offset(zombie, track, fallback)
	TodParticle.spawn(parent, at, definition, foley)


## 取 track 当前位置（相对僵尸原点）；找不到节点 / 不在动画场景里时用 `fallback`
static func _track_offset(zombie: Zombie, track: StringName, fallback: Vector2) -> Vector2:
	if track == &"" or zombie.animator == null:
		return fallback
	var sprite := zombie.animator.find_child(String(track), true, false) as Sprite2D
	if sprite == null:
		return fallback
	## 动画把 track 变换写在 `Sprite2D.position` 上（R2GA 场景根 = reanim 原点）
	return sprite.global_position - zombie.global_position


#endregion


#region 迷雾世界：小丑爆炸 / 矿工泥土 / 跳跳掉棒
## `JackExplode.xml` 的小云：14 颗、紫红、飞得快（原版 `JackSmallClouds`）
const JACK_SMALL_CLOUDS := {
	"texture": "res://pak/particles/ExplosionCloud.png",
	"count": 14,
	"duration_min": 40.0,
	"duration_max": 60.0,
	"system_duration": 200,
	"radius_min": 10.0,
	"radius_max": 50.0,
	"speed_min": 2000.0,
	"speed_max": 2500.0,
	"random_angle": true,
	"friction_x": 0.15,
	"friction_y": 0.18,
	"spin_min": -200.0,
	"spin_max": 200.0,
	"random_launch_spin": true,
	"scale_start_min": 0.5,
	"scale_start_max": 0.5,
	"scale_min": 0.5,
	"scale_max": 0.5,
	"particle_alpha_fade_from": 0.7,
	"alpha_fade_from": 0.8,
	"tint": Color(0.4, 0.0, 0.6),
}

## `JackExplode.xml` 的大云：14 颗、暗紫、铺满爆炸范围（原版 `JackExplodeBigCloud`）
const JACK_BIG_CLOUDS := {
	"texture": "res://pak/particles/ExplosionCloud.png",
	"count": 14,
	"duration_min": 40.0,
	"duration_max": 60.0,
	"system_duration": 200,
	"radius_min": 10.0,
	"radius_max": 50.0,
	"speed_min": 500.0,
	"speed_max": 1200.0,
	"random_angle": true,
	"friction_x": 0.12,
	"friction_y": 0.18,
	"spin_min": -200.0,
	"spin_max": 200.0,
	"random_launch_spin": true,
	"scale_start_min": 1.2,
	"scale_start_max": 1.6,
	"scale_min": 1.2,
	"scale_max": 1.6,
	"particle_alpha_fade_from": 0.7,
	"alpha_fade_from": 0.8,
	"tint": Color(0.4, 0.0, 0.6),
}

## `DiggerTunnel.xml` / `DiggerRise.xml` 用的泥土（`IMAGE_DIRTSMALL`）在 `pak/particles` 里没有，
## 借用扬尘 `Dust_puffs`：挖地时小把、钻出时大把
const DIGGER_DIRT := {
	"texture": "res://pak/particles/Dust_puffs.png",
	"cols": 3,
	"rows": 1,
	"row": 0,
	"frames": 3,
	"count_min": 4,
	"count_max": 6,
	"duration": 30,
	"system_duration": 30,
	"box_x": [-25.0, 5.0],
	"box_y": [-10.0, 0.0],
	"scale_start_min": 0.4,
	"scale_start_max": 0.6,
	"scale_min": 0.5,
	"scale_max": 0.8,
	"scale_ramp_ticks": 15.0,
	"alpha_track": [[0.8, 0.0], [0.0, 0.6]],
	"tint": Color(0.5, 0.4, 0.1),
	"random_angle": false,
	"angle_min": 140.0,
	"angle_max": 220.0,
	"speed_min": 150.0,
	"speed_max": 350.0,
	"accel_y": 1000.0,
	"spin_min": -720.0,
	"spin_max": 720.0,
	"random_launch_spin": true,
}

## `ZombiePogo.xml` 的掉棒：1 根、0.4 秒、落地弹一下
const POGO_STICK := {
	"texture": "res://pak/particles/ZombiePogo.png",
	"cols": 2,
	"rows": 1,
	"row": 0,
	"frames": 1,
	"count": 1,
	"duration": 40,
	"system_duration": 40,
	"scale_min": 0.8,
	"scale_max": 0.8,
	"speed_min": 200.0,
	"speed_max": 200.0,
	"angle_min": 100.0,
	"angle_max": 120.0,
	"accel_y": 1700.0,
	"ground_y": 30.0,
	"bounce": 0.3,
	"spin_min": -200.0,
	"spin_max": -400.0,
	"alpha_fade_from": 0.6,
}


## 小丑炸开（原版 `PARTICLE_JACKEXPLODE`）：两团紫云压在本行僵尸之上
static func jackbox_explode(parent: Node, at: Vector2, z: int) -> void:
	if parent == null:
		return
	var small: Dictionary = JACK_SMALL_CLOUDS.duplicate()
	small["z_index"] = z + 1
	TodParticle.spawn(parent, at, small)
	var big: Dictionary = JACK_BIG_CLOUDS.duplicate()
	big["z_index"] = z + 1
	TodParticle.spawn(parent, at, big)


## 地下挖掘时脚下冒的土（跟随僵尸位置）
static func digger_tunnel(zombie: Zombie) -> void:
	if zombie == null or not zombie.is_inside_tree():
		return
	var parent := zombie.get_parent()
	if parent == null:
		return
	var definition: Dictionary = DIGGER_DIRT.duplicate()
	definition["z_index"] = zombie.z_index + 1
	TodParticle.spawn(parent, zombie.position + Vector2(60.0, 110.0), definition)


## 从地下钻出时的一大把土（原版出生点是 `mPosX + 60, mPosY + 118`）
static func digger_rise(zombie: Zombie) -> void:
	if zombie == null or not zombie.is_inside_tree():
		return
	var parent := zombie.get_parent()
	if parent == null:
		return
	var definition: Dictionary = DIGGER_DIRT.duplicate()
	definition["z_index"] = zombie.z_index + 1
	definition["count_min"] = 10
	definition["count_max"] = 14
	TodParticle.spawn(parent, zombie.position + Vector2(60.0, 118.0), definition)


## 高跷崩断掉棒
static func pogo_break(zombie: Zombie) -> void:
	if zombie == null or not zombie.is_inside_tree():
		return
	_spawn(zombie, POGO_STICK, &"", Vector2(20.0, 80.0), "")
#endregion


#region 被小推车碾
## 原版 `REANIM_PUFF`：不能翻滚的僵尸被碾时炸开的一团白烟
## （`puff.reanim` 转出的场景里 `Puff_puff` 这条动画自带「半秒后才显形」的帧表）
const PUFF_SCENE := "res://assets/reanim/projectiles/puff/Puff.tscn"
const PUFF_ANIM := &"Puff_puff"
## 原版 `AddReanimation(mPosX - 73, mPosY - 56, mRenderOrder + 2, REANIM_PUFF)`
const PUFF_OFFSET := Vector2(-73.0, -56.0)

## `particles/MowerCloud.xml` 第一台（`PowieSmallClouds`）：细碎的小灰云，初速 2000+ 一下炸开
const MOWER_CLOUD_SMALL := {
	"texture": "res://pak/particles/ExplosionCloud.png",
	"count": 3,                  ## SpawnMaxLaunched 3
	"spawn_rate": 150.0,         ## SpawnRate
	"duration_min": 40.0,        ## ParticleDuration [40 60]
	"duration_max": 60.0,
	"system_duration": 200,      ## SystemDuration
	"radius_min": 10.0,          ## EmitterRadius [10 50]
	"radius_max": 50.0,
	"speed_min": 2000.0,         ## LaunchSpeed [2000 2500]
	"speed_max": 2500.0,
	"random_angle": true,
	"friction_x": 0.30,          ## Friction X 0.30→1
	"friction_y": 0.24,          ## Friction Y 0.24→1
	"spin_min": -200.0,          ## ParticleSpinSpeed [-200 200]
	"spin_max": 200.0,
	"random_launch_spin": true,  ## RandomLaunchSpin 1
	"scale_start_min": 0.5,      ## ParticleScale .5,60 0
	"scale_start_max": 0.5,
	"scale_min": 0.5,
	"scale_max": 0.5,
	"particle_alpha_fade_from": 0.7,  ## ParticleAlpha 1,70 0
	"alpha_fade_from": 0.8,           ## SystemAlpha 1,80 0
	"tint": Color(0.5, 0.55, 0.45),   ## ParticleRGB .5 / .55 / .45
}

## `particles/MowerCloud.xml` 第二台（`PowieBigClouds`）：大团灰云，铺满车后那一片
const MOWER_CLOUD_BIG := {
	"texture": "res://pak/particles/ExplosionCloud.png",
	"count": 10,
	"spawn_rate": 150.0,
	"duration_min": 40.0,
	"duration_max": 60.0,
	"system_duration": 200,
	"radius_min": 10.0,
	"radius_max": 50.0,
	"speed_min": 400.0,          ## LaunchSpeed [400 700]
	"speed_max": 700.0,
	"random_angle": true,
	"friction_x": 0.20,
	"friction_y": 0.10,
	"spin_min": -200.0,
	"spin_max": 200.0,
	"random_launch_spin": true,
	"scale_start_min": 0.6,      ## ParticleScale [0.6 0.8],60 0
	"scale_start_max": 0.8,
	"scale_min": 0.6,
	"scale_max": 0.8,
	"particle_alpha_fade_from": 0.7,
	"alpha_fade_from": 0.8,
	"tint": Color(0.5, 0.55, 0.45),
}

## 原版 `AddTodParticle(mPosX + 110, mPosY, mRenderOrder + 1, PARTICLE_MOWER_CLOUD)`
const MOWER_CLOUD_OFFSET := Vector2(110.0, 0.0)

## `particles/MoweredZombieHead.xml`：`ZombieHead.xml` 的「被碾」版本 —— 往车后上方甩，落地才滚
const MOWERED_HEAD := {
	"texture": "res://pak/particles/ZombieHead.png",
	"cols": 1,
	"rows": 1,
	"row": 0,
	"frames": 1,
	"count": 1,                  ## SpawnMinActive 1
	"duration": 180,             ## ParticleDuration 180
	"system_duration": 180,      ## SystemDuration 180
	"scale_min": 0.8,            ## ParticleScale .8
	"scale_max": 0.8,
	"radius_min": 0.0,
	"radius_max": 0.0,
	"speed_min": 330.0,          ## LaunchSpeed 330
	"speed_max": 330.0,
	"angle_min": 190.0,          ## LaunchAngle [190 220]
	"angle_max": 220.0,
	"accel_y": 17.0,             ## Acceleration Y 17
	"spin_min": -720.0,          ## ParticleSpinSpeed [-720 720]
	"spin_max": 720.0,
	"random_launch_spin": false,
	"ground_y": 0.0,             ## GroundConstraint 0
	"bounce": 0.3,               ## CollisionReflect .3
	"alpha_fade_from": 0.95,     ## SystemAlpha 1,95 0,100
}

## `particles/MoweredZombieArm.xml`：比普通掉臂飞得更猛，`EmitterOffsetX 30` 往车后偏一点
const MOWERED_ARM := {
	"texture": "res://pak/particles/ZombieArm.png",
	"cols": 1,
	"rows": 1,
	"row": 0,
	"frames": 1,
	"count": 1,
	"system_duration": 60,       ## SystemDuration 60（没写 ParticleDuration）
	"scale_min": 0.8,
	"scale_max": 0.8,
	"radius_min": 0.0,
	"radius_max": 0.0,
	"speed_min": 340.0,          ## LaunchSpeed 340
	"speed_max": 340.0,
	"angle_min": 190.0,          ## LaunchAngle [190 220]
	"angle_max": 220.0,
	"accel_y": 15.0,             ## Acceleration Y 15
	"spin_start": -90.0,         ## ParticleSpinAngle -90
	"spin_min": -180.0,          ## ParticleSpinSpeed [-180 -360]
	"spin_max": -360.0,
	"random_launch_spin": false,
	"ground_y": 0.0,             ## GroundConstraint 0
	"bounce": 0.5,               ## CollisionReflect .5
	"collision_spin_min": 15.0,  ## CollisionSpin 15
	"collision_spin_max": 15.0,
	"alpha_fade_from": 0.9,      ## SystemAlpha 1,90 0,100
}
## 原版 `EmitterOffsetX 30`（只在出生点往车后挪，不进粒子场）
const MOWERED_ARM_OFFSET := Vector2(30.0, 0.0)

## `particles/ZombieFlag.xml`：旗杆脱手，旗子飞出去插在地上（`IMAGE_REANIM_ZOMBIE_FLAG3`）
const FLAG := {
	"texture": "res://pak/reanim/Zombie_flag3.png",
	"cols": 1,
	"rows": 1,
	"row": 0,
	"frames": 1,
	"count": 1,                  ## SpawnMinActive 1
	"system_duration": 50,       ## SystemDuration 50
	"scale_min": 0.8,            ## ParticleScale .8
	"scale_max": 0.8,
	"radius_min": 0.0,
	"radius_max": 0.0,
	"speed_min": 200.0,          ## LaunchSpeed 200
	"speed_max": 200.0,
	"angle_min": 120.0,          ## LaunchAngle [120 160]
	"angle_max": 160.0,
	"accel_y": 17.0,             ## Acceleration Y 17
	"spin_start": 30.0,          ## ParticleSpinAngle 30
	"spin_min": -200.0,          ## ParticleSpinSpeed [-200 -600]
	"spin_max": -600.0,
	"random_launch_spin": false,
	"ground_y": 90.0,            ## GroundConstraint Y 90
	"bounce": 0.3,               ## CollisionReflect .3
	"collision_spin_min": -3.0,  ## CollisionSpin [-3 -6]
	"collision_spin_max": -6.0,
	"alpha_fade_from": 0.8,      ## SystemAlpha 1,80 0,100
}
## 旗手那只手（原版 `GetTrackPosition("Zombie_flaghand")`）
const FLAG_TRACK := &"Zombie_flaghand"
## 找不到 track 时的近似落点（原版手位 + (-10.75, -63.025)，再补回发射器中心的 63.025）
const FLAG_FALLBACK := Vector2(-10.75, -63.0)

## 原版 `PARTICLE_CATAPULT_EXPLOSION` / `PARTICLE_ZAMBONI_EXPLOSION` 的出生点 `(mPosX + 80, mPosY + 60)`
const VEHICLE_EXPLOSION_OFFSET := Vector2(80.0, 60.0)
## 投石车爆炸的两团云（`CatapultExplosion.xml` 的 `ZamboniSmallClouds` / `ZamboniBigClouds`）
const VEHICLE_CLOUD_SMALL := {
	"texture": "res://pak/particles/ExplosionCloud.png",
	"count": 14,                 ## SpawnMaxLaunched 14
	"spawn_rate": 150.0,
	"duration_min": 40.0,
	"duration_max": 60.0,
	"system_duration": 200,
	"radius_min": 10.0,
	"radius_max": 50.0,
	"speed_min": 2000.0,
	"speed_max": 2500.0,
	"random_angle": true,
	"friction_x": 0.15,
	"friction_y": 0.18,
	"spin_min": -200.0,
	"spin_max": 200.0,
	"random_launch_spin": true,
	"scale_min": 0.5,
	"scale_max": 0.5,
	"scale_start_min": 0.5,
	"scale_start_max": 0.5,
	"particle_alpha_fade_from": 0.7,
	"alpha_fade_from": 0.8,
}
const VEHICLE_CLOUD_BIG := {
	"texture": "res://pak/particles/ExplosionCloud.png",
	"count": 14,
	"spawn_rate": 150.0,
	"duration_min": 40.0,
	"duration_max": 60.0,
	"system_duration": 200,
	"radius_min": 10.0,
	"radius_max": 50.0,
	"speed_min": 500.0,
	"speed_max": 1200.0,
	"random_angle": true,
	"friction_x": 0.12,
	"friction_y": 0.18,
	"spin_min": -200.0,
	"spin_max": 200.0,
	"random_launch_spin": true,
	"scale_min": 1.2,
	"scale_max": 1.6,
	"scale_start_min": 1.2,
	"scale_start_max": 1.6,
	"particle_alpha_fade_from": 0.7,
	"alpha_fade_from": 0.8,
}
## 爆炸里飞出来的单个大零件（井盖 / 炮杆 / 篮球 / 车头 / 轮子 / 刷子）：一帧、80 tick、往车后上方甩
const VEHICLE_PART := {
	"cols": 1,
	"rows": 1,
	"row": 0,
	"frames": 1,
	"count": 1,
	"duration": 80,
	"system_duration": 80,
	"scale_min": 0.8,
	"scale_max": 0.8,
	"radius_min": 0.0,
	"radius_max": 0.0,
	"speed_min": 600.0,
	"speed_max": 600.0,
	"angle_min": 130.0,
	"angle_max": 200.0,
	"accel_y": 13.0,
	"spin_min": -720.0,
	"spin_max": 720.0,
	"random_launch_spin": false,
	"alpha_fade_from": 0.9,
}
## 爆炸里的碎渣（`IMAGE_ZOMBOSS_PARTICLES` 5 帧、`EmitterBoxX [-35 35]` / `EmitterBoxY 30`）
const VEHICLE_DEBRIS := {
	"texture": "res://pak/particles/Zomboss_particles.png",
	"cols": 5,
	"rows": 1,
	"row": 0,
	"frames": 5,
	"count_min": 6,              ## SpawnMinActive 0 6,10
	"count_max": 10,
	"duration": 80,
	"system_duration": 80,
	"scale_min": 0.4,
	"scale_max": 0.6,
	"box_x": [-35.0, 35.0],
	"box_y": [30.0, 30.0],
	"speed_min": 600.0,
	"speed_max": 800.0,
	"angle_min": 130.0,
	"angle_max": 200.0,
	"accel_y": 13.0,
	"spin_min": -720.0,
	"spin_max": 720.0,
	"random_launch_spin": false,
	"alpha_fade_from": 0.9,
}
## 投石车 / 冰车的零件表（原版两个 xml 的 3~4 台发射器）
const VEHICLE_PARTS := {
	&"catapult": [
		"res://pak/reanim/Zombie_catapult_manhole.png",
		"res://pak/reanim/Zombie_catapult_pole_damage.png",
		"res://pak/reanim/Zombie_catapult_basketball.png",
	],
	&"zamboni": [
		"res://pak/reanim/Zombie_zamboni_1_damage1.png",
		"res://pak/reanim/Zombie_zamboni_wheel.png",
		"res://pak/reanim/Zombie_zamboni_brush.png",
	],
}
## 原版 `FOLEY_EXPLOSION`
const EXPLOSION_FOLEY := "res://pak/sounds/explosion.ogg"


## 不能翻滚的僵尸被碾（原版 `MowDown()` 的 `REANIM_PUFF` + `PARTICLE_MOWER_CLOUD` 那一支）：
## 白烟压在僵尸身上（`mRenderOrder + 2`），两团灰云甩在车后（`mPosX + 110`、`mRenderOrder + 1`）
static func mow_puff(zombie: Zombie) -> void:
	if zombie == null or not zombie.is_inside_tree():
		return
	var parent := zombie.get_parent()
	if parent == null:
		return
	OneShotEffect.spawn(parent, PUFF_SCENE, zombie.position + PUFF_OFFSET,
		PUFF_ANIM, 1.0, 1.0, zombie.z_index + 2)
	for definition: Dictionary in [MOWER_CLOUD_SMALL, MOWER_CLOUD_BIG]:
		var cloud: Dictionary = definition.duplicate()
		cloud["z_index"] = zombie.z_index + 1
		TodParticle.spawn(parent, zombie.position + MOWER_CLOUD_OFFSET, cloud)


## 被碾掉的胳膊（原版 `DropArm()` 在 `PHASE_ZOMBIE_MOWERED` 时换 `PARTICLE_MOWERED_ZOMBIE_ARM`）
static func mowered_arm(zombie: Zombie) -> void:
	_spawn(zombie, MOWERED_ARM, ARM_TRACK, ARM_FALLBACK + MOWERED_ARM_OFFSET)


## 被碾掉的头（原版 `DropHead()` 在 `PHASE_ZOMBIE_MOWERED` 时换 `PARTICLE_MOWERED_ZOMBIE_HEAD`）
static func mowered_head(zombie: Zombie) -> void:
	_spawn(zombie, MOWERED_HEAD, HEAD_TRACK, HEAD_FALLBACK)


## 旗杆脱手（原版 `DropFlag()`）：旗子从手上甩出去，插在地上
##
## 原版还要把杆的 reanim 摘掉、换回内臂的显隐；杆本身由 `ZombieAnimator.release_flag_pole()` 收掉。
static func drop_flag(zombie: Zombie) -> void:
	_spawn(zombie, FLAG, FLAG_TRACK, FLAG_FALLBACK, "")


## 投石车 / 冰车被碾（原版 `PARTICLE_CATAPULT_EXPLOSION` / `PARTICLE_ZAMBONI_EXPLOSION`）：
## 两团橙云 + 碎渣 + 车上甩出来的大零件，僵尸本体当场 `DieWithLoot()` 消失
static func vehicle_explosion(zombie: Zombie, zamboni: bool) -> void:
	if zombie == null or not zombie.is_inside_tree():
		return
	var parent := zombie.get_parent()
	if parent == null:
		return
	var at := zombie.position + VEHICLE_EXPLOSION_OFFSET
	var z := zombie.z_index + 1
	## 冰车的云偏黄、投石车的云偏红（`ParticleRGB` 轨道取两端的中间值）
	var tint := Color(0.75, 0.55, 0.2) if zamboni else Color(0.45, 0.2, 0.1)
	for definition: Dictionary in [VEHICLE_CLOUD_SMALL, VEHICLE_CLOUD_BIG]:
		var cloud: Dictionary = definition.duplicate()
		cloud["tint"] = tint
		cloud["z_index"] = z
		TodParticle.spawn(parent, at, cloud)
	var debris: Dictionary = VEHICLE_DEBRIS.duplicate()
	debris["z_index"] = z
	TodParticle.spawn(parent, at, debris)
	var vehicle: StringName = &"zamboni" if zamboni else &"catapult"
	for path: String in VEHICLE_PARTS[vehicle]:
		var part: Dictionary = VEHICLE_PART.duplicate()
		part["texture"] = path
		part["z_index"] = z
		TodParticle.spawn(parent, at, part)
	var stream := AssetRegistry.get_audio(EXPLOSION_FOLEY)
	if stream != null:
		SoundManager.play_sfx_with_pool(stream)
#endregion
