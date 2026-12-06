class_name GardenStinky
extends Node2D
## 蜗牛「臭臭」：在阳光房里捡钱、被点醒、吃巧克力后加速。
##
## 原版 `Stinky` 有完整 reanim（爬 / 停 / 转向 / 进出壳 / 睡），本作还没把
## `Stinky.reanim` 转成 R2GA，所以这里用原版的四张部件贴图（身体 / 壳 / 触角 / 尾巴）
## 按 `../Dream` 的 `stinky.tscn` 摆位，再用简单补间做「爬行上下起伏 / 睡觉」。
## 行为收敛成三条：找最近的钱 → 爬过去捡；长时间没人点 → 睡；点它 / 巧克力 → 醒。

signal woke

const BODY_TEXTURE := "res://pak/reanim/Stinky_body.png"
const SHELL_TEXTURE := "res://pak/reanim/Stinky_shell.png"
const ANTENNA_TEXTURE := "res://pak/reanim/Stinky_antenna.png"
const TAIL_TEXTURE := "res://pak/reanim/Stinky_tail.png"
const SLEEP_AFTER := 180.0
const CRAWL_SPEED := 26.0
const CHOCOLATE_SPEED := 52.0
const PICK_RADIUS := 26.0
const BOUNDS := Rect2(36.0, 180.0, 728.0, 370.0)

var asleep := false
var high_on_chocolate := false

var _body: Node2D = null
var _shell: Sprite2D = null
var _bob := 0.0
var _idle_time := 0.0
var _chocolate_left := 0.0
var _facing := 1
var _coins_provider := Callable()
var _money_target := Vector2(700.0, 20.0)
var _zzz: Label = null


func setup(start_position: Vector2, coins_provider: Callable, money_target: Vector2) -> void:
	position = start_position
	_coins_provider = coins_provider
	_money_target = money_target
	z_index = 50
	_build()
	set_asleep(false)


func _build() -> void:
	_body = Node2D.new()
	_body.position = Vector2(-50, -34)
	add_child(_body)

	var tail := Sprite2D.new()
	tail.texture = AssetRegistry.get_texture(TAIL_TEXTURE)
	tail.position = Vector2(57.9, 40.9)
	tail.centered = false
	_body.add_child(tail)

	var body := Sprite2D.new()
	body.texture = AssetRegistry.get_texture(BODY_TEXTURE)
	body.position = Vector2(-2.7, 12.9)
	body.centered = false
	body.skew = -0.095
	_body.add_child(body)

	var antenna := Sprite2D.new()
	antenna.texture = AssetRegistry.get_texture(ANTENNA_TEXTURE)
	antenna.position = Vector2(3.6, 2.3)
	antenna.centered = false
	antenna.skew = 0.215
	_body.add_child(antenna)

	_shell = Sprite2D.new()
	_shell.texture = AssetRegistry.get_texture(SHELL_TEXTURE)
	_shell.position = Vector2(22.7, 7.8)
	_shell.centered = false
	_body.add_child(_shell)

	_zzz = Label.new()
	_zzz.text = "Zzz"
	_zzz.position = Vector2(18, -60)
	_zzz.add_theme_font_size_override("font_size", 16)
	_zzz.add_theme_color_override("font_color", Color(1, 1, 1, 0.85))
	_zzz.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_zzz.add_theme_constant_override("outline_size", 3)
	_zzz.visible = false
	add_child(_zzz)


func _process(delta: float) -> void:
	_bob += delta * (2.0 if high_on_chocolate else 1.2)
	_body.position.y = -34.0 + sin(_bob * 3.0) * (0.6 if asleep else 1.8)
	if high_on_chocolate:
		_chocolate_left -= delta
		if _chocolate_left <= 0.0:
			high_on_chocolate = false
	if asleep:
		_idle_time += delta
		return
	_idle_time += delta
	if _idle_time >= (GardenDefs.STINKY_CHOCOLATE_LASTS if high_on_chocolate else SLEEP_AFTER):
		set_asleep(true)
		return
	var coin := _nearest_coin()
	if coin == null:
		return
	var target := coin.position
	if global_position.distance_to(target) <= PICK_RADIUS:
		coin.collect_to(_money_target)
		_idle_time = maxf(_idle_time - 2.0, 0.0)
		return
	var dir := (target - global_position).normalized()
	_facing = -1 if dir.x < 0.0 else 1
	scale.x = float(_facing)
	global_position += dir * (CHOCOLATE_SPEED if high_on_chocolate else CRAWL_SPEED) * delta
	global_position.x = clampf(global_position.x, BOUNDS.position.x, BOUNDS.end.x)
	global_position.y = clampf(global_position.y, BOUNDS.position.y, BOUNDS.end.y)


func _nearest_coin() -> GardenCoin:
	if not _coins_provider.is_valid():
		return null
	var coins: Array = _coins_provider.call()
	var best: GardenCoin = null
	var best_dist := INF
	for node: Variant in coins:
		if not (node is GardenCoin):
			continue
		var coin := node as GardenCoin
		if not is_instance_valid(coin) or coin._picked:
			continue
		var dist := global_position.distance_squared_to(coin.position)
		if dist < best_dist:
			best_dist = dist
			best = coin
	return best


func set_asleep(value: bool) -> void:
	asleep = value
	_zzz.visible = value
	if value:
		_shell.rotation = 0.12
	else:
		_shell.rotation = 0.0
		_idle_time = 0.0


func wake_up() -> void:
	var was := asleep
	set_asleep(false)
	if was:
		woke.emit()


func feed_chocolate() -> void:
	high_on_chocolate = true
	_chocolate_left = GardenDefs.STINKY_CHOCOLATE_LASTS
	set_asleep(false)


func save_position() -> Vector2:
	return global_position
