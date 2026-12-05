class_name BulletImpactEffect
extends RefCounted
## 子弹命中僵尸的演出：原版 `Projectile::DoImpact()` 的粒子 / 火焰 +
## `Projectile::PlayImpactSound()` 的撞击音。入口是 `ZombieParticles.hit()`，
## 由 `Bullet._after_hit()` 在扣血之后调；闪白另有 `ZombieHitFlashComponent` 负责。
##
## 落点 / 分档照原版 `DoImpact()`：
##   · 豌豆 / 寒冰 / 尖刺：`mPosX - 3`、`mPosY + 12`，挂到僵尸身上时
##     局部 X = 溅点 + 52 - 僵尸原点、Y 夹在 20~100；倒飞 / 越过僵尸再补 -80 / -60；
##   · 星星：`mPosX + 12`（不补 -15），碎屑与豌豆同源但用星星贴图；
##   · 孢子：`mPosX - 8`；卷心菜 / 玉米粒：`上一 tick 位置 + (-38, 23)`；
##     黄油：`上一 tick 位置 + (-20, 63)`；这几类都挂在僵尸身上；
##   · 西瓜 / 冰西瓜 / 玉米加农炮 / 火豌豆：原版本来就是**世界坐标**特效
##     （爆炸粒子 / `fire.reanim`），不跟僵尸走。
##
## 原版粒子参数逐项照 `pak/particles/*.xml`（100 tick/s）；两个细节按现有
## `TodParticle` 能力落地：`RandomLaunchSpin = 1` 时初始角随机，
## `Friction 0.0,40 .1` 在寿命 < 40 tick 的 emitter 上取 0。
## `pak` 缺 `SpikeSplat.xml` / `IMAGE_SPIKE_SPLATS`，尖刺暂借豌豆溅痕，见 `docs/模块/子弹.md`。

## 原版 `FOLEY_SPLAT`（3 个样本随机）
const SPLAT_FOLEY := [
	"res://pak/sounds/splat.ogg",
	"res://pak/sounds/splat2.ogg",
	"res://pak/sounds/splat3.ogg",
]
const KERNEL_FOLEY := [
	"res://pak/sounds/kernelpult.ogg", "res://pak/sounds/kernelpult2.ogg",
]
const BUTTER_FOLEY := ["res://pak/sounds/butter.ogg"]
const IGNITE_FOLEY := ["res://pak/sounds/ignite.ogg", "res://pak/sounds/ignite2.ogg"]
const MELON_FOLEY := ["res://pak/sounds/melonimpact.ogg", "res://pak/sounds/melonimpact2.ogg"]
const SHIELD_FOLEY := ["res://pak/sounds/shieldhit.ogg", "res://pak/sounds/shieldhit2.ogg"]
const PLASTIC_FOLEY := ["res://pak/sounds/plastichit.ogg", "res://pak/sounds/plastichit2.ogg"]
const DOOM_FOLEY := ["res://pak/sounds/doomshroom.ogg"]

## 溅痕 / 碎屑贴图（原版 `IMAGE_*_SPLATS` / `IMAGE_*_PARTICLES`）
const SPLAT_TEXTURES := {
	&"pea": ["res://pak/particles/pea_splats.png", "res://pak/particles/Pea_particles.png"],
	&"snowpea": ["res://pak/particles/SnowPea_splats.png", "res://pak/particles/SnowPea_particles.png"],
	&"star": ["res://pak/particles/Star_splats.png", "res://pak/particles/Star_particles.png"],
	&"puff": ["", "res://pak/particles/PuffShroom_puff2.png"],
}

## `particles/PeaSplat.xml` 第一 emitter：4 帧定格一张，放大 + 随机旋转，20 tick
const SPLAT_MARK := {
	"cols": 4,
	"rows": 1,
	"row": 0,
	"frames": 4,
	"count": 1,
	"duration": 20,
	"system_duration": 20,
	"scale_start_min": 0.4,
	"scale_start_max": 0.6,
	"scale_min": 0.8,
	"scale_max": 1.2,
	"radius_min": 0.0,
	"radius_max": 10.0,
	"random_angle": true,
	"random_launch_spin": true,
	"alpha": 0.9,              ## ParticleAlpha .9,70 0（寿命 20 tick，不到淡出段）
	"alpha_fade_from": 1.0,
}

