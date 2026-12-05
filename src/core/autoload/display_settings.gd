extends Node
class_name DisplaySettingsClass
## 画面比例（autoload: DisplaySettings）
##
## 为什么单独一个 autoload：`project.godot` 里只能写死一套拉伸参数（现在是
## `canvas_items` + `keep_height` + 1066x600），运行期要让视口换成 4:3 只能从代码动
## `Window.content_scale_size` / `content_scale_aspect`。放在这里，启动时先按存档设好，
## 设置面板只负责展示与转交（和 `KeyBindings` / `SoundManager` 的分工一致）。
##
## 口径：
##   · 视口高度恒为 600 —— 全项目坐标按 1066x600 写死（`title_screen` / `start_menu` 的
##     `Stage` 就是固定 1066x600 的居中画布），所以「屏幕比例」只等于「改视口宽度」；
##   · 可选范围 4:3 ~ 16:9：4:3 = 800x600（对齐原版），16:9 = 1066x600（项目基准）；
##   · **尽量不留黑边**：窗口化时先把窗口本身改成所选比例（`_fit_window_to_ratio()`），
##     改得动就 `EXPAND` 铺满（无黑边）；改不动（编辑器内嵌运行时窗口归编辑器管）才退回
##     `KEEP` 补边，好让比例至少看得见 —— 三分支见 `apply()`；
##   · 全屏 / 最大化时窗口不能改，靠 `EXPAND` 铺满屏幕 —— 视口取屏幕比例，固定 1066 宽的
##     `Stage` 由它自己的逻辑左右对称裁掉或留出背景（这是改比例之前就有的行为）。
##
## 存档：`user://settings.cfg` 的 `[display]` 段（与 `[audio]` / `[keybindings]` 同一个文件）。

## 屏幕比例被改动后发出（参数是新下标）
signal ratio_changed(index: int)

const SAVE_PATH := "user://settings.cfg"
const SECTION := "display"
## 存档里存的键（存宽度而不是下标：以后往中间插预设，老档也不会错位）
const KEY_WIDTH := "width"

## 视口基准高度（原版 `mApp->mHeight`，全项目坐标都按它算）
const BASE_HEIGHT := 600
## 改窗口时的高度下限 / 屏幕可用区四周留的余量（任务栏 + 标题栏）
const MIN_WINDOW_HEIGHT := 360
const SCREEN_MARGIN := 80

## 可选项文案与视口宽度，一一对应、从小到大（4:3 → 16:9）
##
## 用平铺的数组而不是字典列表：下拉框只要文案，排序 / 取宽各取一条，省得解包。
const RATIO_LABELS := ["4:3", "3:2", "16:10", "16:9"]
const RATIO_WIDTHS := [800, 900, 960, 1066]
## 默认项：16:9（1066x600），与 `project.godot` 的基准一致 —— 首次启动画面不变
const DEFAULT_INDEX := 3

var _index := DEFAULT_INDEX


func _ready() -> void:
	_index = _resolve_index(_read_saved_width())
	apply()
	Log.info("画面：屏幕比例 %s，视口 %d × %d" % [get_ratio_label(),
		int(RATIO_WIDTHS[_index]), BASE_HEIGHT])


#region 读取
## 可选比例的下拉文案，如「4:3（800 × 600）」
func get_options() -> PackedStringArray:
	var options := PackedStringArray()
	for i in RATIO_WIDTHS.size():
		options.append("%s（%d × %d）" % [RATIO_LABELS[i], int(RATIO_WIDTHS[i]), BASE_HEIGHT])
	return options


## 当前选中项下标（名字不能叫 `get_index()`：`Node` 自带同签名方法）
func get_ratio_index() -> int:
	return _index


## 当前比例文案，如「16:9」
func get_ratio_label() -> String:
	return String(RATIO_LABELS[_index])


## 当前视口尺寸（也就是游戏画面实际占的区域，不含黑边）
func get_viewport_size() -> Vector2i:
	return Vector2i(int(RATIO_WIDTHS[_index]), BASE_HEIGHT)
#endregion


