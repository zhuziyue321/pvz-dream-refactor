extends Control
class_name TitleScreen

## 启动标题画面（TitleScreen）：首帧黑屏 → 草坪标题 + 草皮加载条
##
## 参照 `../PvZ-Portable-main/src/Lawn/Widget/TitleScreen.cpp`（原版行号基准）：
##   · 背景 titlescreen.jpg、logo 从屏幕上方弹入、logo 下方一条草皮加载条；
##   · 加载条 = dirt 打底 + grass 按进度裁剪 + 前端滚动的草皮卷（SodRollCap）；
##   · 草条与「点击开始」按钮共用同一条 y 轴：按钮 y 由 counter 算出来，
##     草条始终 = 按钮 y - 17（所以整条草皮是**从屏幕下方滑入**的，不是原地出现）；
##   · 进度跨过 11% / 32% / 54% / 72% / 91% 时各冒一株小芽，最后一处是僵尸头；
##     逐帧数据照抄 reanim，见 `loadbar_reanim_data.gd`（18fps，播放到末帧保持）。
##
## ★ 原版 `Update()` 跑在 **100Hz**、靠「帧计数 mTitleStateCounter」算位置，这里也
##   按 100Hz 定步长推进（`TICK`），不再用 Tween 近似时序 —— 这是「数值对齐」的前提：
##   原版 `PvzpAnimateCurve` 的 EASE_IN = t²、BOUNCE = 1-|2t-1|（**冲过头再落回起点**），
##   所以 logo 最终停在 10、按钮最终停在 **534**（529 只是弹跳的最高点，不是终点）。
##   （counter 现在只服务 logo / 按钮 / 草条滑入；进度条本体见下面「条宽度」一条。）
##
## ★ pivot 差异（最容易错位的一处）：
##   · `DrawImage` 系（标题背景 / logo / dirt / grass）原版坐标是**左上角**；
##   · reanim 子图也是**左上角**：`Reanimation::DrawTrack` 先把矩阵平移 (宽/2, 高/2)，
##     而 `BltMatrix` 的顶点本来就是 (-宽/2,-高/2)，两个半宽正好抵消 —— 平移量落在左上角，
##     旋转/缩放也绕左上角做。对应 Godot 的 `Sprite2D.centered = false`
##     （本项目所有 reanim 角色场景都是这个约定）；按中心摆会整体偏左上半个图。
##   · 唯一用**图片中心**的是草皮卷 SodRollCap：它是 `PvzpScaleRotateTransformMatrix`
##     直接给的矩阵（没有那段 pivot 平移），所以保持默认 `centered = true`。
##   · 旋转符号：原版矩阵在屏幕坐标里等价于「按 -rad 旋转」，Godot 的 `rotation`
##     因此要取相反数（草皮卷 aRotation = -rollLen/180*2π → Godot 用 +rollLen/180*2π）；
##     reanim 的 `<kx>` 因为 `MatrixFromTransform` 内部已取过负号，两负抵消 → 直接用 `kx`，
##     而 `<ky>` 与 `<kx>` 不等时是**斜切**（差 180° 即镜像），要用 Godot 的 `skew` 还原。
##
## ★ 这里的进度条是**真实的**：`_pump_loading()` 每帧按时间预算把
##   `AssetPreloader.collect_stages()` 里的资源灌进 `AssetRegistry` 缓存 —— 等价于原版的
##   loading thread。加载完成后运行时不再有「第一次取某资源才读盘」的懒加载
##   （清单见 `src/core/resource/asset_preloader.gd`）。
##
## ★ 进度按**阶段耗时加权**：加载被拆成若干阶段（`AssetPreloader.collect_stages()` 的资源阶段
##   + 模组装载），每段单独计时；权重取**上次启动实测的该段耗时**
##   （存 `user://load_profile.ini`，首次启动退回「按条数」），段内按已完成条数取比例。
##   于是「条走过的比例」≈「时间过去的比例」，大资源不会一闪而过、小资源不会挤在一小段里。
##   模组一帧装一个（`ModLoader.install_step()`），段内比例按「本次装了几个」算 ——
##   条和「还有多少没装」是同一件事，不会出现「条都走完了还在装模组」。
##
## ★ 表现基准是 `../stabledecompile-master/Lawn/Widget/TitleScreen.cpp`（原版行为），
##   Dream 只作实现参考。原版的 PopCap logo 段按需求**不实现**（首帧黑屏后直接进标题）。
##   保留原版的**速度模型**：条宽不是「进度 × 总宽」，而是按 `mBarVel` 每 tick 累加，
##   由「EASE_IN(进度) 对应宽度 − 当前宽度」做加速度修正，再夹在 [minVel, maxVel]
##   之间（见 `_advance_bar()`，逐行对应原版 Update 的后半段）。
##
## ★ 加载完成后**必须由玩家点击按钮**才进主菜单（原版 mLoadingThreadComplete 之后
##   等 ButtonDepress / MouseDown）。只有探针 / 无头跑批那几种场合跳过整段界面
##   （见 `_should_skip_animation()`），否则每一次 wait_scene("start_menu") 都会被卡住。
##
## ★ 画面基准是 16:9 的 1066x600（`project.godot` 用 `canvas_items` + `keep_height`）：
##   窗口比例 16:9~4:3 任意，`Stage` 是居中固定的 1066x600 画布，窄窗口时左右对称裁掉，
##   所以画布里所有坐标都按 1066x600 写死（BAR_X / SPROUT_ORIGIN 已从原版 800 换到 1066）。
##   `Black` 与 `Stage` 之外只有全屏黑底，窗口比 16:9 还宽时露黑。
##   背景已换成 1066x600 自制扩图 `assets/image/ui/ui_title_screen/title_background.png`
##   （原版 titlescreen.jpg 只有 800x600，中心 800 保持 1:1、左右各补 133px）。
##   尺寸与 `Stage` 画布一致，`Bg` 用 `KEEP_ASPECT_CENTERED` 即 1:1 铺满，不再需要镜像补边。


