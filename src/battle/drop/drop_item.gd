class_name DropItem
extends Node2D
## 掉落物基类：阳光 / 钱币 / 战利品共同的「一格东西躺在场上等玩家处理」。
##
## 只收公共部分，具体运动与状态机留给子类：
##   · **点击框**：各场景一个透明 `Button`，尺寸按「图标边长 + 留白」算，最小边长兜底；
##   · **命中判定**：不用控件矩形，按画布像素框算（原版 `Coin::MouseHitTest()`），
##     所以阳光 0.4 倍 / 2 倍缩放时判定框都不变；
##   · **拾取门禁**：宿主注入 `Callable`，拿卡 / 铲子 / 点卡槽条 / 结算期时这一下不归掉落物；
##   · **淡出**：tween 淡到 0 再释放，中途被点走可以掐掉恢复不透明；
##   · **收集飞行**：指数逼近目标点（原版 `UpdateCollected()` 每 tick 走掉剩余距离的 1/21），
##     边飞边按距离缩到 0.5、淡到 0.35；
##   · **小工具**：贴图图标（含图集裁切）、音效。
##
## 子类清单与各自的状态机：
##   · `Sun`      阳光：匀速落 / 植物抛物线 / 飞卡槽；
##   · `CoinBase` 钱币：扇开 / 抛落 / 停在草坪 / 飞钱袋（金币 / 银币 / 钻石各一个子类）；
##   · `LootDrop` 战利品：向上弹 / 周期闪光 / 飞棋盘中心并放大。
##
## 坐标：节点挂 `UILayer`（屏幕坐标）或 `SunLayer`（棋盘坐标）。
## [method hit_test] 的参数是**本节点所在画布**的坐标；从鼠标视口坐标进来用
## [method accepts_screen_point]（内部按 `get_canvas_transform()` 反算）。

## 所有掉落物的分组：宿主做「滑动收集」时按组遍历
const GROUP := &"drop_items"

## 原版逻辑帧率（100 tick/秒；只用来把数据表的 px/tick 换成 px/秒）
const TICK_RATE := 100.0
## 收集时每 tick 走掉剩余距离的比例（原版 `UpdateCollected()` 的 1/21）
const FLY_STEP_PER_TICK := 1.0 / 21.0
## 飞行中的缩放：`Clamp(距离 * 0.05, 0.5, 1.0)`
const FLY_SCALE_PER_PX := 0.05
const FLY_SCALE_MIN := 0.5
## 飞行中的透明度：`Clamp(距离 * 0.035, 0.35, 1.0)`
const FLY_ALPHA_PER_PX := 0.035
const FLY_ALPHA_MIN := 0.35
## 默认淡出时长（原版 `StartFade()` 15 tick = 0.15 秒）
const FADE_SECONDS := 0.15

## 已经被点 / 被滑过（防连点、防重复入账）
var _picked := false
## 命中框的半宽高（画布像素；不随节点缩放变）
var _hit_half := Vector2(45.0, 45.0)
## 宿主注入的拾取门禁：返回 false = 这一下不归掉落物
var _pick_gate: Callable = Callable()
## 透明点击框（各场景的 `Button`）
var _button: Button = null
## 淡出 tween（淡出期间仍可能被捡，捡到时掐掉）
var _fade_tween: Tween = null


func _ready() -> void:
	z_index = z_layer()
	add_to_group(GROUP)
	_button = get_node_or_null(^"Button") as Button
	if _button != null:
		_button.pressed.connect(_on_button_pressed)


#region 子类接口
## 这一类的层号（子类覆盖；原版 Coin 的几支分别占 4002 / 4093 / 4094）
func z_layer() -> int:
	return 4000


## 现在能不能被点 / 被滑到（子类按自己的状态覆盖）
func can_be_picked() -> bool:
	return not _picked


## 被点 / 被滑到的那一拍：子类在这里做真正的收集动作
func request_collect() -> void:
	pass
#endregion


#region 点击框与命中
## 直接指定命中半宽高（画布像素）
func set_hit_half(half: Vector2) -> void:
	_hit_half = half


## 让透明点击框套住图标：边长 = max(图标宽, 高) + 两边留白，且不小于 [param min_side]
##
## `setup()` 可能在入树之前调，那时 `_button` 还没在 `_ready()` 里拿到，所以这里自己查一次。
func fit_hit_box(icon_size: Vector2, padding: float = 0.0, min_side: float = 0.0) -> void:
	var side := maxf(maxf(icon_size.x, icon_size.y) + padding * 2.0, min_side)
	_hit_half = Vector2.ONE * side * 0.5
	if _button == null:
		_button = get_node_or_null(^"Button") as Button
	if _button == null:
		return
	_button.offset_left = -side * 0.5
	_button.offset_top = -side * 0.5
	_button.offset_right = side * 0.5
	_button.offset_bottom = side * 0.5