## 第二 emitter：6~10 颗碎屑，150 px/tick/s × 0.01 = 1.5 px/tick，20 tick
const SPLAT_BITS := {
	"cols": 3,
	"rows": 1,
	"row": 0,
	"frames": 3,
	"count_min": 6,
	"count_max": 10,
	"duration": 20,
	"system_duration": 20,
	"scale_min": 0.8,
	"scale_max": 1.2,
	"radius_min": 0.0,
	"radius_max": 10.0,
	"speed_min": 150.0,
	"speed_max": 150.0,
	"random_angle": true,
	"accel_y": 10.0,
	"spin_min": -200.0,
	"spin_max": 200.0,
	"random_launch_spin": true,
	"alpha": 1.0,
	"alpha_fade_from": 1.0,
}

## `SnowPeaSplat.xml` 第二 emitter：0.3 起在 10 tick 内长到 0.8~1.2，活 30 tick
const SNOW_BITS := {
	"cols": 3,
	"rows": 1,
	"row": 0,
	"frames": 2,
	"count_min": 6,
	"count_max": 10,
	"duration": 30,
	"system_duration": 30,
	"scale_start_min": 0.3,
	"scale_start_max": 0.3,
	"scale_min": 0.8,
	"scale_max": 1.2,
	"scale_ramp_ticks": 10,
	"radius_min": 0.0,
	"radius_max": 1.0,
	"speed_min": 150.0,
	"speed_max": 150.0,
	"random_angle": true,
	"accel_y": 10.0,
	"spin_min": -200.0,
	"spin_max": 200.0,
	"random_launch_spin": true,
	"alpha": 1.0,
	"alpha_fade_from": 1.0,
}

## `PuffSplat.xml`：只有碎屑，速度 50~100，加速度 3，20 tick
const PUFF_BITS := {
	"cols": 1,
	"rows": 1,
	"row": 0,
	"frames": 1,
	"count_min": 6,
	"count_max": 10,
	"duration": 20,
	"system_duration": 20,
	"scale_min": 0.6,
	"scale_max": 0.8,
	"radius_min": 0.0,
	"radius_max": 10.0,
	"speed_min": 50.0,
	"speed_max": 100.0,
	"random_angle": true,
	"accel_y": 3.0,
	"spin_min": -200.0,
	"spin_max": 200.0,
	"random_launch_spin": true,
	"alpha": 1.0,
	"alpha_fade_from": 1.0,
}

## `ButterSplat.xml`：`Star_particles.png`，散得更开、活 30 tick
const BUTTER_BITS := {
	"cols": 3,
	"rows": 1,
	"row": 0,
	"frames": 3,
	"count_min": 6,
	"count_max": 10,
	"duration": 30,
	"system_duration": 30,
	"scale_min": 0.8,
	"scale_max": 1.2,
	"radius_min": 0.0,
	"radius_max": 20.0,
	"speed_min": 150.0,
	"speed_max": 150.0,
	"random_angle": true,
	"accel_y": 10.0,
	"spin_min": -200.0,
	"spin_max": 200.0,
	"random_launch_spin": true,
	"alpha": 1.0,
	"alpha_fade_from": 1.0,
}

## `melonimpact.xml` / `WinterMelonImpact.xml`：9 帧、15 颗、50 tick
const MELON_SPLASH := {
	"cols": 9,
	"rows": 1,
	"row": 0,
	"frames": 9,
	"count": 15,
	"duration": 50,
	"system_duration": 50,
	"radius_min": 5.0,
	"radius_max": 30.0,
	"speed_min": 100.0,
	"speed_max": 200.0,
	"random_angle": true,
	"friction_x": 0.03,
	"friction_y": 0.03,
	"accel_y": 5.0,
	"spin_min": -1120.0,
	"spin_max": 1120.0,
	"random_launch_spin": true,
	"alpha_fade_from": 0.8,    ## SystemAlpha 1,80 0
}

## `BlastMark.xml`：玉米加农炮的焦痕，100 tick 系统淡出
const BLAST_MARK := {
	"cols": 1,
	"rows": 1,
	"row": 0,
	"frames": 1,
	"count": 1,
	"duration": 100,
	"system_duration": 100,
	"alpha_fade_from": 0.8,
}

## `PopcornSplash.xml`：50 颗爆米花，半径 1~50、速度 300~600
const POPCORN_SPLASH := {
	"cols": 5,
	"rows": 1,
	"row": 0,
	"frames": 5,
	"count": 50,
	"duration": 50,
	"system_duration": 50,
	"radius_min": 1.0,
	"radius_max": 50.0,
	"speed_min": 300.0,
	"speed_max": 600.0,
	"random_angle": true,
	"friction_x": 0.05,
	"friction_y": 0.05,
	"accel_y": 5.0,
	"spin_min": -720.0,
	"spin_max": 720.0,
	"random_launch_spin": true,
	"alpha_fade_from": 0.8,
}