enum E_State {
	WaitFirstDraw,	## 首帧之前：纯黑，让窗口先出来
	Loading,		## 草坪标题 + logo 弹入 + 加载条滑入并推进
	Ready,			## 加载完成，等玩家点「点击开始」
}

## 原版 `PvzpCurves` 里用到的两条：
##   EASE_IN = t²（`PvzpCurveQuad`）
##   BOUNCE  = 1-|2t-1|（`PvzpCurveBounce`，中点冲到终点、末尾又落回起点）
enum E_Curve { EaseIn, Bounce }

## 加载完成后进哪一屏（原版 LoadingCompleted → SelectorScreen）
const START_MENU_PATH := "res://src/menus/start_menu/start_menu.tscn"

## 原版 `Update()` 的固定步长：100Hz（mTitleStateCounter 每帧 -1）
const TICK := 0.01
## 进入 TITLESTATE_SCREEN 时的 counter（原版 mTitleStateDuration = 100）
const COUNTER_START := 100

## 加载条（原版 mTotalBarWidth / 16:9 基准 1066x600 下的居中坐标）
const TOTAL_BAR_WIDTH := 314.0
## 草条左端：原版 mStartButton->mX = (mWidth - IMAGE_LOADBAR_DIRT->mWidth) / 2
## 基准从原版 800 扩到 16:9 的 1066 后 = (1066 - 321) / 2，居中位置随画布加宽
const BAR_X := 372.5
## 草条相对按钮的 y 偏移：原版 aGrassY = mStartButton->mY - 17
const BAR_OFFSET_Y := -17.0
## dirt 相对草条的 y 偏移：原版 DrawImage(IMAGE_LOADBAR_DIRT, aGrassX, aGrassY + 18)
const DIRT_OFFSET_Y := 18.0
## 草皮贴图高度（原版 IMAGE_LOADBAR_GRASS->mHeight）
const GRASS_HEIGHT := 33.0

## logo：counter 100→60 从 -150 落到 10（EASE_IN），60→50 冲到 15 再弹回 10（BOUNCE）
const LOGO_Y_START := -150.0
const LOGO_Y_LAND := 10.0
const LOGO_Y_PEAK := 15.0
## 按钮：counter 60→10 从 650 落到 534（EASE_IN），10→0 冲到 529 再弹回 534（BOUNCE）
const BUTTON_Y_START := 650.0
const BUTTON_Y_LAND := 534.0
const BUTTON_Y_PEAK := 529.0

## 加载没完成时条最多走到 99%，避免「条满了却还没进主菜单」的错觉
const BAR_LIMIT_BEFORE_DONE := 0.99
## 冒芽触发点（原版 aTriggerPoint 的比例，乘条宽得到**像素**宽度）
const TRIGGER_RATIOS: Array[float] = [0.11, 0.32, 0.54, 0.72, 0.91]
## 最后一个触发点换成僵尸头（原版 i == 4）
const ZOMBIE_HEAD_TRIGGER := 4
## 冒芽原点：原版 aPosX = 触发点像素 + 225，aPosY = 511
## 225 是原版 800 画面里「条起点 239 − 14」，换成 16:9 基准后同样取「BAR_X − 14」
const SPROUT_ORIGIN := Vector2(BAR_X - 14.0, 511.0)

## 加载条速度模型（原版 TitleScreen::Update）：每 tick 累加 mBarVel，
## 由「EASE_IN(进度) 对应宽度 − 当前宽度」修正加速度，再夹在 [minVel, maxVel]
const BAR_VEL_INIT := 0.2
const BAR_MAX_VELOCITY := 2.0
const BAR_MIN_VELOCITY_START := 0.2
const BAR_MIN_VELOCITY_END := 0.01
const BAR_ACCEL_START := 0.0001
const BAR_ACCEL_END := 0.00001
## 进度变化超过这个阈值才更新速度（原版 aLoadingPercent > mPrev + 0.01）
const BAR_PROGRESS_STEP := 0.01
## 原版估算总加载时间的兜底值（毫秒）
const BAR_ESTIMATE_FALLBACK_MS := 3000.0

## 同时在途的线程加载请求上限
##
## 加载走 `ResourceLoader.load_threaded_request()`（后台线程），主线程只轮询状态 ——
## 角色场景那批单条就要几十毫秒，同步灌会把加载条卡成幻灯片。
## 在途上限 > 1 是为了让队列里始终有活干（个别资源类型不支持线程加载，会当场退回同步）。
const MAX_IN_FLIGHT := 4

## 各阶段耗时的存档（**机器级**：同一台机的读盘速度，与登录哪个用户无关，所以不进 `user://<用户名>/`）
const LOAD_PROFILE_PATH := "user://load_profile.ini"
const LOAD_PROFILE_SECTION := "stage_ms"
## 实测耗时与旧权重的混合比例：磁盘冷 / 热差异能有数倍，取一半压抖动（0 = 只用旧值，1 = 只用这次）
const WEIGHT_BLEND := 0.5
## 阶段还没有实测值时每条资源算多少权重（只用于比例 —— 首次启动就等价于「按条数」）
const DEFAULT_ITEM_WEIGHT := 1.0
## 模组阶段的阶段名（资源阶段用 `AssetPreloader.STAGE_*`，同一张表都写进 `load_profile.ini`）
const STAGE_MODS := "模组装载"

