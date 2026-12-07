class_name TutorialAdvice
extends Control
## 1-1 教程的提示条 + 箭头（原版 `MessageWidget` 的 TUTORIAL 档 / `Board::TutorialArrowShow()`）。
##
## 只管「显示什么、指哪」：台词与时机由关卡脚本的 `run_flow()` 一句一句排，
## 目标在哪由战斗场景算好再传进来（本类不认识卡槽 / 阳光 / 草坪）。
##
## 提示条照原版 `MessageWidget::Draw()` 的 TUTORIAL_LEVEL1 档（1-1 用的就是这一档）：
## 通栏纯黑条钉在 `y = 400`、高 110（黑 alpha 128），文字 (253, 245, 173) 28 号、
## 在条内垂直居中再上移 4px（原版 `aTextOffsetY = -4`）；几何全在 tscn 里，本类不摆位。
##
## 另有一档底部小提示条（原版 `MESSAGE_STYLE_HINT_FAST`，2-1 第一次捡到钱时用）：
## 同色同字号，条贴在 `y = 527`、高 55，`mDuration = 500` tick → 5 秒后自己收起
## （[method show_fast_hint]）。两档各占一个 Panel，互不影响。
## 文字按原版 `AnimateCurve(75, 0, counter % 75, 192, 255, BOUNCE_SLOW_MIDDLE)` 呼吸。
## 文字外观：原版这一档也用 `FONT_HOUSEOFTERROR28`，黑描边与右下阴影是烤在位图字模里的
## （`pak/data/HouseofTerror28.png` 实测：黑边 上/左 3px、下 6px、右 5px）。`方正少儿_GBK`
## 没有那层，tcn 里用「3px 黑描边 + 带 3px 描边的黑色阴影副本偏移 (2,3)」复刻，两处差值
## 正好落在下 3+3=6 / 右 3+2=5（与 `HouseNameNotice` 的「{用户名}的房子」同一口径）。
## 副本自己不描边会被前景的 3px 描边整块盖住（2,3 < 3），所以 `shadow_outline_size = 3` 不能省。
## 阴影颜色带 alpha，随 `modulate.a` 的呼吸一起明暗，对应原版 `aOutlineColor.mAlpha = aColor.mAlpha`。
##
## 箭头照原版 `PARTICLE_SEED_PACKET_PICK`（`pak/particles/SeedPacketPick.xml`）**唯一**那个发射器：
##   · `DownArrow.png` 32x26、粒子色 `(1, .9, .4)`，落在「系统原点 + (25, 80)」；
##   · 粒子场 `Position` 是 `0 EaseInOutWeak 10 EaseInOutWeak 0`、寿命 40 tick，
##     也就是每 0.4 秒向下漂 10px 再回位（`SystemLoops` / `ParticleLoops` → 一直循环）；
##   · **`ParticleStretch = -1`**：`RenderParticle()` 把它当 Y 轴缩放传进变换矩阵
##     （`TodScaleRotateTransformMatrix(..., scaleX, stretch * scale)`），负值 = 上下翻过来，
##     于是这枚画着朝下的箭头**尖朝上**，从卡槽栏下面顶指种子包 —— 别按贴图方向想当然。
## 系统原点 = 种子包左上角（原版 `TutorialArrowShow(mSeedBank->mX + packet.mX, ...)`），
## 走 `RENDER_LAYER_TOP`，所以这里就是 Overlay 上的一个 `Sprite2D`：
## 原版那套粒子只是「静态图 + 一个位移场」，循环发射等价于摆一个精灵 + 本类的浮动驱动，
## 不必为一颗粒子起一整套 `TodParticle`（那套也没有 `SpawnMinActive` 补员）。
##
## 原版这一步**没有**光晕：`SeedPacketGlow` 只属于 `SeedPacket.xml`（`PARTICLE_SEED_PACKET`），
## 不是 `SeedPacketPick.xml`，别混进来。
##
## 与原版的差异：原版**没有**「指阳光」的箭头（1-1 的太阳只弹提示条），本作的
## `arrow_sun()` 是自加的一步，沿用同一枚箭头悬在阳光上方、尖朝下（见 `docs/模块/关卡1-1.md` §5）。

## 提示文字变化（空串 = 收起）
signal advice_changed(text: String)

## 箭头指向的目标类型
enum Mode { NONE, CARD, SUN, SHOVEL, POINT }

