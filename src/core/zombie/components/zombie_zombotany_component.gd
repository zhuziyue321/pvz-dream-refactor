class_name ZombieZombotanyComponent
extends Node
## 植物僵尸的「植物头」：迷你游戏 植物僵尸 / 植物僵尸 2（挑战 15 / 31）的六种头。
##
## 照原版 `Zombie::ZombieInitialize()` 的 `ZOMBIE_*_HEAD` 分支：本体仍是普通僵尸的 reanim，
## 把 `anim_head1` / `anim_head2` / `anim_hair`（坚果类再加 `Zombie_tie`）藏掉，
## 再在 `anim_head1`（豌豆 / 机枪 / 窝瓜）或 `Zombie_body`（坚果 / 高坚果 / 辣椒）上
## 挂一份植物 reanim。原版用 `mOffsetX` / `mOverlayMatrix` 摆的头，这里用一个
## 「挂件外层（跟 track 走）+ 姿势内层（旋转 / 镜像 / 缩放）」两层节点还原。
##
## 行为（`Zombie::UpdateZombiePeaHead()` 等，tick 按 100/s 折成时间）：
##   · 豌豆：150 tick 一轮，剩 35 播 `shooting`，到 0 回 `head_idle` 并朝左发一颗僵尸豌豆；
##   · 机枪：150 tick 一轮，剩 100 播 `shooting`，100/68/51/35/18 各发一颗（一轮 4 发）；
##   · 辣椒：走 `275 + Rand(175)` 像素的路（×2 慢速系数）后原地爆炸，烧掉本行所有植物、
##     铺 12 团火、震屏，自己当场死；
##   · 窝瓜：啃到植物就起跳，砸下去把那一格植物砸扁，再把自己砸死；
##   · 坚果 / 高坚果：头盔就是植物头，血量跌破 2/3、1/3 换裂纹贴图，头盔打空时整颗头消失。
##
## 差异（本仓库没有原版 `Zombie_zombotany` reanim / `Zombie_zombotany_body` 轨道）：
## 六种头统一挂到普通僵尸的 `Anim_head1`（它的基准位就在头顶，与原版那根专用轨道的落点最接近），
## 头的偏移仍用原版 `TodScaleRotateTransformMatrix` 的数字。

## 原版逻辑帧率
const TICKS_PER_SECOND := 100.0
## R2GA 导出的动画按 reanim 的 12 fps 打帧
const REANIM_FPS := 12.0
## 原版 `ZOMBIE_LIMP_SPEED_FACTOR`：辣椒倒计时按走速再乘 2
const LIMP_SPEED_FACTOR := 2
## 原版 `aDistance = 275 + Rand(175)`（辣椒僵尸要走多远才炸）
const JALAPENO_DISTANCE_MIN := 275.0
const JALAPENO_DISTANCE_RANGE := 175.0
## 原版 `UpdateZombiePeaHead()`：150 tick 一轮、剩 35 播射击
const PEA_CYCLE_TICKS := 150
const PEA_SHOOT_TICK := 35
## 原版 `UpdateZombieGatlingHead()`：150 tick 一轮、剩 100 播射击、四个出膛点
const GATLING_CYCLE_TICKS := 150
const GATLING_SHOOT_TICK := 100
const GATLING_FIRE_TICKS: Array[int] = [68, 51, 35, 18]
## 原版窝瓜：起跳 95 tick、下落 10 tick、落地后停 100 tick 再自毁
const SQUASH_RISE_TICKS := 95
const SQUASH_FALL_TICKS := 10
const SQUASH_DONE_TICKS := 100
## 窝瓜起跳高度 / 砸下多深（原版 `aPosY` 0 → -20，再 -20 → +74）
const SQUASH_LIFT := 20.0
const SQUASH_DROP := 74.0
## 砸击伤害（原版 `DoSquashDamage()` 的 1800，见 `Plant::SquashZombies`）
const SQUASH_DAMAGE := 1800
## 窝瓜砸下去走 `TYPE_SQUISH`（原版 `SquishAllInSquare(...)` → `Plant::Squish()`，不看血量）
## 辣椒烧植物按「打掉剩余血量」结算（原版 `Plant::ApplyBurn()` 也是直接烧死）
## 原版 `DoFwoosh()`：12 团火、`x = 750 * i / 11 + 10`、`y = 行 y - 10`
const FWOOSH_COUNT := 12
const FWOOSH_SPAN := 750.0
const FWOOSH_X_OFFSET := 10.0
const FWOOSH_Y_OFFSET := -10.0
const FWOOSH_SWITCH_SECONDS := 0.5
const FWOOSH_TOTAL_SECONDS := 1.0
## 辣椒爆炸震屏（原版 `ShakeBoard(3, -4)`）
const JALAPENO_SHAKE := Vector2(3.0, -4.0)
## 窝瓜落地震屏（原版 `ShakeBoard(1, 4)`）
const SQUASH_SHAKE := Vector2(1.0, 4.0)

