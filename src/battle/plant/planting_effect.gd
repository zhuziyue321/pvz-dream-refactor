class_name PlantingEffect
extends Node2D
## 种植特效：原版 `Board::DoPlantingEffects()`（`Lawn/Board.cpp`）的那一套「撒土 / 溅水」。
##
## 两种外观按**种在哪**二选一：
##   · 草地 → `PARTICLE_PLANTING`（`pak/particles/Planting.xml`，贴图 `IMAGE_DIRTSMALL` 泥土团）；
##   · 水面 → `PARTICLE_PLANTING_POOL`（`pak/particles/PlantingPool.xml`，贴图 `IMAGE_WATERPARTICLE` 水花）。
## 音效同一时刻播（原版 `FOLEY_PLANT` / `FOLEY_PLANT_WATER`；屋顶种花盆是 `FOLEY_CERAMIC`、不撒粒子）。
##
## **一次调用 = 一个临时节点**：`spawn()` 建好、撒完、自己 `queue_free()`，调用方不用管回收。
##
## 参数逐项照原版粒子表（**原版 tick 100 次/秒**，速度 / 自转 / 加速度一律是「每 tick」口径）：
##   · `LaunchSpeed` / `ParticleSpinSpeed` / `Acceleration` 运行时 ×0.01；
##   · `LaunchAngle` 单位是度，**0 = 正下方**（原版按 `sin` 取 x、`cos` 取 y），110~250 即向上撒开；
##   · `Friction` 每 tick 直接把速度乘 `1 - f`，先摩擦后加速度（顺序照 `UpdateParticleField()`）；
##   · `SystemAlpha "1,85 0"`：生命前 85% 全不透明，最后 15% 线性淡到 0；
##   · 每颗粒子开局随机定格一帧（原版没开 `Animated`，`mImageFrame = Rand(mImageFrames)`），
##     所以这里按帧切区域画一次，不逐帧换图。
##
## 绘制 = 原版的「居中 + 旋转 + 等比缩放」：`draw_set_transform()` + `draw_texture_rect_region()`，
## 比建 8~16 个 `Sprite2D` 省事。层级挂在草坪层（原版板坐标），`z_index` 压在植物 / 僵尸之上
## （原版 `RENDER_LAYER_TOP`；实体 `z_index` 最多 6 行 × `Entity.Z_INDEX_STEP`）。

## 原版粒子系统的刷新率（`TodParticle` 每 tick 更新一次）
const TICK_RATE := 100.0
## 一帧最多补几个 tick：掉帧时宁可慢一点，也不要一次性推完整个寿命
const MAX_TICKS_PER_FRAME := 5
## 画在所有行实体之上（`RENDER_LAYER_TOP`，与 `TodParticle.DEFAULT_Z_INDEX` 同值）。
## 取 4000 是 Dream 的顶层基准：行实体最高 `5 * 50 + 45 = 295`，留足余量。
const Z_INDEX := 4000

## 泥土粒子贴图：320x80 = **8 列 × 2 行**，每格 40x40（原版 `IMAGE_DIRTSMALL`，`ImageRow = 0`）
const DIRT_TEXTURE := "res://pak/images/dirtsmall.png"
## 水花粒子贴图：240x40 = **6 列 × 1 行**，每格 40x40（原版 `IMAGE_WATERPARTICLE`）
const WATER_TEXTURE := "res://pak/images/waterparticle.png"

## 原版 `DoPlantingEffects()` 的落点：格子左上 + (41, 74)
const EFFECT_OFFSET := Vector2(41.0, 74.0)
## 睡莲：原版 `aYPos += 15`（特效点压到莲叶上）
const LILYPAD_EXTRA_Y := 15.0
## 花盆：原版 `aYPos += 30`（特效点压到盆口）
const FLOWERPOT_EXTRA_Y := 30.0
## 垫子类植物 id（只影响落点高低）
const FLOWER_POT_ID := &"pvz:flower_pot"
const LILY_PAD_ID := &"pvz:lily_pad"

