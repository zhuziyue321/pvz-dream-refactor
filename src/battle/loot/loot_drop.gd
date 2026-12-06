class_name LootDrop
extends Node2D
## 关卡结束时掉在草坪上的战利品（原版 `Coin` 的关卡奖励那几支：`COIN_TROPHY` /
## `COIN_FINAL_SEED_PACKET` / `COIN_AWARD_MONEY_BAG`）。
##
## 一件战利品只负责自己的一生，业务（掉什么 / 入账 / 结算）全归宿主：
##   1. **掉落**：从落点上方匀速落到地面（原版 `COIN_MOTION_COIN` 的落地表现）；
##   2. **停留**：落地后周期闪光（原版 `GetFlashingColor(mCoinAge, 75)`，灰度 55~255 三角波，
##      1.25 秒一轮）+ 上下轻浮动；超时（[constant AUTO_PICK_SECONDS]）自动收走，避免把流程卡死；
##   3. **点击**：礼物盒打开（`Present` → `PresentOpen`）→ 战利品从盒中浮出、放大 → 停一下 →
##      飞向屏幕中央并淡出 → 发 `picked(def)` 后自毁。
##
## 坐标口径：本节点原点 = 礼物盒中心（原版 80x80 框的左上角 + 40）。宿主摆位 / 飞行目标
## 一律给**屏幕坐标**（本节点挂在 `UILayer` 下，不受相机影响）。
##
## 战利品图标由宿主建好传进来（贴图类 / 种子包的植物 idle 首帧），本类不认识植物与注册表。

## 点开动画播完、准备结算：参数是这件战利品的定义
signal picked(def: LootDef)

## 与手持物（4092）/ 全屏面板（4096）之间的层号：战利品压住手持物，让给结算面板
const Z_INDEX := 4093
## 起落点（宿主把节点摆在落点上方，这个量是相对落点的起始高度）
const DROP_START_OFFSET := Vector2(0.0, -60.0)
## 落地时长（原版 `COIN_MOTION_COIN` 的落差不大，0.45 秒够看清）
const DROP_SECONDS := 0.45
## 落地后的闪光：原版 75 帧 @60fps = 1.25 秒一轮，灰度在 55/255 与 1 之间来回
const FLASH_PERIOD := 1.25
const FLASH_MIN := 55.0 / 255.0
## 落地后的上下浮动幅度 / 半周期
const BOB_HEIGHT := 3.0
const BOB_HALF_PERIOD := 0.45
## 礼物盒打开的放大过程
const OPEN_SECONDS := 0.18
## 战利品浮出的时长与终点（相对盒子中心）
const ICON_POP_SECONDS := 0.32
const ICON_REST_OFFSET := Vector2(0.0, -36.0)
## 浮出后停一下再飞走（原版点开奖励后先让玩家看清是什么）
const HOLD_SECONDS := 0.45
## 飞向屏幕中央 + 淡出的时长
const FLY_SECONDS := 0.55
## 飞走时图标放到多大（原版是放大占屏 → 白屏）
const FLY_SCALE := 1.5
## 没人点就自动收走的兜底秒数（原版奖励不消失；这里防止流程永远等下去）
const AUTO_PICK_SECONDS := 25.0
## 点开音效（没配 / 取不到就不播）
const DEFAULT_PICK_SOUND := "res://pak/sounds/prize.ogg"

## 这一件的状态
enum State { DROPPING, LANDED, OPENING, DONE }

@onready var _present: Sprite2D = $Present
@onready var _present_open: Sprite2D = $PresentOpen
@onready var _icon_slot: Node2D = $IconSlot
@onready var _button: Button = $Button