const THROW_SOUND := "res://pak/sounds/throw.ogg"
const REVERSE_EXPLOSION_SOUND := "res://pak/sounds/reverse_explosion.ogg"
const JALAPENO_IGNITE_SOUND := "res://pak/sounds/jalapeno.ogg"
const JUICY_SOUND := "res://pak/sounds/juicy.ogg"
const THUMP_SOUND := "res://pak/sounds/thump.ogg"

const ZOMBIE_PEA_BULLET := &"pvz:zombie_pea"

## 六种头的挂载参数：scene/anim/label + 挂点 track + 原版 `TodScaleRotateTransformMatrix` 的
## 平移 / 镜像缩放。`offset` 是 track 基准姿势下的平移，`scale.x` 负值 = 头朝左（原版镜像）。
const HEADS := {
	&"pea": {
		"scene": "res://assets/reanim/plants/peashooter/PeaShooterSingle.tscn",
		"label": "PeaShooterSingle",
		"anim": &"PeaShooterSingle_head_idle",
		"track": &"Anim_head1",
		"offset": Vector2(65.0, -5.0),
		"scale": Vector2(-1.0, 1.0),
	},
	&"gatling": {
		"scene": "res://assets/reanim/plants/gatling_pea/GatlingPea.tscn",
		"label": "GatlingPea",
		"anim": &"GatlingPea_head_idle",
		"track": &"Anim_head1",
		"offset": Vector2(65.0, -5.0),
		"scale": Vector2(-1.0, 1.0),
	},
	&"wallnut": {
		"scene": "res://assets/reanim/plants/wall_nut/Wallnut.tscn",
		"label": "Wallnut",
		"anim": &"Wallnut_idle",
		"track": &"Anim_head1",
		"offset": Vector2(50.0, 0.0),
		"scale": Vector2(-0.8, 0.8),
	},
	&"tallnut": {
		"scene": "res://assets/reanim/plants/tall_nut/Tallnut.tscn",
		"label": "Tallnut",
		"anim": &"Tallnut_idle",
		"track": &"Anim_head1",
		"offset": Vector2(37.0, 0.0),
		"scale": Vector2(-0.8, 0.8),
	},
	&"jalapeno": {
		"scene": "res://assets/reanim/plants/jalapeno/Jalapeno.tscn",
		"label": "Jalapeno",
		"anim": &"Jalapeno_idle",
		"track": &"Anim_head1",
		"offset": Vector2(55.0, -5.0),
		"scale": Vector2(-1.0, 1.0),
	},
	&"squash": {
		"scene": "res://assets/reanim/plants/squash/Squash.tscn",
		"label": "Squash",
		"anim": &"Squash_idle",
		"track": &"Anim_head1",
		"offset": Vector2(55.0, -15.0),
		"scale": Vector2(-0.75, 0.75),
	},
}

## 头的三种状态（窝瓜会用后三种，其余两种只用 PRE_LAUNCH 与 DONE）
enum Phase {
	PRE_LAUNCH,
	SQUASH_RISING,
	SQUASH_FALLING,
	SQUASH_DONE,
	DONE,
}

