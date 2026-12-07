class_name PlantMagnetComponent
extends PlantBehaviorComponent
## 磁力菇：照原版 `Plant::UpdateMagnetShroom()` + `MagnetShroomAttactItem()`。
##
## 每 0.2 秒扫一次附近（本行 ±2）的金属：铁桶 / 橄榄球头盔 / 铁网门（原版还包括梯子、
## 跳跳杆、杰克盒子、矿工镐 —— 跳跳已移植但吸杆分支未接，其余品种未移植）。
## 判定是植物中心 `(mX+40, mY+40)` 的椭圆（原版 230x270，僵尸正在吃时 280x320），
## 取「距离 + |行差| * 80」最近的一只。
##
## 吸到之后：
##   1. `anim_shooting` + `FOLEY_MAGNETSHROOM`，金属件从僵尸身上飞向磁力菇（0.5 秒补间）；
##   2. `mStateCountdown = 1500`（15 秒）内停在 `anim_nonactive_idle2`，金属件挂在头顶；
##   3. 到点回 `anim_idle`，金属件消失（原版 `GetFreeMagnetItem()` 的那个槽位清空）。
##
## 僵尸侧的剥离走 `Zombie.strip_metal_item()`（不喷「掉地上」的粒子，只把部件藏掉）。

## 一轮扫描的间隔（原版逐 tick，这里降到 5 tick 一次）
const SCAN_INTERVAL := 0.2
## 金属件飞向头顶的补间时长
const PULL_SECONDS := 0.5
## R2GA 转出的 `.tres` 是 reanim 的 12 fps
const REANIM_FPS := 12.0
## 原版 `FOLEY_MAGNETSHROOM`
const MAGNET_SOUND := "res://pak/sounds/magnetshroom.ogg"
## 金属件挂在植物原点（格子左上）的偏移：原版 `mDestOffsetX/Y` 是 20~30
const HOLD_OFFSET := Vector2(40.0, 5.0)
## 僵尸正在吃植物时的判定椭圆（原版 280x320）
const EATING_RADIUS_X := 280.0
const EATING_RADIUS_Y := 320.0

enum State { READY, SUCKING, CHARGING }

var _state := State.READY
var _scan := 0.0
var _left := 0.0
var _suck_seconds := 1.5
var _hold_seconds := 15.0
var _radius_x := 230.0
var _radius_y := 270.0
var _item: Sprite2D = null


func setup(host: Plant, def: PlantDef) -> void:
	super.setup(host, def)
	_suck_seconds = float(param(&"suck_seconds", 1.5))
	_hold_seconds = float(param(&"hold_seconds", 15.0))
	_radius_x = float(param(&"radius_x", 230.0))
	_radius_y = float(param(&"radius_y", 270.0))


func _process(delta: float) -> void:
	if not is_active():
		return
	match _state:
		State.READY:
			_scan -= delta
			if _scan <= 0.0:
				_scan = SCAN_INTERVAL
				_try_suck()
		State.SUCKING:
			_left -= delta
			if _left <= 0.0:
				_enter_charging()
		State.CHARGING:
			_left -= delta
			if _left <= 0.0:
				_finish()


func _exit_tree() -> void:
	_clear_item()


#region 内部
## 扫最近的一只带金属僵尸；吸到就切 `anim_shooting`
func _try_suck() -> void:
	var target := _find_metal_zombie()
	if target == null:
		return
	var info := target.strip_metal_item()
	if info.is_empty():
		return
	_state = State.SUCKING
	_left = _suck_seconds
	plant.play_animation(_anim(&"shooting"), false, 12.0 / REANIM_FPS,
			Plant.TRANSITION_BLEND_SECONDS)
	SoundManager.play_foley(AssetRegistry.get_audio(MAGNET_SOUND))
	_pull_item(info)


## 行 ±2、椭圆内的金属僵尸，按「距离 + |行差| * 80」取最近
func _find_metal_zombie() -> Zombie:
	var center := plant.position + Vector2(40.0, 40.0)
	var best: Zombie = null
	var best_distance := INF
	for zombie in get_zombies():
		if not zombie.has_head() or not zombie.has_metal_item():
			continue
		var row_diff := absi(zombie.lane - plant.lane)
		if row_diff > 2:
			continue
		var rect := zombie.get_zombie_rect()
		## 原版判定椭圆 230x270；僵尸正在吃时放大到 280x320（`GetOvalRectOverlap(...）`）
		var rx := _radius_x
		var ry := _radius_y
		if zombie.is_eating():
			rx = EATING_RADIUS_X
			ry = EATING_RADIUS_Y
		if not _in_oval(center, rect.get_center(), rx, ry):
			continue
		var distance := center.distance_to(rect.get_center()) + row_diff * 80.0
		if distance < best_distance:
			best_distance = distance
			best = zombie
	return best


## 椭圆命中（原版 `GetOvalRectOverlap()`：230x270 / 吃植物时 280x320）
func _in_oval(center: Vector2, point: Vector2, width: float, height: float) -> bool:
	var rx := maxf(width * 0.5, 1.0)
	var ry := maxf(height * 0.5, 1.0)
	var dx := (point.x - center.x) / rx
	var dy := (point.y - center.y) / ry
	return dx * dx + dy * dy <= 1.0


## 金属件从僵尸身上飞到头顶：一个 Sprite2D + 0.5 秒补间
func _pull_item(info: Dictionary) -> void:
	var parent := plant.get_parent()
	if parent == null:
		return
	var kind := StringName(info.get("kind", &""))
	var index := int(info.get("damage_index", 0))
	var path := ZombieParticles.get_gear_texture(kind, index)
	var texture := AssetRegistry.get_texture(path) if path != "" else null
	if texture == null:
		return
	_clear_item()
	var sprite := Sprite2D.new()
	sprite.name = "MagnetItem"
	sprite.texture = texture
	sprite.centered = true
	sprite.z_index = plant.z_index + 1
	var from: Vector2 = info.get("position", plant.global_position)
	sprite.global_position = from
	parent.add_child(sprite)
	sprite.global_position = from
	_item = sprite
	var target := plant.position + HOLD_OFFSET
	var tween := create_tween()
	tween.tween_property(sprite, "position", target, PULL_SECONDS) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


## 吸完换成「头顶挂着东西」的待机
func _enter_charging() -> void:
	_state = State.CHARGING
	_left = maxf(_hold_seconds - _suck_seconds, 0.1)
	var anim_name := _anim(&"nonactive_idle2")
	if anim_name != &"":
		plant.play_animation(anim_name, true, 2.0 / REANIM_FPS)


## 15 秒到：回普通待机、金属件消失
func _finish() -> void:
	_state = State.READY
	_clear_item()
	plant.play_idle(Plant.TRANSITION_BLEND_SECONDS)


func _clear_item() -> void:
	if _item != null and is_instance_valid(_item):
		_item.queue_free()
	_item = null


func _anim(role: StringName) -> StringName:
	return definition.get_animation_name(role) if definition != null else &""
#endregion
