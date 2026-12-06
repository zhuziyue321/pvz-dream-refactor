class_name LootDrop
extends Node2D
## 关卡结束时掉在草坪上的战利品（原版 `Coin` 的关卡奖励那几支：`Coin::IsLevelAward()`）。
##
## 一件战利品只负责自己的一生，业务（掉什么 / 入账 / 结算）全归宿主：
##   1. **掉落**：原版 `COIN_MOTION_COIN` —— 先向上弹（`mVelY = -3 ~ -5` 每 tick），
##      重力 `0.15` 每 tick 拉回来，落到 `落点 + 45 + rand(20)`（奖励再 -30，夹 80..521），
##      横向带一点随机速度、撞到草坪两边反弹；
##   2. **停留**：周期闪光（`Coin::Draw()` 的 `GetFlashingColor(mCoinAge, 75)`：半周期 75 tick，
##      灰度在 55/255 与 1 之间来回）+ 头顶拾取光效（原版 `PARTICLE_AWARD_PICKUP_ARROW`：
##      `IMAGE_AWARDPICKUPGLOW` 柔光呼吸 + `IMAGE_DOWNARROW` 下箭头上下浮动）；
##      **不会自己消失**（原版奖励不在消失计时里）；
##   3. **点击**：立刻 `picked` 交给宿主（入账 / 散钱 / 开始淡出），自己按原版
##      `Coin::UpdateCollected()` 飞向棋盘 `(400, 200)`、`mDisappearCounter` 0→400 tick
##      把缩放从 1.01 拉到 2.0，然后退场。飞行期间棋盘在背后淡出，颁奖屏盖上来。
##
## 坐标口径：本节点挂在 `UILayer`（屏幕坐标），原点 = 战利品中心；
## 物理仍按原版板坐标算（宿主传 [member board_rect] = 800x600 在屏幕上的矩形）。
##
## 战利品图标由宿主建好传进来（贴图类 / 种子包的植物卡面），本类不认识植物与注册表。

## 点开（`Coin::Collect()` 那一拍）：参数是这件战利品的定义
signal picked(def: LootDef)

## 与手持物（4092）/ 全屏面板（4096）之间的层号：战利品压住手持物，让给结算面板
const Z_INDEX := 4093
## 原版 tick 频率（`Coin::Update()` 100 次/秒）
const TICK_RATE := 100.0
## 一帧最多补几个 tick：掉帧时宁可慢一点，也不要把整段运动一次推完
const MAX_TICKS_PER_FRAME := 5
## 原版 `COIN_MOTION_COIN` 的竖直初速（每 tick，向上）与重力
const VEL_Y_MIN := -5.0
const VEL_Y_MAX := -3.0
const GRAVITY := 0.15
## 原版横向初速 `-0.5 + rand(1.0)`（每 tick）
const VEL_X_HALF := 0.5
## 落地高度：`mGroundY = mPosY + 45 + Rand(20)`，奖励类再 -30
const GROUND_OFFSET := 45.0
const GROUND_RAND := 20.0
const GROUND_LIFT := 30.0
## 落地的板坐标夹取范围（原版 `mGroundY` 夹 80..521）
const GROUND_MIN := 80.0
const GROUND_MAX := 521.0
## 闪光半周期（`GetFlashingColor(mCoinAge, 75)`：75 tick 一个来回）
const FLASH_HALF_TICKS := 75.0
const FLASH_MIN := 55.0 / 255.0
## 点开后飞向棋盘中心：`mDisappearCounter` 0→400 tick，缩放 1.01→2.0
const FLY_TICKS := 400.0
const FLY_SCALE_START := 1.01
const FLY_SCALE_END := 2.0
## 点击框的最小边长与图标外的留白（原版 `MouseHitTest()` 用 `mWidth/mHeight` + `aExtraClickSize`）
const HIT_MIN_SIZE := 100.0
const HIT_PADDING := 16.0
## 头顶拾取光效（原版 `PARTICLE_AWARD_PICKUP_ARROW`）：一圈柔光 + 一个上下浮动的下箭头
const GLOW_TEXTURE := "res://pak/particles/AwardPickupGlow.png"
const GLOW_ALPHA_MIN := 0.35
const GLOW_ALPHA_MAX := 0.7
const GLOW_PERIOD := 1.0
## 下箭头（`IMAGE_DOWNARROW`）：原版那个发射器给它染 (1, .9, .4)，y 走 `0 → 10 → 0`
const ARROW_TEXTURE := "res://pak/particles/DownArrow.png"
const ARROW_TINT := Color(1.0, 0.9, 0.4)
const ARROW_GAP := 10.0
const ARROW_BOB := 10.0
const ARROW_PERIOD := 1.0