var _zombie: Zombie = null
var _kind: StringName = &""
var _config: Dictionary = {}
## 跟 track 走的外层节点（`ZombieAnimator.attach_to_track` 管它的 transform）
var _attach: Node2D = null
## 姿势内层：原版的旋转 + 镜像 + 缩放，挂件的层级不受 animator 每帧覆盖
var _pose: Node2D = null
## 植物头的动画器
var _head: ReanimAnimator = null
## 坚果裂纹贴图用的 sprite（`Anim_idle`）
var _nut_sprite: Sprite2D = null
var _cracked_index := 0
var _phase: Phase = Phase.PRE_LAUNCH
## 当前阶段的剩余 tick（原版 `mPhaseCounter`）
var _phase_ticks := 0
var _tick_accum := 0.0
var _started := false
var _finished := false
## 窝瓜起跳前的头位置（lawn 坐标）与落点
var _squash_from := Vector2.ZERO
var _squash_to := Vector2.ZERO
var _squash_col := -1


func setup(host: Zombie, kind: StringName) -> void:
	_zombie = host
	_kind = kind
	_config = HEADS.get(kind, {})
	if _config.is_empty():
		Log.error("植物僵尸：未知的植物头种类 %s" % String(kind))
		return
	if kind == &"jalapeno":
		## 原版 `mPhaseCounter = (int)(aDistance / mVelX) * ZOMBIE_LIMP_SPEED_FACTOR`
		var distance := JALAPENO_DISTANCE_MIN + randf() * JALAPENO_DISTANCE_RANGE
		var speed := host.walk.speed if host.walk != null else ZombieDef.DEFAULT_WALK_SPEED_MIN
		_phase_ticks = int(distance / maxf(speed, 0.01)) * LIMP_SPEED_FACTOR
	else:
		_phase_ticks = PEA_CYCLE_TICKS if kind == &"pea" else GATLING_CYCLE_TICKS


## 入树后挂头：必须在 `Zombie._ready()` 的 `play_walk()` 之后调，基准姿势才取对
func start() -> void:
	if _config.is_empty() or _started or _zombie == null or _zombie.animator == null:
		return
	_started = true
	var zombie_animator := _zombie.animator as ZombieAnimator
	if zombie_animator == null:
		return
	_attach = Node2D.new()
	_attach.name = "ZombotanyHead"
	_pose = Node2D.new()
	_pose.name = "Pose"
	_pose.rotation = 0.2
	_pose.scale = _config["scale"] as Vector2
	_head = ReanimAnimator.new()
	_head.name = "Head"
	_pose.add_child(_head)
	_attach.add_child(_pose)
	zombie_animator.attach_to_track(_attach, _config["track"] as StringName,
			_config["offset"] as Vector2)
	if not _head.setup_scene(_config["scene"] as String, _config["label"] as String):
		Log.warn("植物僵尸：%s 的植物头建不起来" % _config["label"])
		return
	## `_ground` 是植物脚下的土台：动画会把它切回 visible，改压 alpha 才不会被盖回来
	_hide_ground()
	_head.play(_config["anim"] as StringName, true, 15.0 / REANIM_FPS)
	_cache_nut_sprite()
	## 僵尸死亡时把飞出去的头（窝瓜）一起收掉；头一般挂在本体上，会跟着一起释放
	if not _zombie.died.is_connected(release):
		_zombie.died.connect(release)


## 坚果 / 高坚果：缓存 `Anim_idle`，按头盔血量换裂纹贴图
func _cache_nut_sprite() -> void:
	if _kind != &"wallnut" and _kind != &"tallnut":
		return
	_nut_sprite = _head.find_child("Anim_idle", true, false) as Sprite2D
	if _nut_sprite == null:
		Log.warn("植物僵尸：%s 没有 Anim_idle，裂纹贴图跳过" % _config["label"])


func _hide_ground() -> void:
	var ground := _head.find_child("_ground", true, false) as Sprite2D
	if ground != null:
		ground.modulate.a = 0.0


func _process(delta: float) -> void:
	if not _started or _finished or _zombie == null or not is_instance_valid(_zombie):
		return
	if not _zombie.is_alive():
		return
	if _nut_sprite != null:
		_update_nut_cracks()
	if _kind == &"squash" and _phase == Phase.PRE_LAUNCH:
		_try_launch_squash()
		return
	if not _zombie.has_head() and _phase != Phase.SQUASH_RISING \
			and _phase != Phase.SQUASH_FALLING and _phase != Phase.SQUASH_DONE:
		return
	_tick_accum += delta * TICKS_PER_SECOND
	var steps := mini(int(_tick_accum), 20)
	if steps <= 0:
		return
	_tick_accum -= float(steps)
	for _i in steps:
		_step()
		if _finished:
			return