## 这件战利品的数据（宿主在 `setup()` 里给）
var _def: LootDef = null
## 盒子打开后浮出来的那个图标（贴图类由本类建；种子包类由宿主传）
var _icon: Node2D = null
## 图标稳定时的缩放（宿主设好，浮出时从 0 长到它）
var _icon_final_scale := Vector2.ONE
## 图标静止时的位置（种子包带卡面偏移，浮出要绕着它走，不能归零）
var _icon_base_position := Vector2.ZERO
## 落地 y（屏幕坐标）
var _ground_y := 0.0
## 飞向哪儿（屏幕坐标，通常是视口中心）
var _fly_target := Vector2.ZERO
## 当前状态
var _state: State = State.DROPPING
## 是否已经被点过（防连点 / 防重复结算）
var _picked := false
## 闪光 / 浮动的循环 tween（点开时要停掉，否则会跟淡出抢 modulate / position）
var _flash_tween: Tween = null
var _bob_tween: Tween = null
## 自动收走的计时协程是否已经起过
var _auto_pick_started := false


func _ready() -> void:
	z_index = Z_INDEX
	_button.pressed.connect(_on_button_pressed)
	_button.disabled = true
	set_process(false)


#region 装配
## 装配一件战利品（**在 `add_child()` 之前调**）：
##
## [param def] 战利品定义；[param seed_icon] 种子包类的植物外观（贴图类传 null，本类自己建贴图）；
## [param fly_target] 点开后飞向的屏幕坐标（一般是视口中心）。
## 返回 false = 这一件建不起来（宿主只记日志、直接结算）。
func setup(def: LootDef, seed_icon: Node2D, fly_target: Vector2) -> bool:
	if def == null:
		Log.error("战利品：定义为空，掉落物没有建出来")
		return false
	_def = def
	_fly_target = fly_target
	var slot := get_node_or_null(^"IconSlot") as Node2D
	if slot == null:
		Log.error("战利品：场景缺 IconSlot，掉落物没有建出来")
		return false
	_icon = seed_icon
	if _icon == null:
		_icon = _make_texture_icon(def)
	if _icon != null:
		_icon_final_scale = _icon.scale
		_icon_base_position = _icon.position
		_icon.visible = false
		_icon.scale = Vector2.ZERO
		slot.add_child(_icon)
	return true


## 开始下落：节点当前位置是起点，[param ground_position] 是落点（屏幕坐标）
func begin_drop(ground_position: Vector2) -> void:
	_ground_y = ground_position.y
	position = ground_position + DROP_START_OFFSET
	if _icon != null:
		_icon.position = Vector2.ZERO
	_state = State.DROPPING
	var fall := create_tween()
	fall.tween_property(self, "position:y", _ground_y, DROP_SECONDS) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	fall.finished.connect(_on_landed)
#endregion


#region 取用（探针 / 宿主轮询）
func get_def() -> LootDef:
	return _def


func get_state() -> State:
	return _state


## 是否已经被点开（点开动画已经开始）
func is_picked() -> bool:
	return _picked


## 点开动画是否已经播完（宿主据此继续结算；节点这时已被释放或正要释放）
func is_finished() -> bool:
	return _state == State.DONE
#endregion


#region 停留 / 点击
## 落地：起闪光 + 浮动 + 自动收走兜底
func _on_landed() -> void:
	if _state != State.DROPPING:
		return
	_state = State.LANDED
	_button.disabled = false
	_start_flash()
	_start_bob()
	_start_auto_pick()


## 闪光：原版 `Coin::Draw` 的关卡奖励三角波（1 → 55/255 → 1，周期 1.25 秒）
func _start_flash() -> void:
	_flash_tween = create_tween()
	_flash_tween.set_loops()
	var dim := Color(FLASH_MIN, FLASH_MIN, FLASH_MIN, 1.0)
	_flash_tween.tween_property(self, "modulate", dim, FLASH_PERIOD * 0.5) \
		.set_trans(Tween.TRANS_LINEAR)
	_flash_tween.tween_property(self, "modulate", Color.WHITE, FLASH_PERIOD * 0.5) \
		.set_trans(Tween.TRANS_LINEAR)


## 上下轻浮动：让落地后的战利品有「在等你点」的呼吸感
func _start_bob() -> void:
	_bob_tween = create_tween()
	_bob_tween.set_loops()
	_bob_tween.tween_property(_present, "position:y", -BOB_HEIGHT, BOB_HALF_PERIOD) \
		.set_trans(Tween.TRANS_SINE)
	_bob_tween.tween_property(_present, "position:y", 0.0, BOB_HALF_PERIOD) \
		.set_trans(Tween.TRANS_SINE)