#region 修改
## 选中第 [param index] 个比例：立即生效并落盘；越界自动夹回合法范围
func set_ratio_index(index: int) -> void:
	var clamped := clampi(index, 0, RATIO_WIDTHS.size() - 1)
	if clamped == _index:
		return
	_index = clamped
	apply()
	_save()
	ratio_changed.emit(_index)
	CoreEvents.emit(CoreEvents.SETTINGS_RATIO_CHANGED, {
		"index": _index,
		"label": get_ratio_label(),
		"width": int(RATIO_WIDTHS[_index]),
	})
	Log.info("画面：屏幕比例改为 %s，视口 %d × %d" % [get_ratio_label(),
		int(RATIO_WIDTHS[_index]), BASE_HEIGHT])


## 恢复默认（16:9）；已经是默认也再 `apply()` 一次（把窗口改回 16:9）
func reset_ratio() -> void:
	set_ratio_index(DEFAULT_INDEX)
	apply()


## 把当前比例写给引擎：视口尺寸 + 窗口尺寸 + 拉伸方式
##
## 分三种情况：
##   1. 窗口化且窗口尺寸改得动 → 窗口跟着比例变，`EXPAND` 铺满，**不留黑边**；
##   2. 窗口化但改不动（编辑器内嵌运行时窗口归编辑器管）→ `KEEP` 补边，至少让比例看得见；
##   3. 全屏 / 最大化 → 窗口不能改，`EXPAND` 铺满屏幕（不留黑边）。
##
## `content_scale_mode` 一起写：`project.godot` 若被改成别的模式，这里仍能生效。
func apply() -> void:
	var window := get_window()
	if window == null:
		return
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	window.content_scale_size = get_viewport_size()
	var resized := _fit_window_to_ratio()
	var locked := window.mode == Window.MODE_WINDOWED and not resized
	window.content_scale_aspect = (Window.CONTENT_SCALE_ASPECT_KEEP if locked
		else Window.CONTENT_SCALE_ASPECT_EXPAND)


## 窗口化时把窗口本身改成所选比例（视口就正好等于比例尺寸，画面铺满、没有黑边）
##
## 返回窗口现在是否已经是目标比例：全屏 / 最大化 / 拿不到屏幕可用区（headless）/
## 编辑器内嵌（赋值被忽略）都返回 false，由 `apply()` 决定是补边还是铺满。
func _fit_window_to_ratio() -> bool:
	var window := get_window()
	if window == null or window.mode != Window.MODE_WINDOWED:
		return false
	var usable := DisplayServer.screen_get_usable_rect(window.current_screen)
	if usable.size.x <= 0 or usable.size.y <= 0:
		return false
	var target := get_viewport_size()
	## 沿用当前窗口高度（默认 600 → 4:3 就是 800x600），再夹进屏幕可用区
	var max_height := maxi(usable.size.y - SCREEN_MARGIN, MIN_WINDOW_HEIGHT)
	var height := clampi(window.size.y, MIN_WINDOW_HEIGHT, max_height)
	var width := roundi(float(height) * float(target.x) / float(target.y))
	if width > usable.size.x:
		width = usable.size.x
		height = roundi(float(width) * float(target.y) / float(target.x))
	var size := Vector2i(width, height)
	if window.size != size:
		window.size = size
	## 编辑器内嵌运行时窗口尺寸由编辑器接管，赋值会被忽略 —— 读回来对不上就是改不动
	return window.size == size
#endregion


#region 存档
func _save() -> void:
	var cfg := ConfigFile.new()
	## 先读回原有内容（同文件里还有 `[keybindings]` / `[audio]` 段）
	cfg.load(SAVE_PATH)
	cfg.set_value(SECTION, KEY_WIDTH, int(RATIO_WIDTHS[_index]))
	var err := cfg.save(SAVE_PATH)
	if err != OK:
		Log.warn("画面：写入 %s 失败(%d)" % [SAVE_PATH, err])


## 读存档里的宽度；没有 / 非法值返回 -1
func _read_saved_width() -> int:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return -1
	if not cfg.has_section_key(SECTION, KEY_WIDTH):
		return -1
	var width := int(cfg.get_value(SECTION, KEY_WIDTH))
	return width if width > 0 else -1


## 宽度 → 下标：精确命中就用它，否则取最近的一项（存档被改坏 / 预设变过都能落地）
func _resolve_index(width: int) -> int:
	if width <= 0:
		return DEFAULT_INDEX
	var best := DEFAULT_INDEX
	var best_distance := -1
	for i in RATIO_WIDTHS.size():
		var distance := absi(int(RATIO_WIDTHS[i]) - width)
		if best_distance < 0 or distance < best_distance:
			best_distance = distance
			best = i
	return best
#endregion