## 一 tick 的行为推进（原版 `Zombie::Update()` 先 mPhaseCounter-- 再调各 UpdateZombie*）
func _step() -> void:
	match _kind:
		&"pea":
			_advance_pea()
		&"gatling":
			_advance_gatling()
		&"jalapeno":
			_advance_jalapeno()
		&"squash":
			_advance_squash()


#region 豌豆 / 机枪
func _advance_pea() -> void:
	if _phase_ticks > 0:
		_phase_ticks -= 1
	if _phase_ticks == PEA_SHOOT_TICK:
		_head.play(&"PeaShooterSingle_shooting", false, 35.0 / REANIM_FPS)
	elif _phase_ticks == 0:
		_head.play(&"PeaShooterSingle_head_idle", true, 15.0 / REANIM_FPS)
		_fire_pea()
		_phase_ticks = PEA_CYCLE_TICKS


func _advance_gatling() -> void:
	if _phase_ticks > 0:
		_phase_ticks -= 1
	if _phase_ticks == GATLING_SHOOT_TICK:
		_head.play(&"GatlingPea_shooting", false, 38.0 / REANIM_FPS)
	elif GATLING_FIRE_TICKS.has(_phase_ticks):
		_fire_pea()
	elif _phase_ticks == 0:
		_head.play(&"GatlingPea_head_idle", true, 15.0 / REANIM_FPS)
		_phase_ticks = GATLING_CYCLE_TICKS


## 原版出膛点：`mPos + headTrack 当前平移 + (-9, +6)`，往左飞（`MOTION_BACKWARDS`）
func _fire_pea() -> void:
	## 战场层是 `Node`（前院是 Control，`battle_manager.get_battlefield()` 只保证 Node），
	## 坐标统一用 `CanvasItem.get_global_transform()` 换算，别假设 Node2D
	var parent := _zombie.get_parent() as CanvasItem
	if parent == null:
		return
	_play(THROW_SOUND)
	## 原版出膛点 = 头 track 当前位置 + (-9, +6)；挂件原点是 track + offset(65, -5)，折回来就是 +(-74, +11)
	var from := _attach.global_position + Vector2(-74.0, 11.0)
	## 僵尸没列，影子按自己这一行的行顶算（原版 `GridToPixelY(gridX, row) + 67`）
	var map := _zombie.find_battle_map()
	var shadow := NAN
	if map != null and _zombie.lane >= 0:
		shadow = map.grid_to_pixel(0, _zombie.lane).y + Bullet.SHADOW_GROUND_OFFSET
	var bullet := BulletRegistry.spawn(ModLoader.registries, ZOMBIE_PEA_BULLET,
			parent.get_global_transform().affine_inverse() * from,
			Entity.Faction.ZOMBIE, _zombie, 0, null, shadow)
	if bullet == null:
		Log.warn("植物僵尸：僵尸豌豆建不出来")
		return
	bullet.set_cell(_zombie.lane)
	parent.add_child(bullet)
#endregion


#region 辣椒
func _advance_jalapeno() -> void:
	if _phase_ticks > 0:
		_phase_ticks -= 1
	if _phase_ticks <= 100 and _pose != null:
		## 原版 `mShakeOffsetX/Y = RandRangeFloat(-1, 1)`：头开始抖
		_pose.position = Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0))
		if _phase_ticks == 100:
			_head.play(&"Jalapeno_explode", false, 35.0 / REANIM_FPS)
			_play(REVERSE_EXPLOSION_SOUND)
	if _phase_ticks == 0:
		_explode_jalapeno()


func _explode_jalapeno() -> void:
	_finished = true
	_play(JALAPENO_IGNITE_SOUND)
	_play(JUICY_SOUND)
	_burn_row_plants()
	_spawn_fwoosh()
	_shake_camera(JALAPENO_SHAKE)
	## 原版 `DieNoLoot()`：僵尸当场死，不掉战利品
	_zombie.die()