## 火豌豆命中：`reanim/fire.reanim` 转出来的场景；原版从 t=0.25s 起播、倍率 24/12
const FIRE_SCENE := "res://assets/reanim/effects/fire/fire.tscn"
const FIRE_ANIMATION := &"fire_done"
const FIRE_SPEED := 2.0
const FIRE_SCALE := Vector2(0.7, 0.4)
const FIRE_FALLBACK_SECONDS := 1.0

## 一次命中：撞击音 + 粒子 / 火焰（僵尸闪白由 `Zombie.take_damage()` 那一路负责）
static func play(zombie: Zombie, bullet: Bullet) -> void:
	if zombie == null or not is_instance_valid(zombie) or bullet == null \
			or not is_instance_valid(bullet) or bullet.definition == null:
		return
	_play_sound(zombie, bullet.definition.id)
	_spawn_visual(zombie, bullet)
#region 音效
## 原版 `PlayImpactSound()`：主音效按弹种选，头盔再叠一层金属 / 塑料
static func _play_sound(zombie: Zombie, bullet_id: StringName) -> void:
	var primary: Array = SPLAT_FOLEY
	var use_helmet := true
	match bullet_id:
		&"pvz:kernel":
			primary = KERNEL_FOLEY
			use_helmet = false
		&"pvz:butter":
			primary = BUTTER_FOLEY
		&"pvz:fireball":
			primary = IGNITE_FOLEY
			use_helmet = false
		&"pvz:melon", &"pvz:wintermelon":
			primary = MELON_FOLEY
	if use_helmet:
		match _helmet_kind(zombie):
			&"bucket":
				_play_one(SHIELD_FOLEY)
				if bullet_id != &"pvz:butter" and bullet_id != &"pvz:melon" \
						and bullet_id != &"pvz:wintermelon":
					return
			&"cone":
				_play_one(PLASTIC_FOLEY)
	_play_one(primary)
	if bullet_id == &"pvz:cobbig":
		## 原版 `DoImpact()` 额外 `PlaySample(SOUND_DOOMSHROOM)`
		_play_one(DOOM_FOLEY)


## 桶 / 路障 / 橄榄球 / 挖矿者的头盔声。用 `helmet_max_health` 判断「这一发之前戴着头盔」，
## 防止 `take_damage()` 刚好把头盔打掉时误判成裸僵尸。
static func _helmet_kind(zombie: Zombie) -> StringName:
	if zombie == null or zombie.helmet_max_health <= 0:
		return &""
	if zombie.definition != null and zombie.definition.helmet_kind != &"":
		return zombie.definition.helmet_kind
	if zombie.id == &"pvz:football" or zombie.id == &"pvz:digger":
		return &"cone"
	return &""


static func _play_one(paths: Array) -> void:
	if paths.is_empty():
		return
	var path := String(paths[randi() % paths.size()])
	SoundManager.play_sfx_with_pool(AssetRegistry.get_audio(path))
#endregion
#region 粒子 / 火焰
static func _spawn_visual(zombie: Zombie, bullet: Bullet) -> void:
	var definition := bullet.definition
	var last_pos := bullet.position - bullet.velocity * 0.01  ## 原版 mPosX - mVelX
	var parent: Node = bullet.get_parent()
	var at: Vector2
	match definition.id:
		&"pvz:melon":
			_spawn_system(parent, last_pos + Vector2(30.0, 30.0), _with_texture(
					MELON_SPLASH, "res://pak/images/Melonpult_particles.png"))
			return
		&"pvz:wintermelon":
			_spawn_system(parent, last_pos + Vector2(30.0, 30.0), _with_texture(
					MELON_SPLASH, "res://pak/images/WinterMelon_particles.png"))
			return
		&"pvz:cobbig":
			var blast := bullet.position + Vector2(80.0, 40.0)
			_spawn_system(parent, blast, _with_texture(BLAST_MARK,
					"res://pak/particles/BlastMark.png"))
			_spawn_system(parent, blast, _with_texture(POPCORN_SPLASH,
					"res://pak/images/CobCannon_popcorn.png"))
			return
		&"pvz:fireball":
			_spawn_fire(parent, bullet.position + Vector2(38.0, -20.0))
			return
	var style := _style_for(definition.id)
	if style == &"":
		return
	## 原版 `AddAttachedParticle()` 挂在僵尸身上（跟着走）；僵王 / 未入树时退回世界坐标
	if zombie.is_boss() or not zombie.is_inside_tree():
		at = _world_offset(bullet, style, last_pos)
	else:
		parent = zombie
		at = _attached_offset(zombie, bullet, style, last_pos)
	for emitter: Dictionary in _emitters(style):
		_spawn_system(parent, at, emitter)


