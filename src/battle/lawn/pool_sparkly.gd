class_name PoolSparkly
extends Node2D
## 白天泳池的常驻波光（原版 `PARTICLE_POOL_SPARKLY`）。
##
## `Board::Update()` 在 `BACKGROUND_3_POOL` 且 `mDrawCount > 0` 时往 (450, 295) 挂一个只会加、
## 不会删的粒子系统（`RENDER_LAYER_GROUND` order 2，所以压在植物下面、盖在水面之上），
## 定义见 `pak/particles/PoolSparkly.xml`：两个发射器、`SystemLoops 1`（一直发）。
##
## 逐项翻译（原版 tick 100 次/秒；`Field Velocity` 的数值口径本来就是 px/秒）：
##   · 发射器 1：`SpawnRate 150`、寿命 20~80 tick、boxX [0,290] / boxY [0,135]、
##     `EmitterSkewX -.3`（x += y * -0.3）、速度 x 0~-10 / y -2~2；
##   · 发射器 2：`SpawnRate 20`、寿命 20~60 tick、boxX [-330,260]、速度 x 0~-5、y -2~2；
##   · 共用 `ParticleAlpha .8` 与 `PoolSparkly.png`（38x29 一颗柔光点），点一直往左上漂、
##     先变大再缩小，缩到起始大小就消失（没有淡出，原版靠缩放退场）。
##
## 缩放轨道是「区间轨道」：每个节点存 [低, 高]，每颗粒子开局抽一个固定插值 u，取
## `lerp(低, 高, u)`（原版 `FloatTrackEvaluate` 的 `theInterp` 就是这个 u），节点之间线性过渡。
## 进度 = `age / (duration - 1 tick)`（原版 `mParticleTimeValue`）。
##
## 挂哪：`BattleMap` 的 `Terrain` 层（泳池水面之后、植物之前），坐标 = 原版 800x600 板坐标。
## 只给**白天**泳池挂（浓雾 / 夜晚泳池原版没有这一层）。

const TEXTURE := "res://pak/particles/PoolSparkly.png"
## 系统原点（原版 `AddTodParticle(450, 295, ...)`）
const ORIGIN := Vector2(450.0, 295.0)
## `ParticleAlpha .8`：每颗恒定不透明度
const ALPHA := 0.8
## 原版逻辑帧率
const TICKS_PER_SECOND := 100.0

## 两个发射器（`PoolSparkly.xml` 逐项翻译；`Vector2` = [min, max] 区间）
const EMITTERS: Array[Dictionary] = [
	{
		"rate": 150.0,
		"duration": Vector2(20.0, 80.0),
		"box_x": Vector2(0.0, 290.0),
		"box_y": Vector2(0.0, 135.0),
		"skew_x": -0.3,
		"velocity_x": Vector2(0.0, -10.0),
		"velocity_y": Vector2(-2.0, 2.0),
		"scale_keys": [
			[0.0, 0.3, 0.6], [0.1, 0.4, 0.8], [0.5, 0.5, 1.0], [0.9, 0.4, 0.8],
			[1.0, 0.3, 0.6],
		],
	},
	{
		"rate": 20.0,
		"duration": Vector2(20.0, 60.0),
		"box_x": Vector2(-330.0, 260.0),
		"box_y": Vector2(0.0, 135.0),
		"skew_x": 0.0,
		"velocity_x": Vector2(0.0, -5.0),
		"velocity_y": Vector2(-2.0, 2.0),
		"scale_keys": [
			[0.0, 0.3, 0.6], [0.2, 0.4, 0.8], [0.5, 0.5, 1.0], [0.8, 0.4, 0.8],
			[1.0, 0.3, 0.6],
		],
	},
]


## 一颗亮斑
class Sparkle:
	## 属于哪个发射器（`EMITTERS` 下标）
	var emitter: int = 0
	## 相对系统原点的位置
	var offset: Vector2 = Vector2.ZERO
	## 速度（px/秒）
	var velocity: Vector2 = Vector2.ZERO
	## 已经活了多少秒
	var age: float = 0.0
	## 总共能活多少秒
	var duration: float = 0.1
	## 缩放区间的插值（原版 `FloatTrackEvaluate` 的 `theInterp`），整条命不变
	var interp: float = 0.0


var _texture: Texture2D = null
var _cel := Vector2.ONE
var _sparkles: Array[Sparkle] = []
## 每个发射器的 SpawnRate 余量
var _spawn_accum: Array[float] = []