## 呼吸周期（原版 `AnimateCurve(75, 0, counter % 75, 192, 255, ...)` = 0.75 秒）
const PULSE_SECONDS := 0.75
const ALPHA_MIN := 192.0
const ALPHA_MAX := 255.0
## 底部小提示条停多久（原版 `MessageWidget::SetLabel()`：HINT_FAST 的 `mDuration = 500` tick）
const FAST_HINT_SECONDS := 5.0
## `SeedPacketPick.xml` 的发射器偏移（系统原点 = 种子包左上角）
const CARD_ARROW_OFFSET := Vector2(25.0, 80.0)
## `Arrow` 发射器的粒子色（`ParticleRed 1` / `ParticleGreen .9` / `ParticleBlue .4`）
const ARROW_TINT := Color(1.0, 0.9, 0.4, 1.0)
## `Position` 场一轮的秒数（= `ParticleDuration` 40 tick）与最大下漂距离
const BOB_SECONDS := 0.4
const BOB_DISTANCE := 10.0
## 阳光箭头相对阳光中心的上移（原版没有这一步，取一个不压住阳光的高度）
const SUN_ARROW_LIFT := 46.0

@onready var _panel: PanelContainer = $HintPanel
@onready var _label: Label = $HintPanel/HintLabel
@onready var _fast_panel: PanelContainer = $FastHintPanel
@onready var _fast_label: Label = $FastHintPanel/FastHintLabel
@onready var _arrow: Control = $Arrow
@onready var _tip: Sprite2D = $Arrow/Tip

var _pulse: Tween = null
## 底部小提示条的倒计时（`mDuration = 500` tick，到点自己收起）
var _fast_tween: Tween = null
## 当前指向（NONE = 收起）
var _mode: Mode = Mode.NONE
## 目标锚点（父节点局部坐标）：卡 = 种子包左上角，阳光 = 阳光中心
var _anchor: Vector2 = Vector2.ZERO
## 浮动驱动已经跑了多少秒（切目标时归零，同一目标内连续累加）
var _bob_elapsed := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.hide()
	_fast_panel.hide()
	_arrow.hide()
	_tip.modulate = ARROW_TINT
	set_process(false)


func _exit_tree() -> void:
	_stop_pulse()
	if _fast_tween != null and _fast_tween.is_valid():
		_fast_tween.kill()
	_fast_tween = null


func _process(delta: float) -> void:
	_bob_elapsed += delta
	_apply_pointer()


#region 提示条
## 显示一句台词；空串 = 收起
func show_advice(text: String) -> void:
	if text.is_empty():
		hide_advice()
		return
	_label.text = text
	_panel.show()
	_start_pulse()
	advice_changed.emit(text)


func hide_advice() -> void:
	_panel.hide()
	_stop_pulse_if_idle()


## 底部小提示条（原版 `MESSAGE_STYLE_HINT_FAST`）：显示一句；[param seconds] 到点自己收起
## （原版 `mDuration = 500` tick）
##
## 用在「第一次捡到钱」这种战斗中临时插入的一句话：它不参与关卡流程，弹完就散，
## 所以不占 `HintPanel` 那条通栏（那条由 1-1 的流程事件独占）。
func show_fast_hint(text: String, seconds: float = FAST_HINT_SECONDS) -> void:
	if text.is_empty():
		hide_fast_hint()
		return
	if _fast_tween != null and _fast_tween.is_valid():
		_fast_tween.kill()
	_fast_label.text = text
	_fast_panel.show()
	_start_pulse()
	advice_changed.emit(text)
	_fast_tween = create_tween()
	_fast_tween.tween_interval(maxf(seconds, 0.01))
	_fast_tween.tween_callback(hide_fast_hint)


func hide_fast_hint() -> void:
	if _fast_tween != null and _fast_tween.is_valid():
		_fast_tween.kill()
	_fast_tween = null
	_fast_panel.hide()
	_stop_pulse_if_idle()


## 底部小提示条现在开着没有（探针 / 调试用）
func is_fast_hint_visible() -> bool:
	return _fast_panel.visible


func _start_pulse() -> void:
	_stop_pulse()
	_pulse = create_tween().set_loops()
	_pulse.tween_method(_apply_pulse, 0.0, 1.0, PULSE_SECONDS)


func _stop_pulse_if_idle() -> void:
	if _panel.visible or _fast_panel.visible:
		return
	_stop_pulse()