## 原版 `UpdateZombieJalapenoHead()`：把本行所有「站在地上」的植物烧死
func _burn_row_plants() -> void:
	var parent := _zombie.get_parent()
	if parent == null:
		return
	for child: Node in parent.get_children():
		var plant := child as Plant
		if plant == null or not plant.is_alive() or plant.lane != _zombie.lane:
			continue
		## 原版 `ApplyBurn()` 直接把这株植物判死，不按血量扣
		plant.take_damage(DamageKeys.create(maxi(plant.health.current, 1), _zombie, 0,
				DamageKeys.TYPE_FIRE))
	var map := _zombie.find_battle_map()
	if map != null:
		map.melt_ice_row(_zombie.lane)


## 整行 12 团火（与火爆辣椒同一套 `DoFwoosh` 表现）
func _spawn_fwoosh() -> void:
	var parent := _zombie.get_parent() as Node
	if parent == null:
		return
	var row_y := _zombie.position.y
	var map := _zombie.find_battle_map()
	if map != null:
		row_y = map.grid_to_pixel(0, _zombie.lane).y
	## `row_y` 是地图坐标；战场层可能是 Control，折到父节点本地坐标再摆
	var to_parent := Transform2D.IDENTITY
	var parent_canvas := parent as CanvasItem
	var map_canvas := map as CanvasItem
	if parent_canvas != null and map_canvas != null:
		to_parent = parent_canvas.get_global_transform().affine_inverse() \
				* map_canvas.get_global_transform()
	for index in FWOOSH_COUNT:
		var at := Vector2(FWOOSH_X_OFFSET + FWOOSH_SPAN * index / float(FWOOSH_COUNT - 1),
				row_y + FWOOSH_Y_OFFSET)
		OneShotEffect.spawn_fire(parent, to_parent * at, _zombie.z_index + 1,
				FWOOSH_SWITCH_SECONDS, FWOOSH_TOTAL_SECONDS)
#endregion


#region 窝瓜
## 只在「正在啃植物」时起跳（原版 `mHasHead && mIsEating && PHASE_SQUASH_PRE_LAUNCH`）
func _try_launch_squash() -> void:
	if not _zombie.has_head() or not _zombie.is_eating():
		return
	if _zombie.eat == null:
		return
	var target := _zombie.eat.target as Plant
	if target == null:
		return
	_squash_col = target.col
	_zombie.stop_eating()
	_zombie.state = Zombie.State.STUN
	if _zombie.walk != null:
		_zombie.walk.passive = true
	_zombie.set_eat_blocked(true)
	_head.play(&"Squash_jumpup", false, 24.0 / REANIM_FPS)
	## 原版 `AttachmentDetach()`：头从 body 上摘下来，自己飞
	_detach_head()
	_phase = Phase.SQUASH_RISING
	_phase_ticks = SQUASH_RISE_TICKS
	_squash_from = _attach.position
	_squash_to = _squash_from
	var map := _zombie.find_battle_map()
	if map != null and _squash_col >= 0:
		var cell := map.grid_to_pixel(_squash_col, _zombie.lane)
		_squash_to.x = cell.x + 70.0


## 把挂件从僵尸 reanim 上摘下来，改挂到战场层（原版头变成独立 reanim）
func _detach_head() -> void:
	var zombie_animator := _zombie.animator as ZombieAnimator
	if zombie_animator != null:
		zombie_animator.detach_from_track(_attach)
	## 战场层是 Node（可能为 Control），只要求能挂子节点；坐标靠 global_transform 保持
	var lawn := _zombie.get_parent()
	if lawn == null or _attach.get_parent() == null:
		return
	var world := _attach.global_transform
	_attach.get_parent().remove_child(_attach)
	lawn.add_child(_attach)
	_attach.global_transform = world
	_attach.z_index = _zombie.z_index + 1