## 这一件的状态
enum State { DROPPING, LANDED, FLYING, DONE }

@onready var _icon_slot: Node2D = $IconSlot
@onready var _button: Button = $Button

## 这件战利品的数据（宿主在 `setup()` 里给）
var _def: LootDef = null
## 落地后画的那个图标（贴图类由本类建；种子包类是宿主传进来的整张卡面）
var _icon: CanvasItem = null
## 图标的固有缩放（飞走时整体再乘 `FLY_SCALE_*` 那一段）
var _icon_final_scale := Vector2.ONE
## 落地 / 飞行用的板坐标矩形（屏幕坐标；宿主给 800x600 那块）
var _board_rect := Rect2()

## 当前状态
var _state: State = State.DROPPING
## 是否已经点过（防连点 / 防重复结算）
var _clicked := false
## 已经活了多少 tick（原版 `mCoinAge`，闪光相位用它）
var _age := 0
## 落地的屏幕 y
var _ground_y := 0.0
## 每 tick 的速度（原版 `mVelX/mVelY`，单位 px/tick）
var _velocity := Vector2.ZERO
## tick 累积器（掉帧补偿）
var _accum := 0.0
## 头顶光效
var _glow: Sprite2D = null
var _glow_phase := 0.0
## 头顶下箭头（原版那个上下浮动的发射器）
var _arrow: Sprite2D = null
var _arrow_base_y := 0.0
var _arrow_phase := 0.0
## 飞向哪儿（屏幕坐标，通常是棋盘中心）
var _fly_target := Vector2.ZERO


func _ready() -> void:
	z_index = Z_INDEX
	_button.pressed.connect(_on_button_pressed)
	_button.disabled = true
	set_process(false)


#region 装配
## 装配一件战利品（**在 `add_child()` 之前调**）：
##
## [param def] 战利品定义；[param icon] 落地与飞行时显示的节点（贴图类传 null，本类自己建贴图）；
## [param board_rect] 棋盘 800x600 在屏幕上的矩形（物理 / 飞行目标都按它算）。
## 返回 false = 这一件建不起来（宿主只记日志、直接结算）。
func setup(def: LootDef, icon: CanvasItem, board_rect: Rect2) -> bool:
	if def == null:
		Log.error("战利品：定义为空，掉落物没有建出来")
		return false
	_def = def
	_board_rect = board_rect
	var slot := get_node_or_null(^"IconSlot") as Node2D
	if slot == null:
		Log.error("战利品：场景缺 IconSlot，掉落物没有建出来")
		return false
	_icon = icon
	if _icon == null:
		_icon = _make_texture_icon(def)
	if _icon != null:
		_icon_final_scale = _icon.scale
		_icon.visible = true
		## 宿主可能已经把图标挂在自己身上（种子包卡面要先进树才装配），这里统一挪进槽里
		var parent := _icon.get_parent()
		if parent != null:
			parent.remove_child(_icon)
		slot.add_child(_icon)
	_resize_hit_box()
	_fly_target = _board_rect.position + Vector2(400.0, 200.0)
	if def.glow:
		_make_glow()
	return true


## 开始下落：节点站在 [param spawn]（屏幕坐标），按原版 `COIN_MOTION_COIN` 起跳
func begin_drop(spawn: Vector2) -> void:
	position = spawn
	_velocity = Vector2(
		randf_range(-VEL_X_HALF, VEL_X_HALF),
		randf_range(VEL_Y_MIN, VEL_Y_MAX))
	var ground := spawn.y + GROUND_OFFSET + randf() * GROUND_RAND - GROUND_LIFT
	var top := _board_rect.position.y + GROUND_MIN
	var bottom := _board_rect.position.y + GROUND_MAX
	_ground_y = clampf(ground, minf(top, bottom), maxf(top, bottom))
	_state = State.DROPPING
	set_process(true)