## 往 [param parent]（`BattleMap.get_terrain()`）挂一套波光；取不到贴图返回 null
static func attach(parent: Node) -> PoolSparkly:
	if parent == null:
		return null
	if AssetRegistry.get_texture(TEXTURE) == null:
		Log.error("PoolSparkly：取不到贴图 %s" % TEXTURE)
		return null
	var node := PoolSparkly.new()
	node.name = "PoolSparkly"
	node.position = ORIGIN
	parent.add_child(node)
	return node


func _ready() -> void:
	_texture = AssetRegistry.get_texture(TEXTURE)
	if _texture == null:
		queue_free()
		return
	_cel = _texture.get_size()
	_spawn_accum.resize(EMITTERS.size())
	set_process(true)


func _process(delta: float) -> void:
	if delta <= 0.0:
		return
	_emit(delta)
	var alive: Array[Sparkle] = []
	for sparkle: Sparkle in _sparkles:
		sparkle.age += delta
		if sparkle.age >= sparkle.duration:
			continue
		sparkle.offset += sparkle.velocity * delta
		alive.append(sparkle)
	_sparkles = alive
	queue_redraw()


## 按 `SpawnRate`（每秒）把余量积成整数个新粒子
func _emit(delta: float) -> void:
	for index in EMITTERS.size():
		_spawn_accum[index] += float(EMITTERS[index]["rate"]) * delta
		var count := int(_spawn_accum[index])
		if count <= 0:
			continue
		_spawn_accum[index] -= float(count)
		for _i in count:
			_sparkles.append(_make_sparkle(index))


## 造一颗：发射器盒子里随机取点（带 skew），再抽速度 / 寿命 / 缩放插值
func _make_sparkle(index: int) -> Sparkle:
	var emitter: Dictionary = EMITTERS[index]
	var sparkle := Sparkle.new()
	sparkle.emitter = index
	var box_x: Vector2 = emitter["box_x"]
	var box_y: Vector2 = emitter["box_y"]
	var offset := Vector2(randf_range(box_x.x, box_x.y), randf_range(box_y.x, box_y.y))
	## 原版 `mPosition.x = center.x + posX + posY * skewX`
	offset.x += offset.y * float(emitter["skew_x"])
	sparkle.offset = offset
	var velocity_x: Vector2 = emitter["velocity_x"]
	var velocity_y: Vector2 = emitter["velocity_y"]
	sparkle.velocity = Vector2(
		randf_range(velocity_x.x, velocity_x.y), randf_range(velocity_y.x, velocity_y.y))
	var duration: Vector2 = emitter["duration"]
	sparkle.duration = maxf(randf_range(duration.x, duration.y), 1.0) / TICKS_PER_SECOND
	sparkle.interp = randf()
	return sparkle


func _draw() -> void:
	if _texture == null:
		return
	var color := Color(1.0, 1.0, 1.0, ALPHA)
	for sparkle: Sparkle in _sparkles:
		var size_scale := _scale_at(sparkle)
		draw_set_transform(sparkle.offset, 0.0, Vector2(size_scale, size_scale))
		draw_texture_rect(_texture, Rect2(-_cel * 0.5, _cel), false, color)


## 区间缩放轨道取值：进度 = `age / (duration - 1 tick)`，节点之间线性过渡
func _scale_at(sparkle: Sparkle) -> float:
	var keys: Array = EMITTERS[sparkle.emitter]["scale_keys"]
	var life := maxf(sparkle.duration - 1.0 / TICKS_PER_SECOND, 1.0 / TICKS_PER_SECOND)
	var progress := clampf(sparkle.age / life, 0.0, 1.0)
	if progress <= float(keys[0][0]):
		return _range_at(keys[0], sparkle.interp)
	for index in range(1, keys.size()):
		var key: Array = keys[index]
		if progress > float(key[0]):
			continue
		var previous: Array = keys[index - 1]
		var span := float(key[0]) - float(previous[0])
		var fraction := 0.0 if span <= 0.0 \
			else (progress - float(previous[0])) / span
		return lerpf(_range_at(previous, sparkle.interp), _range_at(key, sparkle.interp),
			fraction)
	return _range_at(keys[keys.size() - 1], sparkle.interp)


## 一个节点存 [进度, 低, 高]：按这颗粒子的固定插值取区间里的一个点
static func _range_at(key: Array, interp: float) -> float:
	return lerpf(float(key[1]), float(key[2]), interp)