func _advance_squash() -> void:
	match _phase:
		Phase.SQUASH_RISING:
			_phase_ticks -= 1
			var t := 1.0 - float(_phase_ticks) / float(SQUASH_RISE_TICKS)
			var e := t * t * (3.0 - 2.0 * t)
			_attach.position = _squash_from.lerp(_squash_to, e) + Vector2(0.0, -SQUASH_LIFT * e)
			if _phase_ticks == 0:
				_head.play(&"Squash_jumpdown", false, 60.0 / REANIM_FPS)
				_phase = Phase.SQUASH_FALLING
				_phase_ticks = SQUASH_FALL_TICKS
		Phase.SQUASH_FALLING:
			_phase_ticks -= 1
			var t := 1.0 - float(_phase_ticks) / float(SQUASH_FALL_TICKS)
			_attach.position = Vector2(_squash_to.x,
					_squash_from.y - SQUASH_LIFT + SQUASH_DROP * t)
			if _phase_ticks == 2:
				_squish_cell()
			if _phase_ticks == 0:
				_phase = Phase.SQUASH_DONE
				_phase_ticks = SQUASH_DONE_TICKS
				_shake_camera(SQUASH_SHAKE)
				_play(THUMP_SOUND)
		Phase.SQUASH_DONE:
			_phase_ticks -= 1
			if _phase_ticks == 0:
				_finished = true
				_free_head()
				## 原版 `TakeDamage(1800, 9U)`：窝瓜把自己也砸死
				_zombie.die()


## 原版 `SquishAllInSquare()`：砸那一格上的植物（含叠在花盆 / 莲叶上的）
func _squish_cell() -> void:
	var parent := _zombie.get_parent()
	if parent == null or _squash_col < 0:
		return
	for child: Node in parent.get_children():
		var plant := child as Plant
		if plant == null or not plant.is_alive():
			continue
		if plant.lane == _zombie.lane and plant.col == _squash_col:
			## 原版 `Plant::Squish()` 不看血量：走 `TYPE_SQUISH` 才会压扁而不是扣血。
			## 数量取原版 `SquishAllInSquare` 的 1800 —— `take_damage()` 会先掐掉 <= 0 的伤害
			plant.take_damage(DamageKeys.create(1800, _zombie, 0, DamageKeys.TYPE_SQUISH))
#endregion


#region 坚果裂纹
## 原版 `GetHelmDamageIndex()`：< 1/3 → 2、< 2/3 → 1；只有坚果 / 高坚果有
func _update_nut_cracks() -> void:
	if _zombie.helmet_max_health <= 0:
		return
	var index := 0
	if float(_zombie.helmet_health) < float(_zombie.helmet_max_health) / 3.0:
		index = 2
	elif float(_zombie.helmet_health) < float(_zombie.helmet_max_health) * 2.0 / 3.0:
		index = 1
	if index == _cracked_index:
		return
	_cracked_index = index
	_nut_sprite.texture = AssetRegistry.get_texture(_crack_path(index))


func _crack_path(index: int) -> String:
	var prefix := "Wallnut" if _kind == &"wallnut" else "Tallnut"
	return "res://pak/reanim/%s_cracked%d.png" % [prefix, clampi(index, 1, 2)]
#endregion


#region 收场
## 头被打掉（僵尸本体掉头）：原版只把 `mHasHead` 置 false，植物头还留着——什么都不做
func on_head_lost() -> void:
	pass


## 头盔（坚果壳）被打碎：摘掉植物头，连裂纹贴图一起消失
func break_head() -> void:
	_finished = true
	_free_head()


## 掉落清理（僵尸死亡 / 收场时由宿主调）
func release() -> void:
	_finished = true
	_free_head()


func _free_head() -> void:
	if _attach == null or not is_instance_valid(_attach):
		return
	if _zombie != null and is_instance_valid(_zombie):
		var zombie_animator := _zombie.animator as ZombieAnimator
		if zombie_animator != null:
			zombie_animator.detach_from_track(_attach)
	_attach.queue_free()
	_attach = null
#endregion


func _play(path: String) -> void:
	if _zombie == null or not _zombie.is_inside_tree():
		return
	var stream := AssetRegistry.get_audio(path)
	if stream == null:
		return
	SoundManager.play_foley(stream)


func _shake_camera(amount: Vector2) -> void:
	if _zombie == null or not _zombie.is_inside_tree():
		return
	var camera := _zombie.get_viewport().get_camera_2d() as BattleCamera
	if camera != null:
		camera.shake(amount)
