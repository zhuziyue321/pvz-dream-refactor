class_name GardenCoin
extends Node2D
## 花园里掉在地上的一枚钱：银 / 金 / 钻石，点一下飞进右上角钱袋再落账。
##
## 只借 R2GA 的币面场景（`assets/reanim/coins/*`）播转面动画；
## 不走战斗的 `CoinBase`（那套依赖棋盘坐标 / 钱袋 / 战利品结算）。
## 花园里钱最多躺 15 秒（钻石 25 秒），翻页或离开花园时统一收走。

signal scored(value: int)

const FACE_ANIM := &"ALL_ANIMS"
const LIFETIME := 15.0
const LIFETIME_DIAMOND := 25.0
const FLY_SPEED := 900.0
const HIT_RADIUS := 22.0

var value := 1
var kind := 0

var _visual: Node2D = null
var _age := 0.0
var _lifetime := LIFETIME
var _picked := false
var _target := Vector2.ZERO
var _bob_phase := 0.0
var _spawn_pos := Vector2.ZERO


func setup(p_kind: int, world_position: Vector2) -> void:
	kind = clampi(p_kind, 0, 2)
	value = GardenDefs.COIN_VALUES[kind]
	position = world_position
	_spawn_pos = world_position
	_bob_phase = randf() * TAU
	_lifetime = LIFETIME_DIAMOND if kind == 2 else LIFETIME
	_visual = AssetRegistry.instantiate(GardenDefs.COIN_SCENES[kind])
	if _visual == null:
		Log.error("花园：钱币场景实例化失败 %s" % GardenDefs.COIN_SCENES[kind])
		return
	_visual.scale = Vector2(0.44, 0.44)
	add_child(_visual)
	for child: Node in _visual.get_children():
		if child is AnimationPlayer:
			var player := child as AnimationPlayer
			if player.has_animation(FACE_ANIM):
				player.play(FACE_ANIM)
				player.speed_scale = randf_range(0.8, 1.15)
	z_index = 60


func _process(delta: float) -> void:
	_age += delta
	if _picked:
		var dist := position.distance_to(_target)
		if dist <= 12.0:
			scored.emit(value)
			queue_free()
			return
		position = position.move_toward(_target, FLY_SPEED * delta)
		scale = scale.lerp(Vector2(0.5, 0.5), delta * 6.0)
		modulate.a = lerpf(modulate.a, 0.5, delta * 4.0)
		return
	position.y = _spawn_pos.y + sin(_age * 4.0 + _bob_phase) * 2.0
	if _age > _lifetime:
		queue_free()


## 点中了就飞向钱袋（world 是 Stage 里的坐标）
func collect_to(target_world: Vector2) -> void:
	if _picked:
		return
	_picked = true
	_target = target_world
	scale = Vector2.ONE


func contains_point(point: Vector2) -> bool:
	return not _picked and position.distance_to(point) <= HIT_RADIUS