## 没人点也要把流程放下去（原版奖励不消失，这里是防卡死的上限）
func _start_auto_pick() -> void:
	if _auto_pick_started:
		return
	_auto_pick_started = true
	## `process_always = false`：暂停菜单打开时这段计时跟着一起停
	await get_tree().create_timer(AUTO_PICK_SECONDS, false).timeout
	if not is_instance_valid(self) or _picked:
		return
	Log.info("战利品：%s 超过 %.0f 秒没人点，自动收走"
		% [String(_def.id) if _def != null else "?", AUTO_PICK_SECONDS])
	_on_button_pressed()


func _on_button_pressed() -> void:
	if _picked or _state != State.LANDED:
		return
	_picked = true
	_state = State.OPENING
	_button.disabled = true
	_stop_loop_tweens()
	_play_pick_sound()
	_play_open_animation()


## 停掉闪光 / 浮动（它们会跟接下来的打开动画抢 modulate / position）
func _stop_loop_tweens() -> void:
	if _flash_tween != null and _flash_tween.is_valid():
		_flash_tween.kill()
	_flash_tween = null
	if _bob_tween != null and _bob_tween.is_valid():
		_bob_tween.kill()
	_bob_tween = null
	modulate = Color.WHITE
	_present.position.y = 0.0


## 点开的那串动画：开盒 → 战利品浮出放大 → 停一下 → 飞向屏幕中央 → 淡出 → `picked`
func _play_open_animation() -> void:
	_present.visible = false
	_present_open.visible = true
	_present_open.scale = Vector2(0.8, 0.8)
	var open := create_tween()
	open.tween_property(_present_open, "scale", Vector2.ONE, OPEN_SECONDS) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	var pop := create_tween()
	pop.tween_interval(OPEN_SECONDS * 0.4)
	pop.set_parallel()
	if _icon != null:
		_icon.visible = true
		_icon.scale = Vector2.ZERO
		_icon.position = _icon_base_position
		pop.tween_property(_icon, "position", _icon_base_position + ICON_REST_OFFSET,
			ICON_POP_SECONDS).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		pop.tween_property(_icon, "scale", _icon_final_scale, ICON_POP_SECONDS) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	pop.finished.connect(_on_hold_finished)


## 浮出停稳后：整件战利品飞向屏幕中央、放大、淡出，然后通知宿主
func _on_hold_finished() -> void:
	if not is_instance_valid(self):
		return
	await get_tree().create_timer(HOLD_SECONDS, false).timeout
	if not is_instance_valid(self) or _state != State.OPENING:
		return
	var to_center := _fly_target - global_position
	var fly := create_tween()
	fly.set_parallel()
	fly.tween_property(self, "position", position + to_center, FLY_SECONDS) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	fly.tween_property(self, "scale", scale * FLY_SCALE, FLY_SECONDS)
	fly.tween_property(self, "modulate:a", 0.0, FLY_SECONDS)
	if _present_open != null and is_instance_valid(_present_open):
		fly.tween_property(_present_open, "modulate:a", 0.0, FLY_SECONDS)
	fly.finished.connect(_on_fly_finished)


## 飞到中央：把「拿到了什么」交给宿主（入账 / 结算），自己退场
func _on_fly_finished() -> void:
	_state = State.DONE
	picked.emit(_def)
	queue_free()
#endregion


#region 内部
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
	sprite.texture = texture
	sprite.scale = Vector2.ONE * def.texture_scale
	return sprite


## 点开音效：定义里没配就用默认（原版 `FOLEY_PRIZE`）
func _play_pick_sound() -> void:
	var path := DEFAULT_PICK_SOUND
	if _def != null and not _def.sound_path.is_empty():
		path = _def.sound_path
	var stream := AssetRegistry.get_audio(path)
	if stream != null:
		SoundManager.play_sfx_with_pool(stream)
#endregion