## 音效（原版 `FOLEY_PLANT` / `FOLEY_PLANT_WATER` / `FOLEY_CERAMIC`）
const PLANT_FOLEY := "res://pak/sounds/plant.ogg"
const PLANT_WATER_FOLEY := "res://pak/sounds/plant_water.ogg"
const CERAMIC_FOLEY := "res://pak/sounds/ceramic.ogg"

## 草地泥土：`particles/Planting.xml` 逐字段翻译
const DIRT := {
	"texture": DIRT_TEXTURE,
	"cols": 8,
	"rows": 2,
	"row": 0,
	"frames": 8,
	"count": 8,                 ## SpawnMinActive
	"duration": 30,             ## ParticleDuration（tick）
	"system_duration": 30,      ## SystemDuration（tick）
	"scale_min": 0.7,           ## ParticleScale [.7 .9]
	"scale_max": 0.9,
	"radius_min": 0.0,          ## EmitterRadius [0 10]
	"radius_max": 10.0,
	"speed_min": 300.0,         ## LaunchSpeed [300 500]
	"speed_max": 500.0,
	"angle_min": 110.0,         ## LaunchAngle [110 250]
	"angle_max": 250.0,
	"friction_x": 0.08,         ## Field Friction (0.08, 0.08)
	"friction_y": 0.08,
	"accel_x": 0.0,             ## Field Acceleration (0, 8.0)
	"accel_y": 8.0,
	"spin_min": -520.0,         ## ParticleSpinSpeed [-520 520]
	"spin_max": 520.0,
	"random_launch_spin": true, ## RandomLaunchSpin = 1
	"alpha_fade_from": 0.85,    ## SystemAlpha 1,85 0
}

## 水面水花：`particles/PlantingPool.xml` 逐字段翻译
const WATER := {
	"texture": WATER_TEXTURE,
	"cols": 6,
	"rows": 1,
	"row": 0,
	"frames": 6,
	"count": 16,                ## SpawnMinActive
	"duration": 40,             ## ParticleDuration
	"system_duration": 40,      ## SystemDuration
	"scale_min": 0.7,           ## ParticleScale [.7 1]
	"scale_max": 1.0,
	"radius_min": 0.0,
	"radius_max": 10.0,
	"speed_min": 200.0,         ## LaunchSpeed [200 300]
	"speed_max": 300.0,
	"angle_min": 110.0,
	"angle_max": 250.0,
	"friction_x": 0.03,         ## Field Friction (0.03, 0.01)
	"friction_y": 0.01,
	"accel_x": 0.0,
	"accel_y": 8.0,
	"spin_min": -100.0,         ## ParticleSpinSpeed [-100 100]
	"spin_max": 100.0,
	"random_launch_spin": false, ## RandomLaunchSpin 未开 → 初始旋转为 0
	"alpha_fade_from": 0.85,
}

## 一颗粒子（原版 `TodParticle` 的字段子集）
class Particle:
	## 这一帧在贴图上的取图矩形
	var region: Rect2 = Rect2()
	## 相对特效原点（`mSystemCenter`）的位置，原版 `mPosition`
	var offset: Vector2 = Vector2.ZERO
	## 每 tick 的位移增量，原版 `mVelocity`
	var velocity: Vector2 = Vector2.ZERO
	## 当前旋转（弧度），原版 `mSpinPosition`
	var spin: float = 0.0
	## 每 tick 的旋转增量（弧度），原版 `mSpinVelocity` + `ParticleSpinSpeed × 0.01` 的合成结果
	var spin_speed: float = 0.0
	## 等比缩放，原版 `ParticleScale`
	var scale: float = 1.0
	## 已经活了几个 tick
	var age: int = 0
	## 总共能活几个 tick（`ParticleDuration`）
	var duration: int = 1

## 本次用的参数表（`DIRT` / `WATER` 之一）
var _definition: Dictionary = {}
## 本次播的音效路径
var _foley := ""
## 粒子贴图（整张图，按帧切区域画）
var _texture: Texture2D = null
## 单帧尺寸（40x40，由贴图尺寸 ÷ 列行算出）
var _cel_size := Vector2(40.0, 40.0)
## 可用的取图矩形（按 `frames` 从第 `row` 行切）
var _regions: Array[Rect2] = []
## 活着的粒子
var _particles: Array[Particle] = []
## 系统已活 tick 数（原版 `mSystemAge`，从 -1 起，第一次更新前进到 0）
var _system_age := -1
## 本 tick 的系统不透明度（原版 `SystemAlpha` 轨道的输出）
var _alpha := 1.0
## tick 累积（每帧按 `delta × TICK_RATE` 攒，攒够 1 就推一 tick）
var _accum := 0.0