## 按钮文案（原版是翻译键 [LOADING] / [CLICK_TO_START]，
## 本项目没有字符串表，直接写最终显示的中文，不把键名显示给玩家）
const TEXT_LOADING := "正在加载..."
const TEXT_CLICK_TO_START := "点击开始"

const SFX_FLOWER_PATH := "res://pak/sounds/loadingbar_flower.ogg"
const SFX_ZOMBIE_PATH := "res://pak/sounds/loadingbar_zombie.ogg"
const SFX_CLICK_PATH := "res://pak/sounds/buttonclick.ogg"

## 一帧长度（原版 TitleScreen 把 mAnimRate 从 12 改成 18）
const FRAME_TIME := 1.0 / LoadBarReanimData.FRAME_RATE

@onready var _black: ColorRect = $Black
@onready var _bg: TextureRect = $Stage/Bg
@onready var _logo: TextureRect = $Stage/Logo
@onready var _load_bar: Control = $Stage/LoadBar
@onready var _dirt: TextureRect = $Stage/LoadBar/Dirt
@onready var _grass: Sprite2D = $Stage/LoadBar/Grass
@onready var _sod_roll: Sprite2D = $Stage/LoadBar/SodRollCap
@onready var _sprouts: Node2D = $Stage/Sprouts
@onready var _status: Button = $Stage/Status

var _state: E_State = E_State.WaitFirstDraw
var _finished := false
## 原版 mTitleStateCounter：100 → 0，驱动 logo 与按钮/草条的位置
var _counter := COUNTER_START
## 100Hz 定步长累加器
var _tick_accum := 0.0

## 原版 mTitleAge：启动以来的 tick 数（估算加载总时长用，不随状态清零）
var _title_age := 0
## 原版 mBarVel / mBarStartProgress / mPrevLoadingPercent / mNeedToInit
var _bar_vel := BAR_VEL_INIT
var _bar_start_progress := 0.0
var _prev_loading_percent := 0.0
var _need_to_init := true

## 预热清单与进度（`_groups` 是分阶段清单，`_paths` 是摊平后的派发队列）
var _groups: Array[Dictionary] = []
var _paths: Array[String] = []
## 已派发条数（含还在后台线程里的）
var _loaded_index := 0
## 已经派发出去、还没取回结果的路径（线程加载在途）
var _in_flight: Array[String] = []
## 模组是否已全部装完（`ModLoader.install_step()` 一次装一个）
var _mods_installed := false
## 本次要装的模组个数 / 开始装之前的已装个数（后者用来把「本次装了几个」数出来）
var _mods_total := 0
var _mods_base := 0
## 路径 → `_stages` 下标（回填阶段完成数 / 起停计时用；`collect_stages()` 已去重，一条路径只属一个阶段）
var _stage_of_path: Dictionary = {}
## 进度阶段表：`{name, kind("paths"/"cards"/"mods"), count, weight, done, started}`
var _stages: Array[Dictionary] = []
## 各阶段权重之和（`_current_progress()` 的分母）
var _total_weight := 0.0
## 本次运行的阶段耗时（毫秒）：阶段名 → ms，收尾时混进存档
var _stage_ms: Dictionary = {}
## 阶段开始的时刻（`Time.get_ticks_msec()`）：阶段名 → ticks，阶段收尾时算差值
var _stage_started_msec: Dictionary = {}
## 进入加载态的时刻（只在日志里报各段耗时）
var _load_start_msec := 0
## 原版 mLoadingThreadComplete
var _thread_complete := false

## 当前草皮可见宽度（像素）：由 `_advance_bar()` 朝实际进度对应的宽度逼近
var _cur_bar_width := 0.0
## 哪些触发点已经冒过芽（防止同一触发点重复生成）
var _triggered: Array[bool] = []


func _ready() -> void:
	_triggered.resize(TRIGGER_RATIOS.size())
	_triggered.fill(false)

	_load_bar.visible = false
	_status.visible = false
	_bg.visible = false
	_logo.visible = false
	_sod_roll.visible = false
	_black.visible = true

	_status.pressed.connect(_on_status_pressed)

	## 无头（CI / 探针）与探针跑批没有观看者：跳过 logo / 加载条动画，直接进主菜单。
	## 探针等 start_menu 的超时只有几秒，不能被这段启动动画吃掉。
	## 模组仍要装：探针可能就是要验模组改出来的行为（同步装完，没有加载条可推进）。
	if _should_skip_animation():
		ModLoader.prepare_install()
		ModLoader.install_all()
		_finish()
		return

	_groups = AssetPreloader.collect_stages()
	_paths.clear()
	for group: Dictionary in _groups:
		_paths.append_array(group["paths"] as Array[String])


## 本次启动是否需要跳过启动动画
##
## 三种场合跳过：无头跑批 / 命令行 --scenario= / 编辑器注入探针（开关文件在场）。
## 判定必须与 `DebugChannel` 注入 autopilot 的条件一致，否则探针会卡在标题画面。
func _should_skip_animation() -> bool:
	if DisplayServer.get_name() == "headless":
		return true
	for arg: String in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if arg.begins_with("--scenario="):
			return true
	return ResourceLoader.exists("res://test/inject/scenario.gd")


