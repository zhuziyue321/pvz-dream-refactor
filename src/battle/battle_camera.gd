class_name BattleCamera
extends Camera2D
## 战斗镜头：进关先拍底图最左侧的房子，开场看僵尸时右移到右侧马路，选卡结束 / `camera_back()` 再移回。
##
## **任意宽高比规则（4:3 ~ 16:9）**：视口是按高度拉伸的（`keep_height`，4:3 = 800x600、
## 16:9 = 1066x600，中间任意比例都成立），三个停靠点一律按「底图 1400x600 与可见区」的**边对齐**
## 现算，多出来的宽度**均分到棋盘两侧** —— 换比例只换算式的输入，不换语义（视口一变
## `_on_viewport_resized()` 就把镜头吸附到当前停靠点）：
##   · 进关：可见区左沿 == 底图左沿 → 拍到房子（Dream `CAM_POS_INIT`）；
##   · 看僵尸：可见区右沿 == 底图右沿 → 拍到右侧僵尸入场的马路（Dream `CAM_POS_LOOK_ZOMBIE`）；
##   · 归位：棋盘在可见区里居中（画布 = 视口，所以相机 x = 0 就是「不偏移」，Dream `CAM_POS_ORI`
##     = 底图左沿 + 220）。
##
## 4:3（800x600）下这套算式逐像素退回原版 `../stabledecompile-master/Lawn/CutScene.cpp`：
## 棋盘居中 ⇔ 棋盘左沿贴屏幕左沿（`origin.x = 0`），进关 -220、看僵尸 380、归位 0，
## 与 `AnimateBoard()` 的 `mBoard->Move(BOARD_OFFSET, 0)` / `BOARD_IMAGE_WIDTH_OFFSET - 800` /
## `mBoard->Move(0, 0)` 完全一致；16:9 下是 -87 / 247 / 0（多出的宽度两侧均分）。
##
## 归位为什么选「居中」而不是「棋盘贴屏幕左沿」：HUD（卡槽栏 / 选卡面板 / 教程箭头 / 手持物）
## 全是屏幕坐标（CanvasLayer，不跟着相机），只有棋盘居中时「屏幕中心 == 棋盘中心」才能让一次
## `place_at(origin)` 在任意比例下都对得上；贴左会在宽屏下把卡槽栏甩到草坪中央，还得让 HUD 跟着相机。
##
## Tween 走 `global_position`，SINE + EASE_IN_OUT，互斥 kill 上一个 Tween（与 Dream
## `src/world/camera/main_game_camera.gd` 同口径）；底图 1400x600 画在棋盘左沿再往左
## `BattleMap.BACKGROUND_OFFSET_X`，所以停靠点按「底图左沿 + 视口宽」实时算，不写死 800x600 的魔数。
##
## HUD / Overlay / 手持物在独立 CanvasLayer（不跟随相机；跟手预览本来就是屏幕坐标的
## `CursorObject`，见 `HandSystem`），地图 / 阳光留在默认画布跟着走。

## 右移看僵尸的时长（原版 `TimePanRightStart` 1500 → `TimePanRightEnd` 3500 = 2000 tick）
const MOVE_SECONDS := 2.0
## 归位左移的时长（原版 `TimePanLeftStart` 4500 → `TimePanLeftEnd` 6000 = 1500 tick）：
## 原版回程比去程快，别把两段并成一个时长
const BACK_SECONDS := 1.5
## 底图宽（原版 1400x600 宽屏图，与 `BattleMap.BACKGROUND_OFFSET_X` 配套）
const BACKGROUND_WIDTH := 1400.0
## 归位停靠点在画布坐标里的 x（原版 `CAM_POS_ORI` = 底图左沿 + 220，换成「棋盘居中」就是 0）；
## 关卡 `_init()` 写 `camera_init_x = BattleCamera.CAM_POS_ORI` 就是一进关停在草坪
const CAM_POS_ORI := 0.0
## 原版 `Board::ShakeBoard()`：`mShakeCounter = 12` tick（0.12 秒），`CURVE_BOUNCE` 三角波
const SHAKE_SECONDS := 0.12
## X 方向每 tick 有 1/3 概率翻向（原版 `if (!Rand(3)) mShakeAmountX = -mShakeAmountX`）
const SHAKE_FLIP_CHANCE := 1.0 / 3.0

## 当前停靠点：视口比例变了要按它重算（`move_*` 起手就改，不等补间跑完）
enum Dock {
	ENTRY,
	LOOK_ZOMBIE,
	HOME,
	## 关卡 `camera_init_x` 指定的进关 x（只出现在进关那一瞬，之后归位就换回 HOME）
	CUSTOM,
}

var _map: BattleMap = null
var _move_tween: Tween = null
## 横移途中改过视口比例：落地后按新视口补一次吸附
var _resize_pending := false
## 现在停在哪个停靠点 / 关卡指定的进关 x（`Dock.CUSTOM` 时用）
var _dock := Dock.ENTRY
var _custom_x := 0.0
## 震屏：剩余秒数 / 总秒数 / 幅度 / X 当前朝向
var _shake_left := 0.0
var _shake_total := 0.0
var _shake_amount := Vector2.ZERO
var _shake_x_sign := 1.0


func _ready() -> void:
	make_current()
	get_viewport().size_changed.connect(_on_viewport_resized)


