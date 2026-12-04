extends ModBase
## 设置示例模组：往设置面板挂一个「设置示例」页
##
## 演示 `SettingsPage` 的四类设置项各一个：
##   · `add_toggle()` —— 开关（bool）
##   · `add_slider()` —— 滑条（float）
##   · `add_option()` —— 下拉（int 下标，对应候选数组第几项）
##   · `add_text()`   —— 文本（String）
##
## **不实现具体功能**：改动只写进模组私有的 `data` 并记一行日志 —— 不影响游戏行为、
## 也不落盘（每次启动回到默认值）。复制这个目录改 id / name 就是一个新模组；
## 要真的起作用，把各回调里的赋值换成业务逻辑，要跨启动保留就自己存 `user://`。
##
## 页签走 `SettingsPanel.register_page(key, 标题, builder)`：`builder` 收到 `SettingsPage`，
## 用它的 `add_*` 拼内容；`on_unload()` 用同一个 key 摘掉（`ModLoader.unload_all()` 时会调）。

## 页签 key：带模组命名空间，面板按它去重
const PAGE_KEY := &"example_settings:settings"
const TAB_TITLE := "设置示例"

## 各类设置的默认值（本示例不落盘，每次启动回到这里）
const DEFAULT_ENABLED := true
const DEFAULT_SPEED := 1.0
const SPEED_MIN := 0.5
const SPEED_MAX := 3.0
const SPEED_STEP := 0.1
const DEFAULT_OPTION := 0
const DEFAULT_TEXT := "示例文本"
## 下拉候选：下标即存的值，文案随便改
const OPTIONS := ["选项一", "选项二", "选项三"]


func on_load() -> void:
	_reset_values()
	if not SettingsPanel.register_page(PAGE_KEY, TAB_TITLE, _build_page):
		Log.warn("[%s] 设置页「%s」注册失败" % [id, TAB_TITLE])


func on_unload() -> void:
	SettingsPanel.unregister_page(PAGE_KEY)


## 默认值进 `data`：模组私有数据区，别的模组不该读写
func _reset_values() -> void:
	data["enabled"] = DEFAULT_ENABLED
	data["speed"] = DEFAULT_SPEED
	data["option"] = DEFAULT_OPTION
	data["text"] = DEFAULT_TEXT


## 面板调用它拼页内容（此时 `SettingsPanel` 已就绪，模组在标题画面的安装阶段装）
func _build_page(page: SettingsPage) -> void:
	page.add_hint("示例页：每类设置项各一个。改动只存进模组私有 data 并记日志，"
		+ "不影响游戏，也不落盘；复制本模组后把回调里的赋值换成真逻辑即可。")
	page.add_toggle("开关（bool）", bool(data.get("enabled", DEFAULT_ENABLED)), _on_toggle_changed)
	page.add_slider("滑条（float）", SPEED_MIN, SPEED_MAX, SPEED_STEP,
		float(data.get("speed", DEFAULT_SPEED)), _on_slider_changed)
	page.add_option("下拉（枚举下标）", PackedStringArray(OPTIONS),
		int(data.get("option", DEFAULT_OPTION)), _on_option_changed)
	page.add_text("文本（String）", String(data.get("text", DEFAULT_TEXT)), "输入后回车确认",
		_on_text_changed, _on_text_submitted)


func _on_toggle_changed(value: bool) -> void:
	data["enabled"] = value
	Log.info("[%s] 开关 = %s" % [id, value])


func _on_slider_changed(value: float) -> void:
	data["speed"] = value
	Log.info("[%s] 滑条 = %.1f" % [id, value])


func _on_option_changed(index: int) -> void:
	data["option"] = index
	Log.info("[%s] 下拉 = 第 %d 项（%s）" % [id, index, String(OPTIONS[index])])


## 逐字回调：只收值，不记日志（否则打一个词就刷一片）
func _on_text_changed(text: String) -> void:
	data["text"] = text


## 回车确认：落库 / 记日志放这里
func _on_text_submitted(text: String) -> void:
	data["text"] = text
	Log.info("[%s] 文本 = 「%s」" % [id, text])
