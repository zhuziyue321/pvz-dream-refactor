extends Node
class_name GameplaySettingsClass
## 玩法开关（autoload: GameplaySettings）
##
## 和 `DisplaySettings` / `KeyBindings` 同一个存档文件：`user://settings.cfg` 的 `[gameplay]` 段。
## 只存「收集手感」这一组，改动立即生效（掉落物每帧读一次，不用重启 / 不用重进关）：
##   · 滑动收集掉落物：按住左键划过阳光 / 钱币 / 战利品即拾取；
##   · 自动收集阳光：天降 / 植物阳光落地 0.35 秒后自己飞进卡槽（教程那颗不动）；
##   · 自动收集钱币：掉在草坪上的钱落地 0.3 秒后自己飞进钱袋（扇开币本来就自动收）。
##
## 默认全关：首次启动与原版手感一致。

## 某个开关被改动后发出（参数是开关 key 与新值）
signal changed(key: StringName, value: bool)

const SAVE_PATH := "user://settings.cfg"
const SECTION := "gameplay"
const KEY_SLIDE_COLLECT := "slide_collect"
const KEY_AUTO_SUN := "auto_collect_sun"
const KEY_AUTO_COIN := "auto_collect_coin"

## 按住左键滑动时拾取
var _slide_collect := false
## 阳光落地后自动收
var _auto_collect_sun := false
## 钱币落地后自动收
var _auto_collect_coin := false


func _ready() -> void:
	_load()
	Log.info("玩法：滑动收集 %s / 自动收阳光 %s / 自动收钱币 %s"
		% [_on_off(_slide_collect), _on_off(_auto_collect_sun), _on_off(_auto_collect_coin)])


#region 读取
func is_slide_collect() -> bool:
	return _slide_collect


func is_auto_collect_sun() -> bool:
	return _auto_collect_sun


func is_auto_collect_coin() -> bool:
	return _auto_collect_coin
#endregion


#region 修改
func set_slide_collect(enabled: bool) -> void:
	if _slide_collect == enabled:
		return
	_slide_collect = enabled
	_save()
	changed.emit(KEY_SLIDE_COLLECT, enabled)
	Log.info("玩法：滑动收集掉落物 %s" % _on_off(enabled))


func set_auto_collect_sun(enabled: bool) -> void:
	if _auto_collect_sun == enabled:
		return
	_auto_collect_sun = enabled
	_save()
	changed.emit(KEY_AUTO_SUN, enabled)
	Log.info("玩法：自动收集阳光 %s" % _on_off(enabled))


func set_auto_collect_coin(enabled: bool) -> void:
	if _auto_collect_coin == enabled:
		return
	_auto_collect_coin = enabled
	_save()
	changed.emit(KEY_AUTO_COIN, enabled)
	Log.info("玩法：自动收集钱币 %s" % _on_off(enabled))
#endregion


#region 存档
## 只改自己这一段；同文件里还有 `[display]` / `[keybindings]` / `[audio]`，先读回来再写
func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SAVE_PATH)
	cfg.set_value(SECTION, KEY_SLIDE_COLLECT, _slide_collect)
	cfg.set_value(SECTION, KEY_AUTO_SUN, _auto_collect_sun)
	cfg.set_value(SECTION, KEY_AUTO_COIN, _auto_collect_coin)
	var err := cfg.save(SAVE_PATH)
	if err != OK:
		Log.warn("玩法：写入 %s 失败(%d)" % [SAVE_PATH, err])


func _load() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return
	_slide_collect = bool(cfg.get_value(SECTION, KEY_SLIDE_COLLECT, false))
	_auto_collect_sun = bool(cfg.get_value(SECTION, KEY_AUTO_SUN, false))
	_auto_collect_coin = bool(cfg.get_value(SECTION, KEY_AUTO_COIN, false))


func _on_off(enabled: bool) -> String:
	return "开" if enabled else "关"
#endregion