#region 对外入口
## 种下一株植物后播一次种植特效（原版 `Board::AddPlant()` → `DoPlantingEffects()`）
##
## [param parent] 特效挂哪：草坪层（`Lawn`，坐标 = 原版 800x600 板坐标）
## [param plant_anchor] 这一格植物的落位锚点（`BattleMap.get_plant_anchor()`）
## [param plant_id] 植物 id：睡莲 / 花盆把特效点往下压（原版 `aYPos += 15 / 30`）
## [param in_pool] 是不是种在水面（决定水花还是泥土）
## [param on_roof] 是不是屋顶（屋顶种花盆原版只播陶瓷音效、不撒泥）
## 返回建好的节点（已入树）；原版这一支不撒粒子时返回 null（音效仍然会播）
static func spawn(parent: Node, plant_anchor: Vector2, plant_id: StringName,
		in_pool: bool, on_roof: bool) -> PlantingEffect:
	if parent == null:
		return null
	var foley := PLANT_FOLEY
	var definition := DIRT
	if in_pool:
		foley = PLANT_WATER_FOLEY
		definition = WATER
	elif plant_id == FLOWER_POT_ID and on_roof:
		## 原版：`BACKGROUND_5_ROOF` / `BACKGROUND_6_BOSS` 上种花盆走陶瓷音效这一支
		_play_foley(CERAMIC_FOLEY)
		return null
	var effect := PlantingEffect.new()
	effect.name = "PlantingEffect"
	effect._definition = definition
	effect._foley = foley
	effect.position = plant_anchor + _offset_for(plant_id)
	parent.add_child(effect)
	return effect
#endregion


func _ready() -> void:
	z_index = Z_INDEX
	_play_foley(_foley)
	if not _setup_particles():
		queue_free()
		return
	set_process(true)


#region 装配
## 取贴图、切帧、撒第一批粒子；取不到贴图返回 false（已打日志）
func _setup_particles() -> bool:
	var path := String(_definition.get("texture", ""))
	_texture = AssetRegistry.get_texture(path)
	if _texture == null:
		Log.error("种植特效：取不到粒子贴图 %s" % path)
		return false
	var cols := maxi(int(_definition.get("cols", 1)), 1)
	var rows := maxi(int(_definition.get("rows", 1)), 1)
	var texture_size := _texture.get_size()
	_cel_size = Vector2(texture_size.x / float(cols), texture_size.y / float(rows))
	var frames := mini(int(_definition.get("frames", cols)), cols)
	var row := clampi(int(_definition.get("row", 0)), 0, rows - 1)
	_regions.clear()
	for frame in frames:
		_regions.append(Rect2(Vector2(float(frame) * _cel_size.x, float(row) * _cel_size.y),
			_cel_size))
	if _regions.is_empty():
		Log.error("种植特效：帧表为空（%s）" % path)
		return false
	## 原版一次「补足到 SpawnMinActive 个」，这批粒子同时出生、各自的随机量互不相同
	for _i in int(_definition.get("count", 1)):
		_particles.append(_make_particle())
	queue_redraw()
	return true


## 造一颗粒子：随机帧 / 随机缩放 / 随机发射角与初速 / 随机自转；建完当帧先走一步
## （原版 `SpawnParticle()` 末尾会调一次 `UpdateParticle()`）
func _make_particle() -> Particle:
	var particle := Particle.new()
	var angle := deg_to_rad(randf_range(
		float(_definition.get("angle_min", 0.0)), float(_definition.get("angle_max", 0.0))))
	var direction := Vector2(sin(angle), cos(angle))
	var radius := randf_range(
		float(_definition.get("radius_min", 0.0)), float(_definition.get("radius_max", 0.0)))
	var speed := randf_range(
		float(_definition.get("speed_min", 0.0)), float(_definition.get("speed_max", 0.0))) * 0.01
	particle.region = _regions[randi() % _regions.size()]
	particle.offset = direction * radius
	particle.velocity = direction * speed
	particle.scale = randf_range(
		float(_definition.get("scale_min", 1.0)), float(_definition.get("scale_max", 1.0)))
	if bool(_definition.get("random_launch_spin", false)):
		particle.spin = randf() * TAU
	particle.spin_speed = deg_to_rad(randf_range(
		float(_definition.get("spin_min", 0.0)), float(_definition.get("spin_max", 0.0))) * 0.01)
	particle.duration = maxi(int(_definition.get("duration", 1)), 1)
	_advance(particle)
	return particle