func _process(delta: float) -> void:
	if _finished:
		return
	match _state:
		E_State.WaitFirstDraw:
			_enter_loading()
		E_State.Loading:
			## 真实加载每帧都推进（原版的 loading thread 与 UI 帧无关）
			_thread_complete = _pump_loading()
			## counter 与进度条都按原版 100Hz 定步长推进
			_advance_ticks(delta)
			_apply_layout()
		E_State.Ready:
			## 加载完就停在这里等玩家点按钮，不再自己往下走
			pass


## 100Hz 定步长累加：把 delta 切成 tick 交给 `_tick_update()`
func _advance_ticks(delta: float) -> void:
	_tick_accum += delta
	while _tick_accum >= TICK:
		_tick_accum -= TICK
		_tick_update()


func _unhandled_input(event: InputEvent) -> void:
	if _finished or not event.is_pressed():
		return
	if not (event is InputEventMouseButton or event is InputEventKey):
		return
	if _state == E_State.Ready:
		get_viewport().set_input_as_handled()
		Log.info("标题画面：任意点击 / 按键进入主菜单（%s）" % event.get_class())
		_finish()


#region 状态迁移
func _enter_loading() -> void:
	_state = E_State.Loading
	_black.visible = false
	_bg.visible = true
	_logo.visible = true
	_load_bar.visible = true
	_status.visible = true
	## 加载中按钮不可点（原版 mStartButton->mDisabled = true）
	_status.disabled = true
	_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status.text = TEXT_LOADING

	_counter = COUNTER_START
	_thread_complete = false
	_in_flight.clear()
	_loaded_index = 0
	_mods_installed = false
	## 待装模组的队列现在就排好：进度条的权重表要含它们，否则资源一读完进度就报 1.0；
	## 建实例 / 补依赖这点耗时也正好落在 logo 与草条滑入的那一秒里（原版这段时间也只跑后台线程）
	_mods_base = _installed_mod_count()
	_mods_total = ModLoader.prepare_install()
	_build_stages()
	_load_start_msec = Time.get_ticks_msec()
	_cur_bar_width = 0.0
	_bar_vel = BAR_VEL_INIT
	_bar_start_progress = 0.0
	_prev_loading_percent = 0.0
	_need_to_init = true
	_dirt.position = Vector2(0.0, DIRT_OFFSET_Y)
	_apply_layout()


## 原版 mStartButton->Resize(mStartButton->mX, aButtonY, ...) + aGrassY = mY - 17
func _set_button_y(button_y: float) -> void:
	_status.position = Vector2(BAR_X, button_y)
	_load_bar.position = Vector2(BAR_X, button_y + BAR_OFFSET_Y)


func _enter_ready() -> void:
	if _state == E_State.Ready:
		return
	_state = E_State.Ready
	## 条走满：换文案 + 放开按钮（原版 mStartButton->mLabel = [CLICK_TO_START] / SetDisabled(false)）
	_status.text = TEXT_CLICK_TO_START
	_status.disabled = false
	_status.mouse_filter = Control.MOUSE_FILTER_STOP
	Log.info("标题画面：资源加载完成（%d 条，%.2f s，缓存 %d 条），等待玩家点击开始"
		% [_paths.size(), _elapsed_sec(), AssetRegistry.get_cached_count()])
	CoreEvents.emit(CoreEvents.CORE_TITLE_SCREEN_READY, {
		"resource_count": _paths.size(),
		"cached_count": AssetRegistry.get_cached_count(),
	})
	_log_stage_timing()
	_save_stage_ms()


## 点「点击开始」：播按钮音效后进主菜单（原版 ButtonDepress → LoadingCompleted）
func _on_status_pressed() -> void:
	if _state != E_State.Ready or _finished:
		return
	_play_sfx(SFX_CLICK_PATH)
	Log.info("标题画面：点击「点击开始」按钮，进入主菜单")
	_finish()


## 进入主菜单（只做一次）
func _finish() -> void:
	if _finished:
		return
	_finished = true
	set_process(false)
	Log.info("标题画面：加载完成（预热 %d/%d 条资源，缓存 %d 条），进入主菜单"
		% [_loaded_index, _paths.size(), AssetRegistry.get_cached_count()])
	GlobalUtils.change_scene(START_MENU_PATH)
#endregion


#region 100Hz 步进 + 进度条
## 每次 tick：age +1、counter 递减；counter 归零后才开始推进加载条
## （原版 Update 里 `if (mTitleStateCounter > 0) return;`，滑入期间条宽保持 0）
func _tick_update() -> void:
	_title_age += 1
	if _counter > 0:
		_counter -= 1
	if _state != E_State.Loading or _counter > 0:
		return
	_advance_bar()


