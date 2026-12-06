extends Node
class_name GameplaySettingsClass
## 玩法开关（autoload: GameplaySettings）
##
## 和 `DisplaySettings` / `KeyBindings` 同一个存档文件：`user://settings.cfg` 的 `[gameplay]` 段。
## 只存「收集手感」与「操作辅助」两组，改动立即生效（战斗里每帧 / 每次重算时读，不用重启 / 重进关）：
##   · 滑动收集掉落物：鼠标划过阳光 / 钱币 / 战利品即拾取（不用按键）；
##   · 自动收集阳光：天降 / 植物阳光落地 0.35 秒后自己飞进卡槽（教程那颗不动）；
##   · 自动收集钱币：掉在草坪上的钱落地 0.3 秒后自己飞进钱袋（扇开币本来就自动收）；
##   · 操作提示：手持植物卡 / 铲子时，在场上所有能操作的格子上画绿色四角框（周期放大缩小）；
##   · 显示僵尸受伤：僵尸每次受伤在判定框中心弹出红色伤害数字（向四周散开后淡出）。
##
## 另有三项**快捷键开关**（本工程扩展，默认关；打开后对应按键才响应，设置面板「快捷键」页仍可改绑）：
##   · 卡槽快捷键（默认 1~0）、铲子快捷键（默认 Q）、一键收集掉落物（默认 A，只收阳光 / 钱币，不碰战利品）。
##
## 另有一组**调试显示**（默认全关，`EntityDebugOverlay` 每帧读）：
##   · 显示植物 / 僵尸血量：碰撞箱正中画两段叠差的橙色半透明胶囊 + 压在胶囊上的加粗当前血量数字；
##   · 显示植物 / 僵尸碰撞箱：白色 1px 方框（口径与吃 / 子弹 / 撑杆跳判定同一份矩形）。
##
## 默认全关：首次启动与原版手感一致。

## 某个开关被改动后发出（参数是开关 key 与新值）
signal changed(key: StringName, value: bool)

const SAVE_PATH := "user://settings.cfg"
const SECTION := "gameplay"
const KEY_SLIDE_COLLECT := "slide_collect"
const KEY_AUTO_SUN := "auto_collect_sun"
const KEY_AUTO_COIN := "auto_collect_coin"
const KEY_OPERATION_HINT := "operation_hint"
const KEY_SHOW_DAMAGE := "show_damage"
const KEY_SHOW_PLANT_HEALTH := "show_plant_health"
const KEY_SHOW_ZOMBIE_HEALTH := "show_zombie_health"
const KEY_SHOW_PLANT_BOX := "show_plant_box"
const KEY_SHOW_ZOMBIE_BOX := "show_zombie_box"
const KEY_HOTKEY_CARD_SLOTS := "hotkey_card_slots"
const KEY_HOTKEY_SHOVEL := "hotkey_shovel"
const KEY_HOTKEY_COLLECT := "hotkey_collect"

## 按住左键滑动时拾取
var _slide_collect := false
## 阳光落地后自动收
var _auto_collect_sun := false
## 钱币落地后自动收
var _auto_collect_coin := false
## 手持物品时画可操作格子的四角框
var _operation_hint := false
## 僵尸受伤时弹红色伤害数字
var _show_damage := false
## 调试显示：植物 / 僵尸血量条
var _show_plant_health := false
var _show_zombie_health := false
## 调试显示：植物 / 僵尸碰撞箱
var _show_plant_box := false
var _show_zombie_box := false
## 快捷键开关（默认关：这三项是本工程扩展，想用再在设置里打开）
var _hotkey_card_slots := false
var _hotkey_shovel := false
var _hotkey_collect := false


func _ready() -> void:
	_load()
	Log.info("玩法：滑动收集 %s / 自动收阳光 %s / 自动收钱币 %s / 操作提示 %s / 显示僵尸受伤 %s / 快捷键（卡槽 %s / 铲子 %s / 一键收集 %s）/ 调试显示（植物血 %s / 僵尸血 %s / 植物框 %s / 僵尸框 %s）"
		% [_on_off(_slide_collect), _on_off(_auto_collect_sun),
		_on_off(_auto_collect_coin), _on_off(_operation_hint), _on_off(_show_damage),
		_on_off(_hotkey_card_slots), _on_off(_hotkey_shovel), _on_off(_hotkey_collect),
		_on_off(_show_plant_health), _on_off(_show_zombie_health),
		_on_off(_show_plant_box), _on_off(_show_zombie_box)])


#region 读取
func is_slide_collect() -> bool:
	return _slide_collect


func is_auto_collect_sun() -> bool:
	return _auto_collect_sun


func is_auto_collect_coin() -> bool:
	return _auto_collect_coin


func is_operation_hint() -> bool:
	return _operation_hint


## 僵尸受伤时是否弹伤害数字
func is_show_damage() -> bool:
	return _show_damage


## 调试显示：植物血量条
func is_show_plant_health() -> bool:
	return _show_plant_health


## 调试显示：僵尸血量条
func is_show_zombie_health() -> bool:
	return _show_zombie_health


## 调试显示：植物碰撞箱
func is_show_plant_box() -> bool:
	return _show_plant_box


## 调试显示：僵尸碰撞箱
func is_show_zombie_box() -> bool:
	return _show_zombie_box


## 四组调试显示里有没有一项开着（`EntityDebugOverlay` 用来决定要不要画 / 要不要每帧跑）
func is_any_debug_show() -> bool:
	return _show_plant_health or _show_zombie_health or _show_plant_box or _show_zombie_box


## 卡槽快捷键（默认 1~0）是否可用
func is_hotkey_card_slots() -> bool:
	return _hotkey_card_slots


