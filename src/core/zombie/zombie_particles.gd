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
	&"pole": ["res://pak/reanim/Zombie_polevaulter_pole.png"],
}

## 破损分档 / 掉落粒子的部件 track
const TRACKS := {
	&"cone": &"Anim_cone",
	&"bucket": &"Anim_bucket",
	&"door": &"Anim_screendoor",
	&"pole": &"Zombie_polevaulter_pole",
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
static func drop_head(zombie: Zombie) -> void:
	_spawn(zombie, HEAD, HEAD_TRACK, HEAD_FALLBACK)


## 掉胳膊：喷一条手臂 + `limbs_pop`（原版 `SetupReanimForLostArm()` 尾部；
## 泳池里的僵尸原版不喷，这里按「有没有父节点」统一处理，泳池判定等泳池行为接上再补）。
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
	if zombie.animator == null:
		return fallback
	var sprite := zombie.animator.find_child(String(track), true, false) as Sprite2D
	if sprite == null:
		return fallback
	## 动画把 track 变换写在 `Sprite2D.position` 上（R2GA 场景根 = reanim 原点）
	return sprite.global_position - zombie.global_position


#endregion