func _process(delta: float) -> void:
	if _shake_left <= 0.0:
		return
	_shake_left = maxf(_shake_left - delta, 0.0)
	if _shake_left <= 0.0:
		offset = Vector2.ZERO
		return
	## 原版：`TodAnimateCurve(12, 0, counter, 0, amount, CURVE_BOUNCE)`，
	## `TodCurveBounce(t) = 1 - |2t - 1|`，峰值在中间
	var age := 1.0 - _shake_left / _shake_total
	var bounce := 1.0 - absf(2.0 * age - 1.0)
	if randf() < SHAKE_FLIP_CHANCE:
		_shake_x_sign = -_shake_x_sign
	offset = Vector2(_shake_amount.x * bounce * _shake_x_sign, _shake_amount.y * bounce)


## 原版 `Board::ShakeBoard(theShakeAmountX, theShakeAmountY)`：只晃棋盘（HUD 在 CanvasLayer 不跟着动）
func shake(amount: Vector2, seconds: float = SHAKE_SECONDS) -> void:
	if seconds <= 0.0:
		return
	_shake_amount = amount
	_shake_total = seconds
	_shake_left = seconds
	_shake_x_sign = 1.0


## 绑定本场地图；[param start_x] 是关卡 `_init()` 里的 `camera_init_x`：
## 留 NAN = 进关落到「拍房子」的停靠点（默认，完整播过场）；
## 数字 = 一进关就停在这个 x（`CAM_POS_ORI` = 草坪归位点，保龄球这类非滚动过场用）。
func bind(map: BattleMap, start_x: float = NAN) -> void:
	_map = map
	_resize_pending = false
	if is_nan(start_x):
		_dock = Dock.ENTRY
	else:
		_dock = Dock.CUSTOM
		_custom_x = start_x
	global_position = _dock_position(_dock)


## 进关停靠点：可见区左沿 == 底图左沿（原版过场起点拍到房子，Dream `CAM_POS_INIT`）
func get_entry_position() -> Vector2:
	return Vector2(_background_left(), 0.0)


## 归位停靠点：棋盘在可见区里居中 —— 画布就是视口，相机 x = 0 即「不偏移」；
## 4:3 下 `origin.x = 0`，等价原版 `mBoard->Move(0, 0)`（Dream `CAM_POS_ORI`）
func get_home_position() -> Vector2:
	return Vector2(CAM_POS_ORI, 0.0)


## 看僵尸停靠点：可见区右沿贴住底图右沿（Dream `CAM_POS_LOOK_ZOMBIE`）
func get_look_zombie_position() -> Vector2:
	var view_width := get_viewport_rect().size.x
	var right_edge := _background_left() + BACKGROUND_WIDTH - view_width
	## 视口比底图还宽时右贴会让画面跑出底图左边，退到「拍房子」那个停靠点
	return Vector2(maxf(get_entry_position().x, right_edge), 0.0)


## 看僵尸：事件里摆好预览僵尸、停一会儿再 await 本方法
func move_look_zombie() -> void:
	_dock = Dock.LOOK_ZOMBIE
	await move_to(get_look_zombie_position())


## 归位：已在原点就直接返回，1-1 的 CameraBack 事件不会白等一轮；不在就 1.5 秒滑回去
func move_back_ori() -> void:
	_dock = Dock.HOME
	await move_to(get_home_position(), BACK_SECONDS)


## 失败过场：镜头右移回「拍房子」停靠点（原版 `AnimateBoard()` 1500→3500 把棋盘推到
## `BOARD_OFFSET`，`CutScene::UpdateZombiesWon()` 那一段）。与 `move_back_ori()` 对称：
## 先把停靠点改掉，补间跑完（或中途被掐）都停在 ENTRY。
func move_entry() -> void:
	_dock = Dock.ENTRY
	await move_to(get_entry_position())


func move_to(target: Vector2, duration: float = MOVE_SECONDS) -> void:
	if _move_tween != null and _move_tween.is_valid():
		_move_tween.kill()
	_resize_pending = false
	if duration <= 0.0 or global_position.is_equal_approx(target):
		global_position = target
		return
	_move_tween = create_tween()
	_move_tween.tween_property(self, "global_position", target, duration)\
		.set_trans(Tween.TRANS_SINE)\
		.set_ease(Tween.EASE_IN_OUT)
	await _move_tween.finished
	## 这趟横移途中改过窗口比例：目的地已经按新视口重算了，落地后补一次吸附
	if _resize_pending:
		_resize_pending = false
		global_position = _dock_position(_dock)


## 视口比例变了（拖窗口 / 切全屏，4:3 ~ 16:9 任意）：停靠点是现算的，重算后吸附过去
##
## 横移途中只记一笔，等补间落地再补吸附 —— `Tween.kill()` 不发 `finished`，
## 中途掐掉会把 `await move_to()` 的流程协程永久挂住。
func _on_viewport_resized() -> void:
	if _map == null:
		return
	if _move_tween != null and _move_tween.is_valid() and _move_tween.is_running():
		_resize_pending = true
		return
	global_position = _dock_position(_dock)


func _dock_position(dock: int) -> Vector2:
	match dock:
		Dock.CUSTOM:
			return Vector2(_custom_x, 0.0)
		Dock.LOOK_ZOMBIE:
			return get_look_zombie_position()
		Dock.HOME:
			return get_home_position()
		_:
			return get_entry_position()


## 底图左沿（画布坐标）：棋盘左沿再往左 `BACKGROUND_OFFSET_X`（原版 `BOARD_OFFSET`，底图 1:1）
func _background_left() -> float:
	var board_left := -BattleMap.BACKGROUND_OFFSET_X
	if _map != null:
		board_left = _map.get_battle_origin().x - BattleMap.BACKGROUND_OFFSET_X
	return board_left