## 加载条推进：逐行对应原版 `TitleScreen::Update()` 后半段
##
## 原版进度来自 loading thread，这里来自 `_current_progress()`（读完的资源条数 / 模组）。
## 视觉上不复用「进度 × 总宽」：mBarVel 每 tick 累加，目标宽度按 EASE_IN(loadingPercent) 取，
## 用宽度差的平方做加速度修正，再夹在 [minVelocity, maxVelocity]，所以条会先冲后缓、不会瞬移。
func _advance_bar() -> void:
	var progress := _current_progress()

	## 原版 mNeedToInit：记下起点的真实进度（最多 0.9），并按估算剩余时间给初速度
	if _need_to_init:
		_need_to_init = false
		_bar_start_progress = minf(progress, 0.9)
		var estimated := BAR_ESTIMATE_FALLBACK_MS
		if progress > 0.000001:
			estimated = float(_title_age) / progress
		var load_time := clampf(estimated * (1.0 - progress), 100.0, BAR_ESTIMATE_FALLBACK_MS)
		_bar_vel = TOTAL_BAR_WIDTH / load_time

	var loading_percent := 1.0
	if _bar_start_progress < 1.0:
		loading_percent = (progress - _bar_start_progress) / (1.0 - _bar_start_progress)
	loading_percent = clampf(loading_percent, 0.0, 1.0)

	var prev_width := _cur_bar_width
	_cur_bar_width += _bar_vel
	if not _thread_complete:
		_cur_bar_width = minf(_cur_bar_width, TOTAL_BAR_WIDTH * BAR_LIMIT_BEFORE_DONE)
	elif _cur_bar_width > TOTAL_BAR_WIDTH:
		_cur_bar_width = TOTAL_BAR_WIDTH

	if loading_percent > _prev_loading_percent + BAR_PROGRESS_STEP or _thread_complete:
		var bar_width := TOTAL_BAR_WIDTH * loading_percent * loading_percent
		var diff := bar_width - _cur_bar_width
		var accel := lerpf(BAR_ACCEL_START, BAR_ACCEL_END, loading_percent)
		if _thread_complete:
			accel = BAR_ACCEL_START
		_bar_vel += diff * absf(diff) * accel
		var min_velocity := lerpf(BAR_MIN_VELOCITY_START, BAR_MIN_VELOCITY_END, loading_percent)
		_bar_vel = clampf(_bar_vel, min_velocity, BAR_MAX_VELOCITY)
		_prev_loading_percent = loading_percent

	_fire_triggers(prev_width)

	if _thread_complete and _cur_bar_width >= TOTAL_BAR_WIDTH - 0.01:
		_cur_bar_width = TOTAL_BAR_WIDTH
		_enter_ready()


## 原版 Draw() 里每帧算的 logo y / 按钮 y（都按 100Hz 的 counter 取值）
func _apply_layout() -> void:
	if _state == E_State.WaitFirstDraw:
		return

	var logo_y: float
	if _counter > 60:
		logo_y = _animate_curve(100.0, 60.0, float(_counter),
			LOGO_Y_START, LOGO_Y_LAND, E_Curve.EaseIn)
	else:
		logo_y = _animate_curve(60.0, 50.0, float(_counter),
			LOGO_Y_LAND, LOGO_Y_PEAK, E_Curve.Bounce)
	_logo.position.y = roundf(logo_y)

	var button_y: float
	if _counter > 10:
		button_y = _animate_curve(60.0, 10.0, float(_counter),
			BUTTON_Y_START, BUTTON_Y_LAND, E_Curve.EaseIn)
	else:
		button_y = _animate_curve(10.0, 0.0, float(_counter),
			BUTTON_Y_LAND, BUTTON_Y_PEAK, E_Curve.Bounce)
	_set_button_y(roundf(button_y))

	## 条的视觉只跟 mCurBarWidth 走，滑入阶段（counter > 0）原版也在画草皮卷
	_apply_bar_visual()


## 原版 `PvzpAnimateCurve`：时间轴上取曲线值，两端夹住
## （注意 BOUNCE 在 t >= 1 时原版返回的是**起点**，所以按钮最终停在 534 而不是 529）
func _animate_curve(t_start: float, t_end: float, t_age: float,
		p_start: float, p_end: float, curve: E_Curve) -> float:
	var t := (t_age - t_start) / (t_end - t_start)
	if t <= 0.0:
		return p_start
	if t >= 1.0:
		return p_start if curve == E_Curve.Bounce else p_end
	var warped := t * t if curve == E_Curve.EaseIn else 1.0 - absf(2.0 * t - 1.0)
	return (p_end - p_start) * warped + p_start
#endregion


#region 加载与进度条
## 把清单灌进 AssetRegistry；返回是否已全部加载完
##
## 走 `ResourceLoader.load_threaded_request()`（后台线程），主线程每帧只做两件事：
## 收已完成的结果（塞进 `AssetRegistry` 缓存）、把队列补到 `MAX_IN_FLIGHT`。
## 这样加载条与 logo 动画不会因为一条大场景读完而卡一下。
## 个别资源类型不支持线程加载（返回非 OK / 状态是 FAILED）时，当场退回同步读那一条，
## 最终结果与以前的逐条同步 `warm_up()` 完全一致。
func _pump_loading() -> bool:
	## 1. 收取已完成的
	var still: Array[String] = []
	for path: String in _in_flight:
		var status := ResourceLoader.load_threaded_get_status(path)
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			still.append(path)
		elif status == ResourceLoader.THREAD_LOAD_LOADED:
			AssetRegistry.cache_resource(path, ResourceLoader.load_threaded_get(path))
			_on_path_completed(path)
		else:
			## 失败 / 资源无效：退回同步读（取不到时 AssetRegistry 自己会 Log.error）
			AssetRegistry.get_resource(path)
			_on_path_completed(path)
	_in_flight = still
	## 2. 补派发，直到在途数到上限或清单派完
	while _in_flight.size() < MAX_IN_FLIGHT and _loaded_index < _paths.size():
		var path := _paths[_loaded_index]
		_loaded_index += 1
		_on_path_dispatched(path)
		if ResourceLoader.load_threaded_request(path) == OK:
			_in_flight.append(path)
		else:
			AssetRegistry.get_resource(path)
			_on_path_completed(path)
	if not _in_flight.is_empty() or _loaded_index < _paths.size():
		return false
	## 3. 资源清单灌完再跑模组的全局 install()：**一帧装一个**，
	## 装好一个段内比例就往前走一截
	if not _mods_installed:
		## 只有真要装模组才计时（待装 0 个时这一段不存在，别往存档里写一条假的 0）
		if _mods_total > 0 and not _stage_started_msec.has(STAGE_MODS):
			_stage_started_msec[STAGE_MODS] = Time.get_ticks_msec()
		_mods_installed = ModLoader.install_step()
		if _mods_installed:
			_finish_stage(STAGE_MODS)
	return _mods_installed