## 命中框内？（[param at_canvas] 是本节点所在画布的坐标）
func hit_test(at_canvas: Vector2) -> bool:
	if not can_be_picked():
		return false
	var offset := at_canvas - global_position
	return absf(offset.x) <= _hit_half.x and absf(offset.y) <= _hit_half.y


## 旁边点进来的完整判定：框内 + 宿主门禁
func accepts_click(at_canvas: Vector2) -> bool:
	if not hit_test(at_canvas):
		return false
	if _pick_gate.is_valid() and not bool(_pick_gate.call(at_canvas)):
		return false
	return true


## 视口坐标（鼠标位置）进来的判定：先按本画布变换反算，再走 [method accepts_click]
##
## `SunLayer` 在相机画布里、`UILayer` 在 CanvasLayer 里，两者的 `get_canvas_transform()`
## 不同，这里统一换成本节点自己的画布坐标，滑动收集才不用分两套。
func accepts_screen_point(at_screen: Vector2) -> bool:
	return accepts_click(get_canvas_transform().affine_inverse() * at_screen)


## 宿主给的拾取优先级策略（空 Callable = 不设限）
func set_pick_gate(gate: Callable) -> void:
	_pick_gate = gate
#endregion


#region 状态
## 已经被点走 / 滑走
func is_picked() -> bool:
	return _picked


## 记成「已拾取」并关掉点击框（子类在开始收集那一拍调）
func mark_picked() -> void:
	_picked = true
	if _button != null and is_instance_valid(_button):
		_button.disabled = true


## 点击框现在能不能点（子类按状态调）
func set_button_enabled(enabled: bool) -> void:
	if _button == null:
		_button = get_node_or_null(^"Button") as Button
	if _button != null:
		_button.disabled = not enabled


func is_fading() -> bool:
	return _fade_tween != null and _fade_tween.is_valid()
#endregion


#region 淡出
## 淡到透明再释放；[param on_done] 在释放前调一次（钱币用它发 `expired`）
func start_fade(seconds: float = FADE_SECONDS, on_done: Callable = Callable()) -> void:
	if is_fading():
		return
	_fade_tween = create_tween()
	_fade_tween.tween_property(self, "modulate:a", 0.0, seconds)
	_fade_tween.finished.connect(func() -> void:
		if on_done.is_valid():
			on_done.call()
		if is_instance_valid(self):
			queue_free()
	)


## 掐掉淡出、恢复不透明（淡出中又被点走 / 过关自动收走时用）
func cancel_fade() -> void:
	if _fade_tween == null:
		return
	if _fade_tween.is_valid():
		_fade_tween.kill()
	_fade_tween = null
	modulate.a = 1.0
#endregion


#region 收集飞行
## 指数逼近目标点并更新缩放 / 透明度；返回剩余距离（px）
##
## [param scale_multiplier] 给本身带倍率的东西（阳光的小 / 大阳光），乘在飞行缩放上。
func fly_step(target: Vector2, delta: float, scale_multiplier: float = 1.0) -> float:
	var remaining := pow(1.0 - FLY_STEP_PER_TICK, delta * TICK_RATE)
	position = target + (position - target) * remaining
	var distance := position.distance_to(target)
	scale = Vector2.ONE * (clampf(distance * FLY_SCALE_PER_PX, FLY_SCALE_MIN, 1.0) * scale_multiplier)
	modulate.a = clampf(distance * FLY_ALPHA_PER_PX, FLY_ALPHA_MIN, 1.0)
	return distance
#endregion


#region 小工具
## 播一点音效（走 `SoundManager`；路径空 = 不播）
func play_sfx(path: String) -> void:
	if path.is_empty():
		return
	var stream := AssetRegistry.get_audio(path)
	if stream != null:
		SoundManager.play_sfx_with_pool(stream)


## 按定义建一个居中 `Sprite2D`（走 `AssetRegistry`，不裸 load）；取不到返回 null
##
## [param region] 用于两帧横排图（向日葵奖杯），空 Rect2 = 整张。
func add_sprite(texture_path: String, sprite_scale: float = 1.0,
		region: Rect2 = Rect2()) -> Sprite2D:
	if texture_path.is_empty():
		return null
	var texture := AssetRegistry.get_texture(texture_path)
	if texture == null:
		Log.error("掉落物：贴图取不到（%s）" % texture_path)
		return null
	var sprite := Sprite2D.new()
	sprite.texture = region_texture(texture, region)
	sprite.scale = Vector2.ONE * sprite_scale
	add_child(sprite)
	return sprite


## 图集裁切：`Sunflower_trophy.png` 这种两帧横排图，空区域 = 原图
func region_texture(texture: Texture2D, region: Rect2) -> Texture2D:
	if region.size.x <= 0.0 or region.size.y <= 0.0:
		return texture
	var atlas := AtlasTexture.new()
	atlas.atlas = texture
	atlas.region = region
	return atlas
#endregion


## 点击框按下：子类只实现 [method can_be_picked] / [method request_collect]，不再各连一次信号
func _on_button_pressed() -> void:
	if not can_be_picked():
		return
	request_collect()