## 点击框跟着图标大小走（原版 `MouseHitTest()` 拿 `mWidth/mHeight` + 额外留白）
##
## `setup()` 在入树之前调，`@onready` 变量还是空，所以这里自己 `get_node_or_null`。
func _resize_hit_box() -> void:
	var button := get_node_or_null(^"Button") as Button
	if button == null:
		return
	var size := _size()
	var side := maxf(size.x, size.y) + HIT_PADDING * 2.0
	side = maxf(side, HIT_MIN_SIZE)
	button.offset_left = -side * 0.5
	button.offset_top = -side * 0.5
	button.offset_right = side * 0.5
	button.offset_bottom = side * 0.5


## 头顶光效：一张居中柔光（明暗呼吸）+ 一个下箭头（上下浮动 0→10→0）
##
## 照 `AwardPickupArrow.xml` 的两个发射器：光效固定、箭头 1 秒一个来回。
func _make_glow() -> void:
	var slot := get_node_or_null(^"IconSlot") as Node2D
	if slot == null:
		return
	var texture := AssetRegistry.get_texture(GLOW_TEXTURE)
	if texture != null:
		_glow = Sprite2D.new()
		_glow.name = "PickupGlow"
		_glow.texture = texture
		_glow.z_index = -1
		_glow.modulate = Color(1.0, 1.0, 1.0, GLOW_ALPHA_MIN)
		slot.add_child(_glow)
	var arrow_texture := AssetRegistry.get_texture(ARROW_TEXTURE)
	if arrow_texture == null:
		return
	_arrow = Sprite2D.new()
	_arrow.name = "PickupArrow"
	_arrow.texture = arrow_texture
	_arrow.modulate = ARROW_TINT
	_arrow.z_index = 1
	## 原版的发射点在图上方（`mPosY + mHeight/2 - 60`），这里按图标尺寸顶到图顶外留一点缝
	var size := _size()
	_arrow_base_y = -size.y * 0.5 - ARROW_GAP - arrow_texture.get_height() * 0.5
	_arrow.position = Vector2(0.0, _arrow_base_y)
	slot.add_child(_arrow)
#endregion


#region 推进
## 每帧按 100 tick/秒推进：下落 → 落地（闪光 / 光效）→ 点开后飞行
func _process(delta: float) -> void:
	_accum += delta * TICK_RATE
	var ticks := mini(floori(_accum), MAX_TICKS_PER_FRAME)
	if ticks <= 0:
		return
	_accum = minf(_accum - float(ticks), float(MAX_TICKS_PER_FRAME))
	for _i in ticks:
		_tick()


func _tick() -> void:
	_age += 1
	match _state:
		State.DROPPING:
			_tick_drop()
		State.LANDED:
			_tick_flash()
		_:
			pass


## 原版 `Coin::UpdateFall()`：先按速度走一步，再按重力加速；到地面就落地
func _tick_drop() -> void:
	position += _velocity
	_velocity.y += GRAVITY
	_tick_bounce()
	if _velocity.y > 0.0 and position.y >= _ground_y:
		_land()


## 原版 `UpdateFall()` 的左右边界：贴边反弹并换向
func _tick_bounce() -> void:
	var left := _board_rect.position.x
	var right := _board_rect.position.x + _board_rect.size.x
	var half := _hit_radius()
	if position.x > right - half:
		position.x = right - half
		_velocity.x = -absf(_velocity.x)
	elif position.x < left + half:
		position.x = left + half
		_velocity.x = absf(_velocity.x)


## 落地：定住、开闪光、开点击框（原版 `mHitGround` 那一拍，`PlayGroundSound()` 只给金币，奖励没有）
func _land() -> void:
	position.y = _ground_y
	_velocity = Vector2.ZERO
	_state = State.LANDED
	_button.disabled = false


## 停留闪光：`GetFlashingColor(mCoinAge, 75)` 的三角波（1 → 55/255 → 1）
func _tick_flash() -> void:
	var phase := float(_age % int(FLASH_HALF_TICKS * 2.0)) / FLASH_HALF_TICKS
	var value := phase if phase <= 1.0 else 2.0 - phase
	var gray := lerpf(1.0, FLASH_MIN, value)
	## 只闪图标本身：头顶光效是独立粒子层，不跟着闪
	if _icon != null and is_instance_valid(_icon):
		_icon.modulate = Color(gray, gray, gray, 1.0)
	if _glow != null and is_instance_valid(_glow):
		_glow_phase = fmod(_glow_phase + 1.0 / TICK_RATE, GLOW_PERIOD)
		var swing := 0.5 - 0.5 * cos(_glow_phase / GLOW_PERIOD * TAU)
		_glow.modulate.a = lerpf(GLOW_ALPHA_MIN, GLOW_ALPHA_MAX, swing)
	if _arrow != null and is_instance_valid(_arrow):
		_arrow_phase = fmod(_arrow_phase + 1.0 / TICK_RATE, ARROW_PERIOD)
		## 原版 `0 EaseInOutWeak 10 EaseInOutWeak 0`：上去再回来
		var bob := 0.5 - 0.5 * cos(_arrow_phase / ARROW_PERIOD * TAU)
		_arrow.position.y = _arrow_base_y - ARROW_BOB * bob