func _stop_pulse() -> void:
	if _pulse != null and _pulse.is_valid():
		_pulse.kill()
	_pulse = null
	_apply_pulse(0.5)


func _apply_pulse(t: float) -> void:
	if not is_instance_valid(_label) or not is_instance_valid(_fast_label):
		return
	var bounce := 1.0 - absf(2.0 * t - 1.0)
	var warped := 2.0 * bounce - bounce * bounce
	var alpha := lerpf(ALPHA_MIN, ALPHA_MAX, warped) / 255.0
	_label.modulate.a = alpha
	_fast_label.modulate.a = alpha
#endregion


#region 箭头
## 箭头指向卡槽里的某张种子包：[param packet_top_left] = 种子包左上角（本控件的局部坐标）
##
## 每帧由宿主重算（卡槽栏滑入 / 窗口改尺寸都跟得上），所以这里只更新锚点不重置浮动相位。
func point_at_seed_packet(packet_top_left: Vector2) -> void:
	_enter_mode(Mode.CARD)
	_anchor = packet_top_left
	_apply_pointer()


## 箭头指向场上的一颗阳光：[param sun_center] = 阳光中心（本控件的局部坐标）
func point_at_sun(sun_center: Vector2) -> void:
	_enter_mode(Mode.SUN)
	_anchor = sun_center
	_apply_pointer()


## 箭头指向卡槽右边的铲子：[param arrow_origin] = 原版 `TutorialArrowShow()`
## 给的系统原点（= 铲子按钮中心 x、按钮底边上方 65px，本控件的局部坐标）
func point_at_shovel(arrow_origin: Vector2) -> void:
	_enter_mode(Mode.SHOVEL)
	_anchor = arrow_origin
	_apply_pointer()


## 箭头指向草坪上的**任意一个点**（[param center] 是本控件的局部坐标）：
## 格心用「能种那一格的中心」，指植物用「植物头顶」——与指阳光同口径，箭尖朝下
## （Dream `arrow_lawn()` / `arrow_plant()` 用的就是这一支）。
func point_at_point(center: Vector2) -> void:
	_enter_mode(Mode.POINT)
	_anchor = center
	_apply_pointer()


func hide_pointer() -> void:
	_mode = Mode.NONE
	_bob_elapsed = 0.0
	_arrow.hide()
	set_process(false)


func has_pointer() -> bool:
	return _mode != Mode.NONE


## 换目标：切到有效目标时归零浮动相位并点亮箭头，切回 NONE 时交给 `hide_pointer()`
func _enter_mode(mode: Mode) -> void:
	if _mode == mode:
		return
	_mode = mode
	_bob_elapsed = 0.0
	_arrow.position = _anchor
	_arrow.show()
	## 原版贴图朝下 + `ParticleStretch = -1` 上下翻转 → 指种子包 / 铲子时箭尖朝上（顶指按钮）；
	## 自加的指阳光那一步不翻，箭尖朝下对着阳光
	_tip.flip_v = mode == Mode.CARD or mode == Mode.SHOVEL
	set_process(true)


## 按当前目标摆好箭头（浮动相位由 `_process` 推进）
func _apply_pointer() -> void:
	if _mode == Mode.NONE:
		return
	_arrow.position = _anchor
	var points_up := _mode == Mode.CARD or _mode == Mode.SHOVEL
	var offset := CARD_ARROW_OFFSET if points_up else Vector2(0.0, -SUN_ARROW_LIFT)
	_tip.position = offset + Vector2(0.0, _bob_offset())


## 原版粒子场 `0 EaseInOutWeak 10 EaseInOutWeak 0`：前半个寿命漂到 10、后半个寿命回 0，
## 段内走 `TodCurveS()`（smoothstep）；粒子一轮 40 tick，循环发射 → 0.4 秒一个来回
func _bob_offset() -> float:
	var t := fmod(_bob_elapsed, BOB_SECONDS) / BOB_SECONDS
	var curve := _tod_curve_s(t * 2.0) if t <= 0.5 else 1.0 - _tod_curve_s((t - 0.5) * 2.0)
	return curve * BOB_DISTANCE


## 原版 `TodCurveS()`（`TodCommon.cpp`）：`3t² - 2t³`
static func _tod_curve_s(t: float) -> float:
	var x := clampf(t, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)
#endregion