## 从进入加载态到现在的秒数（只在日志里报各段耗时）
func _elapsed_sec() -> float:
	return float(Time.get_ticks_msec() - _load_start_msec) / 1000.0


## 当前总体进度 = Σ(阶段权重 × 段内完成比例) / 权重总和
##
## ★ 段内比例用**读完**的条数（`_on_path_completed()` 回填）而不是已派发条数：派发是抢在后台线程
##   前面跑的，按它算会在最后几条大资源还在读时就把进度报成 1.0，条提前贴满。
func _current_progress() -> float:
	if _total_weight <= 0.0:
		return 1.0
	var done := 0.0
	for stage: Dictionary in _stages:
		var count := int(stage["count"])
		if count <= 0:
			continue
		var finished := mini(_stage_done(stage), count)
		done += float(stage["weight"]) * float(finished) / float(count)
	return clampf(done / _total_weight, 0.0, 1.0)


## 某一阶段已完成的条目数（资源阶段由 `_on_path_completed()` 回填，另两段现算）
func _stage_done(stage: Dictionary) -> int:
	match String(stage["kind"]):
		"mods":
			## 收尾了就直接算满：某个模组 `install()` 失败时 `installed_mods` 不会 +1，
			## 按计数算会让条永远差一点、`_enter_ready()` 永远等不到
			if _mods_installed:
				return int(stage["count"])
			return _installed_mod_count() - _mods_base
	return int(stage["done"])


#region 阶段计时与加权
## 组进度阶段表：`AssetPreloader.collect_stages()` 的资源阶段 + 模组装载
##
## 权重取**上次启动实测的该段耗时**（`user://load_profile.ini`）；没有实测值时按「已实测阶段的
## 平均每条耗时」折算 —— 一个实测都没有就退化成「每条 1 权重」，即表现与旧版「按条数」一致。
func _build_stages() -> void:
	_stages.clear()
	_stage_of_path.clear()
	_stage_ms.clear()
	_stage_started_msec.clear()
	var saved := _load_stage_ms()
	## 反推「每条资源大约多少毫秒」：给没有实测值的阶段（新加的路径组 / 新开的模组）兜一个量纲一致的值
	var known_ms := 0.0
	var known_items := 0
	for group: Dictionary in _groups:
		var group_name: String = group["name"]
		if saved.has(group_name):
			known_ms += float(saved[group_name])
			known_items += (group["paths"] as Array[String]).size()
	if saved.has(STAGE_MODS) and _mods_total > 0:
		known_ms += float(saved[STAGE_MODS])
		known_items += _mods_total
	var ms_per_item := known_ms / float(known_items) if known_items > 0 else DEFAULT_ITEM_WEIGHT
	for group: Dictionary in _groups:
		var group_name: String = group["name"]
		var group_paths: Array[String] = group["paths"]
		var index := _stages.size()
		_stages.append({
			"name": group_name,
			"kind": "paths",
			"count": group_paths.size(),
			"weight": _stage_weight(saved, group_name, group_paths.size(), ms_per_item),
			"done": 0,
			"started": false,
		})
		for path: String in group_paths:
			_stage_of_path[path] = index
	if _mods_total > 0:
		_stages.append({
			"name": STAGE_MODS,
			"kind": "mods",
			"count": _mods_total,
			"weight": _stage_weight(saved, STAGE_MODS, _mods_total, ms_per_item),
			"done": 0,
			"started": false,
		})
	_total_weight = 0.0
	for stage: Dictionary in _stages:
		_total_weight += float(stage["weight"])


## 一个阶段的权重（毫秒）：有实测用实测，没有就按条数折算；下限 1 毫秒，避免分母为 0
func _stage_weight(saved: Dictionary, stage_name: String, count: int, ms_per_item: float) -> float:
	var weight := float(count) * ms_per_item
	if saved.has(stage_name):
		weight = float(saved[stage_name])
	return maxf(weight, 1.0)


## 一条资源派发出去：它所在阶段的计时从这一条开始算
func _on_path_dispatched(path: String) -> void:
	var index: int = _stage_of_path.get(path, -1)
	if index < 0:
		return
	var stage: Dictionary = _stages[index]
	if stage["started"]:
		return
	stage["started"] = true
	_stage_started_msec[String(stage["name"])] = Time.get_ticks_msec()


## 一条资源读完（线程取回或退回同步读）：段内计数 +1；该段最后一条读完就记这一段的耗时
func _on_path_completed(path: String) -> void:
	var index: int = _stage_of_path.get(path, -1)
	if index < 0:
		return
	var stage: Dictionary = _stages[index]
	stage["done"] = int(stage["done"]) + 1
	if int(stage["done"]) >= int(stage["count"]):
		_finish_stage(String(stage["name"]))


## 记一段的耗时并打一行日志（同一段只记一次：开始时刻取走就不再重复）
func _finish_stage(stage_name: String) -> void:
	if not _stage_started_msec.has(stage_name):
		return
	var ms := float(Time.get_ticks_msec() - int(_stage_started_msec[stage_name]))
	_stage_started_msec.erase(stage_name)
	_stage_ms[stage_name] = ms
	Log.info("标题画面：阶段「%s」完成（%.2f s）" % [stage_name, ms / 1000.0])