## 原版落点偏移：格子左上 + (41, 74)，睡莲 / 花盆再往下压
static func _offset_for(plant_id: StringName) -> Vector2:
	var offset := EFFECT_OFFSET
	if plant_id == LILY_PAD_ID:
		offset.y += LILYPAD_EXTRA_Y
	elif plant_id == FLOWER_POT_ID:
		offset.y += FLOWERPOT_EXTRA_Y
	return offset


## 播一条 foley（走 `AssetRegistry` 缓存 + 音效池）
static func _play_foley(path: String) -> void:
	if path.is_empty():
		return
	SoundManager.play_sfx_with_pool(AssetRegistry.get_audio(path))
#endregion


#region 推进
func _process(delta: float) -> void:
	_accum += delta * TICK_RATE
	var ticks := mini(floori(_accum), MAX_TICKS_PER_FRAME)
	if ticks <= 0:
		return
	_accum = minf(_accum - float(ticks), float(MAX_TICKS_PER_FRAME))
	for _i in ticks:
		_tick()


## 推一 tick：系统进度前进、每颗粒子走一步、走完的摘掉，全没了就释放自己
func _tick() -> void:
	_system_age += 1
	_alpha = _evaluate_alpha()
	var alive: Array[Particle] = []
	for particle: Particle in _particles:
		if _advance(particle):
			alive.append(particle)
	_particles = alive
	if _particles.is_empty():
		queue_free()
		return
	queue_redraw()


## 推进一颗粒子（顺序照原版 `TodParticleEmitter::UpdateParticle()`）；
## 返回 false = 这一颗到此为止（原版把粒子从发射器里删掉）
func _advance(particle: Particle) -> bool:
	if particle.age >= particle.duration:
		return false
	## 粒子场：先摩擦（速度 ×(1-f)），后加速度（+0.01 × a）
	var velocity := Vector2(
		particle.velocity.x * (1.0 - float(_definition.get("friction_x", 0.0))),
		particle.velocity.y * (1.0 - float(_definition.get("friction_y", 0.0))))
	particle.velocity = velocity + Vector2(
		0.01 * float(_definition.get("accel_x", 0.0)),
		0.01 * float(_definition.get("accel_y", 0.0)))
	particle.offset += particle.velocity
	particle.spin += particle.spin_speed
	particle.age += 1
	return true


## 原版 `SystemAlpha` 轨道：`alpha_fade_from`（0.85）之前恒 1，之后线性淡到 0
func _evaluate_alpha() -> float:
	var fade_from := clampf(float(_definition.get("alpha_fade_from", 1.0)), 0.0, 1.0)
	var system_duration := maxi(int(_definition.get("system_duration", 1)), 2)
	var value := clampf(float(_system_age) / float(system_duration - 1), 0.0, 1.0)
	if value <= fade_from:
		return 1.0
	if fade_from >= 1.0:
		return 1.0
	return 1.0 - (value - fade_from) / (1.0 - fade_from)
#endregion


#region 绘制
## 每颗粒子画一张居中、旋转、缩放的 cel（原版 `RenderParticle()` 的变换）
func _draw() -> void:
	if _texture == null:
		return
	var color := Color(1.0, 1.0, 1.0, _alpha)
	for particle: Particle in _particles:
		draw_set_transform(particle.offset, particle.spin,
			Vector2(particle.scale, particle.scale))
		draw_texture_rect_region(_texture,
			Rect2(-_cel_size * 0.5, _cel_size), particle.region, color)
#endregion