static func _style_for(bullet_id: StringName) -> StringName:
	match bullet_id:
		&"pvz:pea", &"pvz:zombie_pea", &"pvz:spike":
			## pak 缺 SpikeSplat.xml，尖刺借豌豆溅痕近似
			return &"pea"
		&"pvz:snowpea":
			return &"snowpea"
		&"pvz:star", &"pvz:cabbage", &"pvz:kernel", &"pvz:butter":
			return &"star"
		&"pvz:puff":
			return &"puff"
		_:
			## 篮球原版没有 splat emitter；其它弹种在上面已单独处理
			return &""


static func _emitters(style: StringName) -> Array[Dictionary]:
	var textures: Array = SPLAT_TEXTURES.get(style, [])
	if textures.is_empty():
		return []
	var result: Array[Dictionary] = []
	var splat_path := String(textures[0])
	var bits_path := String(textures[1])
	if splat_path != "":
		result.append(_with_texture(SPLAT_MARK, splat_path))
	if bits_path != "":
		var bits: Dictionary = SPLAT_BITS.duplicate()
		match style:
			&"snowpea":
				bits = SNOW_BITS.duplicate()
			&"puff":
				bits = PUFF_BITS.duplicate()
			&"butter":
				bits = BUTTER_BITS.duplicate()
		bits["texture"] = bits_path
		result.append(bits)
	return result


static func _with_texture(base: Dictionary, path: String) -> Dictionary:
	var result := base.duplicate()
	result["texture"] = path
	return result


## 挂僵尸身的局部坐标；X 用 `aSplatPos + 52 - mX`，Y 夹 20~100
static func _attached_offset(zombie: Zombie, bullet: Bullet, style: StringName,
		last_pos: Vector2) -> Vector2:
	var splat := _splat_pos(bullet, style, last_pos)
	var local := Vector2(
		splat.x + 52.0 - zombie.position.x,
		clampf(splat.y - zombie.position.y, 20.0, 100.0))
	var motion := bullet.definition.motion
	if motion == BulletDef.MOTION_BACKWARDS:
		local.x -= 80.0
	elif bullet.position.x > zombie.position.x + 40.0 and motion != BulletDef.MOTION_LOBBED:
		local.x -= 60.0
	return local


## 世界坐标（原版 `AddTodParticle()` 那一支）：抛物线弹体把溅点退回上一 tick 的 X
static func _world_offset(bullet: Bullet, style: StringName, last_pos: Vector2) -> Vector2:
	var splat := _splat_pos(bullet, style, last_pos)
	if bullet.definition.motion == BulletDef.MOTION_LOBBED:
		splat.x = last_pos.x
	return splat


static func _splat_pos(bullet: Bullet, style: StringName, last_pos: Vector2) -> Vector2:
	var splat := bullet.position + Vector2(12.0, 12.0)
	match style:
		&"pea", &"snowpea":
			splat.x -= 15.0
		&"puff":
			splat.x -= 20.0
		&"star":
			if bullet.definition.id == &"pvz:cabbage" \
					or bullet.definition.id == &"pvz:kernel":
				splat = last_pos + Vector2(-38.0, 23.0)
			elif bullet.definition.id == &"pvz:butter":
				splat = last_pos + Vector2(-20.0, 63.0)
	return splat


static func _spawn_system(parent: Node, at: Vector2, definition: Dictionary) -> void:
	TodParticle.spawn(parent, at, definition)


## 火豌豆：`fire_done` 从原版 t=0.25s（第 3 帧）起播，倍率 2 = 原版 24 fps / 12 fps
static func _spawn_fire(parent: Node, at: Vector2) -> void:
	if parent == null or not is_instance_valid(parent):
		return
	var animator := ReanimAnimator.new()
	if not animator.setup_scene(FIRE_SCENE, "BulletImpact"):
		animator.free()
		return
	parent.add_child(animator)
	animator.position = at
	animator.scale = FIRE_SCALE
	if not animator.play(FIRE_ANIMATION, false, FIRE_SPEED):
		animator.queue_free()
		return
	animator.animation_finished.connect(func(_name: StringName):
		if is_instance_valid(animator):
			animator.queue_free())
	## 动画信号丢了也要收场，别把一次性特效留在场上
	if animator.is_inside_tree():
		animator.get_tree().create_timer(FIRE_FALLBACK_SECONDS).timeout.connect(func():
			if is_instance_valid(animator):
				animator.queue_free())
#endregion