## 读上次启动实测的各阶段耗时（毫秒）：机器级存档，没有 / 读失败就返回空表
func _load_stage_ms() -> Dictionary:
	var result: Dictionary = {}
	var config := ConfigFile.new()
	if config.load(LOAD_PROFILE_PATH) != OK:
		return result
	if not config.has_section(LOAD_PROFILE_SECTION):
		return result
	for stage_key: Variant in config.get_section_keys(LOAD_PROFILE_SECTION):
		result[String(stage_key)] = config.get_value(LOAD_PROFILE_SECTION, stage_key)
	return result


## 把本次实测混进存档（旧值与本次各半）：下次启动的加载条就按这次的耗时加权
func _save_stage_ms() -> void:
	if _stage_ms.is_empty():
		return
	var config := ConfigFile.new()
	config.load(LOAD_PROFILE_PATH)
	for stage_key: Variant in _stage_ms:
		var key := String(stage_key)
		var measured := float(_stage_ms[stage_key])
		var weight := measured
		if config.has_section_key(LOAD_PROFILE_SECTION, key):
			weight = lerpf(float(config.get_value(LOAD_PROFILE_SECTION, key)), measured, WEIGHT_BLEND)
		config.set_value(LOAD_PROFILE_SECTION, key, weight)
	var err := config.save(LOAD_PROFILE_PATH)
	if err != OK:
		Log.error("标题画面：阶段耗时存档写不进去（%s，err=%d），下次启动仍按旧权重"
			% [LOAD_PROFILE_PATH, err])


## 各阶段耗时汇总成一行（挑「哪一段最贵」时看这条）
func _log_stage_timing() -> void:
	if _stage_ms.is_empty():
		return
	var parts := PackedStringArray()
	var total := 0.0
	for stage_key: Variant in _stage_ms:
		var ms := float(_stage_ms[stage_key])
		total += ms
		parts.append("%s %.2fs" % [String(stage_key), ms / 1000.0])
	Log.info("标题画面：各阶段耗时 %s（阶段合计 %.2f s / 全程 %.2f s）"
		% [" / ".join(parts), total / 1000.0, _elapsed_sec()])
#endregion


## 已经装好的模组个数（`installed_mods` 里值为 true 的条数）
##
## 不能用 `installed_mods.size()`：运行期关掉的模组会留一个 `false` 在那张表里。
func _installed_mod_count() -> int:
	var count := 0
	for value: Variant in ModLoader.installed_mods.values():
		if value:
			count += 1
	return count


## 条的外观：grass 裁剪宽度 + 前端滚动的草皮卷（原版 Draw 里那段）
func _apply_bar_visual() -> void:
	if _cur_bar_width >= TOTAL_BAR_WIDTH:
		## 原版满了之后走另一个分支：整张 grass 不裁剪地画在 aGrassX（左上角对齐）
		_grass.visible = true
		_grass.position = Vector2.ZERO
		_grass.region_rect = Rect2(0.0, 0.0, TOTAL_BAR_WIDTH, GRASS_HEIGHT)
		_sod_roll.visible = false
		return

	## 原版 ClipRect(240, aGrassY, mCurBarWidth, ...)：grass 从 239 开始画，
	## 但可见区域从 240 起 —— 也就是最左 1px 永远被裁掉。
	## 这里用 region 裁纹理达到同样效果（region 起点 1 = 屏幕 240）
	_grass.visible = _cur_bar_width > 0.0
	_grass.position = Vector2(1.0, 0.0)
	_grass.region_rect = Rect2(1.0, 0.0, maxf(_cur_bar_width, 0.0), GRASS_HEIGHT)

	## 草皮卷：原版 PvzpScaleRotateTransformMatrix 的平移量是**图片中心**（Sprite2D 默认 centered）
	var roll_len := _cur_bar_width * 0.94
	var roll_scale := lerpf(1.0, 0.5, clampf(_cur_bar_width / TOTAL_BAR_WIDTH, 0.0, 1.0))
	_sod_roll.visible = true
	_sod_roll.position = Vector2(11.0 + roll_len, -3.0 - 35.0 * roll_scale + 35.0)
	## 原版 aRotation = -rollLen / 180 * 2π 传给 PvzpScaleRotateTransformMatrix；
	## 那个矩阵在屏幕坐标里等价于「按 -rad 旋转」，所以 Godot 的 rotation 要取 +rollLen/180*2π
	_sod_roll.rotation = roll_len / 180.0 * TAU
	_sod_roll.scale = Vector2(roll_scale, roll_scale)


## 条跨过触发点时冒芽（原版 Update 末尾那段循环）
func _fire_triggers(prev_width: float) -> void:
	for i in TRIGGER_RATIOS.size():
		if _triggered[i]:
			continue
		var trigger_width := TOTAL_BAR_WIDTH * TRIGGER_RATIOS[i]
		if prev_width < trigger_width and _cur_bar_width >= trigger_width:
			_triggered[i] = true
			_spawn_trigger(i, trigger_width)
#endregion