## 铲子快捷键（默认 Q）是否可用
func is_hotkey_shovel() -> bool:
	return _hotkey_shovel


## 一键收集掉落物（默认 A）是否可用
func is_hotkey_collect() -> bool:
	return _hotkey_collect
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


func set_operation_hint(enabled: bool) -> void:
	if _operation_hint == enabled:
		return
	_operation_hint = enabled
	_save()
	changed.emit(KEY_OPERATION_HINT, enabled)
	Log.info("玩法：操作提示 %s" % _on_off(enabled))


func set_show_damage(enabled: bool) -> void:
	if _show_damage == enabled:
		return
	_show_damage = enabled
	_save()
	changed.emit(KEY_SHOW_DAMAGE, enabled)
	Log.info("玩法：显示僵尸受伤 %s" % _on_off(enabled))


func set_show_plant_health(enabled: bool) -> void:
	if _show_plant_health == enabled:
		return
	_show_plant_health = enabled
	_save()
	changed.emit(KEY_SHOW_PLANT_HEALTH, enabled)
	Log.info("玩法：显示植物血量 %s" % _on_off(enabled))


func set_show_zombie_health(enabled: bool) -> void:
	if _show_zombie_health == enabled:
		return
	_show_zombie_health = enabled
	_save()
	changed.emit(KEY_SHOW_ZOMBIE_HEALTH, enabled)
	Log.info("玩法：显示僵尸血量 %s" % _on_off(enabled))


func set_show_plant_box(enabled: bool) -> void:
	if _show_plant_box == enabled:
		return
	_show_plant_box = enabled
	_save()
	changed.emit(KEY_SHOW_PLANT_BOX, enabled)
	Log.info("玩法：显示植物碰撞箱 %s" % _on_off(enabled))


func set_show_zombie_box(enabled: bool) -> void:
	if _show_zombie_box == enabled:
		return
	_show_zombie_box = enabled
	_save()
	changed.emit(KEY_SHOW_ZOMBIE_BOX, enabled)
	Log.info("玩法：显示僵尸碰撞箱 %s" % _on_off(enabled))


func set_hotkey_card_slots(enabled: bool) -> void:
	if _hotkey_card_slots == enabled:
		return
	_hotkey_card_slots = enabled
	_save()
	changed.emit(KEY_HOTKEY_CARD_SLOTS, enabled)
	Log.info("玩法：卡槽快捷键 %s" % _on_off(enabled))


func set_hotkey_shovel(enabled: bool) -> void:
	if _hotkey_shovel == enabled:
		return
	_hotkey_shovel = enabled
	_save()
	changed.emit(KEY_HOTKEY_SHOVEL, enabled)
	Log.info("玩法：铲子快捷键 %s" % _on_off(enabled))


func set_hotkey_collect(enabled: bool) -> void:
	if _hotkey_collect == enabled:
		return
	_hotkey_collect = enabled
	_save()
	changed.emit(KEY_HOTKEY_COLLECT, enabled)
	Log.info("玩法：一键收集掉落物 %s" % _on_off(enabled))
#endregion


#region 存档
## 只改自己这一段；同文件里还有 `[display]` / `[keybindings]` / `[audio]`，先读回来再写
func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SAVE_PATH)
	cfg.set_value(SECTION, KEY_SLIDE_COLLECT, _slide_collect)
	cfg.set_value(SECTION, KEY_AUTO_SUN, _auto_collect_sun)
	cfg.set_value(SECTION, KEY_AUTO_COIN, _auto_collect_coin)
	cfg.set_value(SECTION, KEY_OPERATION_HINT, _operation_hint)
	cfg.set_value(SECTION, KEY_SHOW_DAMAGE, _show_damage)
	cfg.set_value(SECTION, KEY_SHOW_PLANT_HEALTH, _show_plant_health)
	cfg.set_value(SECTION, KEY_SHOW_ZOMBIE_HEALTH, _show_zombie_health)
	cfg.set_value(SECTION, KEY_SHOW_PLANT_BOX, _show_plant_box)
	cfg.set_value(SECTION, KEY_SHOW_ZOMBIE_BOX, _show_zombie_box)
	cfg.set_value(SECTION, KEY_HOTKEY_CARD_SLOTS, _hotkey_card_slots)
	cfg.set_value(SECTION, KEY_HOTKEY_SHOVEL, _hotkey_shovel)
	cfg.set_value(SECTION, KEY_HOTKEY_COLLECT, _hotkey_collect)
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
	_operation_hint = bool(cfg.get_value(SECTION, KEY_OPERATION_HINT, false))
	_show_damage = bool(cfg.get_value(SECTION, KEY_SHOW_DAMAGE, false))
	_show_plant_health = bool(cfg.get_value(SECTION, KEY_SHOW_PLANT_HEALTH, false))
	_show_zombie_health = bool(cfg.get_value(SECTION, KEY_SHOW_ZOMBIE_HEALTH, false))
	_show_plant_box = bool(cfg.get_value(SECTION, KEY_SHOW_PLANT_BOX, false))
	_show_zombie_box = bool(cfg.get_value(SECTION, KEY_SHOW_ZOMBIE_BOX, false))
	_hotkey_card_slots = bool(cfg.get_value(SECTION, KEY_HOTKEY_CARD_SLOTS, false))
	_hotkey_shovel = bool(cfg.get_value(SECTION, KEY_HOTKEY_SHOVEL, false))
	_hotkey_collect = bool(cfg.get_value(SECTION, KEY_HOTKEY_COLLECT, false))


func _on_off(enabled: bool) -> String:
	return "开" if enabled else "关"
#endregion