#endregion


#region 取用（宿主轮询）
func get_def() -> LootDef:
	return _def


func get_state() -> State:
	return _state


## 是否已经被点过（宿主据此刻开始淡出 / 入账）
func is_clicked() -> bool:
	return _clicked


## 飞行是否已经播完（节点这时已经被释放或正要释放）
func is_finished() -> bool:
	return _state == State.DONE
#endregion


#region 点击
## 点开：立刻通知宿主（原版 `Coin::MouseDown()` → `PlayCollectSound()` + `Collect()`），
## 自己转成飞行状态（`Coin::UpdateCollected()`）
func _on_button_pressed() -> void:
	if _clicked or _state != State.LANDED:
		return
	_clicked = true
	_state = State.FLYING
	_button.disabled = true
	if _icon != null and is_instance_valid(_icon):
		_icon.modulate = Color.WHITE
	_play_pick_sound()
	if _glow != null and is_instance_valid(_glow):
		_glow.queue_free()
		_glow = null
	if _arrow != null and is_instance_valid(_arrow):
		_arrow.queue_free()
		_arrow = null
	picked.emit(_def)
	_start_fly()


## 原版 `UpdateCollected()` 的奖励分支：0→400 tick 里从原地飞到 (400,200) 并放大到 2 倍
func _start_fly() -> void:
	var half := _size()
	var destination := _fly_target - half * 0.5
	var seconds := FLY_TICKS / TICK_RATE
	scale = Vector2.ONE * FLY_SCALE_START
	var fly := create_tween().set_parallel()
	fly.tween_property(self, "position", destination, seconds) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	fly.tween_property(self, "scale", Vector2.ONE * FLY_SCALE_END, seconds) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	fly.finished.connect(_on_fly_finished)
	set_process(false)


## 飞到棋盘中央：这一件到此为止（颁奖屏马上盖上来）
func _on_fly_finished() -> void:
	_state = State.DONE
	queue_free()
#endregion


#region 内部
## 图标在屏幕上的实际大小（飞行落点与点击框都按它算）
func _size() -> Vector2:
	if _icon is Sprite2D:
		var sprite := _icon as Sprite2D
		if sprite.texture != null:
			return sprite.texture.get_size() * sprite.scale.abs()
	if _icon is Control:
		return (_icon as Control).size * _icon.scale.abs()
	return Vector2(50.0, 70.0)


## 点击框半径：图标半边长与最小边长取大
func _hit_radius() -> float:
	return maxf(_size().x, _size().y) * 0.5 + HIT_PADDING


## 贴图类战利品：按定义建一个居中 `Sprite2D`（走 `AssetRegistry`，不裸 load）
func _make_texture_icon(def: LootDef) -> Sprite2D:
	if def.texture_path.is_empty():
		return null
	var texture := AssetRegistry.get_texture(def.texture_path)
	if texture == null:
		Log.error("战利品：贴图取不到（%s）" % def.texture_path)
		return null
	var sprite := Sprite2D.new()
	sprite.name = "Icon"
	sprite.texture = _region_texture(texture, def.texture_region)
	sprite.scale = Vector2.ONE * def.texture_scale
	return sprite


## 图集裁切：`Sunflower_trophy.png` 是两帧横排，银 / 金各一帧
func _region_texture(texture: Texture2D, region: Rect2) -> Texture2D:
	if region.size.x <= 0.0 or region.size.y <= 0.0:
		return texture
	var atlas := AtlasTexture.new()
	atlas.atlas = texture
	atlas.region = region
	return atlas


## 点开音效（定义里没配就不播）
func _play_pick_sound() -> void:
	if _def == null or _def.sound_path.is_empty():
		return
	var stream := AssetRegistry.get_audio(_def.sound_path)
	if stream != null:
		SoundManager.play_sfx_with_pool(stream)
#endregion