#region 冒芽 / 僵尸头
## 原版 AddReanimation 那一整段：定位、翻转、缩放、音效
func _spawn_trigger(index: int, trigger_width: float) -> void:
	var pos := Vector2(trigger_width + SPROUT_ORIGIN.x, SPROUT_ORIGIN.y)
	if index == ZOMBIE_HEAD_TRIGGER:
		## 原版：僵尸头位置比芽再左移 20px，并且这一处叠两声
		_spawn_reanim(pos + Vector2(-20.0, 0.0), LoadBarReanimData.ZOMBIE_TRACKS, false, Vector2.ONE)
		_play_sfx(SFX_FLOWER_PATH)
		_play_sfx(SFX_ZOMBIE_PATH)
		return
	## i == 1 / 3 水平翻转；i == 2 上移 5px 并放大 1.1x1.3（原版 OverrideScale）
	var flip := index == 1 or index == 3
	var extra_scale := Vector2.ONE
	if index == 2:
		pos.y -= 5.0
		extra_scale = Vector2(1.1, 1.3)
	_spawn_reanim(pos, LoadBarReanimData.SPROUT_TRACKS, flip, extra_scale)
	_play_sfx(SFX_FLOWER_PATH)


## 起一段 reanim：轨道数组顺序 = 原版 track 顺序 = 绘制顺序
func _spawn_reanim(pos: Vector2, tracks: Array, flip: bool, extra_scale: Vector2) -> void:
	var root := Node2D.new()
	root.position = pos
	root.scale = Vector2(-1.0 if flip else 1.0, 1.0) * extra_scale
	_sprouts.add_child(root)
	for track: Dictionary in tracks:
		var texture := AssetRegistry.get_texture(String(track["image"]))
		if texture == null:
			continue
		var sprite := Sprite2D.new()
		sprite.texture = texture
		## 原版 reanim 子图的 (x,y) 是**左上角**（见文件头 pivot 说明）
		sprite.centered = false
		sprite.visible = false
		root.add_child(sprite)
		_play_track(sprite, track["frames"] as Array)


## 播一条 track：缺省字段沿用上一帧（原版 ReanimationFillInMissingData）
##
## 时间轴 = 每个关键帧的**绝对帧号 × FRAME_TIME**。原版第一帧之前该 track 的 `<f>` 是 -1
## （不画），所以第一段关键帧到点才「显形并直接贴到位姿」，不能从 (0,0)/1 倍尺寸插值过去
## —— 否则小芽会先从原点长一遍，看起来就是「花和芽的位置略偏」。
##
## 位姿换算：原版 `MatrixFromTransform` 用 `<kx>`/`<ky>` 两个角，`kx == ky` 时是纯旋转，
## 不等时是斜切（差 180° 就是镜像）。Godot 对应 `rotation = kx`、`skew = ky - kx`
## （与 `animation/` 里 R2Ga 转换出来的 `.tres` 用的是同一套字段）。
func _play_track(sprite: Sprite2D, frames: Array) -> void:
	var timeline: Array[Dictionary] = []
	var cur_pos := Vector2.ZERO
	var cur_kx := 0.0
	var cur_ky := 0.0
	var cur_scale := Vector2.ONE
	var prev_frame := 0
	for key: Dictionary in frames:
		var frame_no: int = key.get("f", prev_frame)
		if key.has("x"):
			cur_pos.x = float(key["x"])
		if key.has("y"):
			cur_pos.y = float(key["y"])
		if key.has("rot"):
			cur_kx = float(key["rot"])
		if key.has("rot2"):
			cur_ky = float(key["rot2"])
		if key.has("sx"):
			cur_scale.x = float(key["sx"])
		if key.has("sy"):
			cur_scale.y = float(key["sy"])
		timeline.append({
			"t": float(frame_no) * FRAME_TIME,
			"pos": cur_pos,
			"rot": deg_to_rad(cur_kx),
			"skew": deg_to_rad(cur_ky - cur_kx),
			"scale": cur_scale,
		})
		prev_frame = frame_no

	if timeline.is_empty():
		return

	## 一条 tween 串到底：等到首帧 → 贴位姿并显形 → 逐段插值
	var tween := create_tween()
	var first: Dictionary = timeline[0]
	if float(first["t"]) > 0.0:
		tween.tween_interval(float(first["t"]))
	tween.tween_callback(func() -> void:
		_apply_pose(sprite, first)
		sprite.visible = true)

	## 原版在两帧之间线性插值，注意中间帧缺省时沿用上一帧（timeline 已按此展开）
	for i in range(1, timeline.size()):
		var from: Dictionary = timeline[i - 1]
		var to: Dictionary = timeline[i]
		var wait := float(to["t"]) - float(from["t"])
		if wait <= 0.0:
			tween.tween_callback(func() -> void: _apply_pose(sprite, to))
			continue
		var from_pos: Vector2 = from["pos"]
		var to_pos: Vector2 = to["pos"]
		var from_rot: float = from["rot"]
		var to_rot: float = to["rot"]
		var from_skew: float = from["skew"]
		var to_skew: float = to["skew"]
		var from_scale: Vector2 = from["scale"]
		var to_scale: Vector2 = to["scale"]
		tween.tween_method(func(t: float) -> void:
			sprite.position = from_pos.lerp(to_pos, t)
			sprite.rotation = lerpf(from_rot, to_rot, t)
			sprite.skew = lerpf(from_skew, to_skew, t)
			sprite.scale = from_scale.lerp(to_scale, t)
		, 0.0, 1.0, wait)


func _apply_pose(sprite: Sprite2D, pose: Dictionary) -> void:
	sprite.position = pose["pos"]
	sprite.rotation = pose["rot"]
	sprite.skew = pose["skew"]
	sprite.scale = pose["scale"]


func _play_sfx(path: String) -> void:
	var stream := AssetRegistry.get_audio(path)
	if stream == null:
		return
	SoundManager.play_sfx_with_pool(stream)
#endregion
