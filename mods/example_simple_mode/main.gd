extends ModBase
## 简单模式示例模组：设置面板「模组」页里的一个开关 + 一条改伤害的事件监听
##
## 演示一条完整的「模组设置 → 游戏行为」链路：
##   1. `on_load()` 里 `set_settings_builder()` 交出构建器，设置项出现在「模组」页右侧详情末尾；
##   2. 开关打开时才 `listen(CoreEvents.ENTITY_DAMAGE, ...)` 订阅受伤事件，关闭时 `unlisten()` 退订
##      —— 不是「一直听、再判开关」，这样能看清订阅的生命周期；
##   3. 监听里只改 `DamageKeys.AMOUNT`（×2），且只对僵尸动手；
##      事件发在护甲之前，所以护盾 / 头盔与本体一起翻倍（见 `docs/模块/伤害.md` §2）。
##
## 开关状态存在 `user://example_simple_mode.cfg`：重启后按上次的值决定装完就订阅，还是等玩家打开。
## 复制这个目录、改 id / name / 存档路径，就是一个新的「改伤害」模组。

## 僵尸受伤倍率（简单模式 = 僵尸更脆）
const DAMAGE_MULTIPLIER := 2
## 开关存档：模组私有文件，不挤进核心的 `settings.cfg`
const SAVE_PATH := "user://example_simple_mode.cfg"
const SECTION := "settings"
const KEY_SIMPLE_MODE := "simple_mode"

## 当前是否已订阅 `entity.damage`（防止重复订阅 / 重复退订）
var _subscribed := false


## 安装：读回开关、交出设置构建器；上次开着就立刻订阅
func on_load() -> void:
	data["simple_mode"] = _load_simple_mode()
	set_settings_builder(_build_settings)
	if bool(data["simple_mode"]):
		_subscribe()
	Log.info("[%s] 已安装：简单模式 %s" % [id, _on_off(bool(data["simple_mode"]))])


## 卸载：`ModBase._release()` 也会兜底退订，这里先退干净
func on_unload() -> void:
	_unsubscribe()


## 设置面板「模组」页右侧详情末尾的一段：只有一个开关
func _build_settings(page: SettingsPage) -> void:
	page.add_toggle("简单模式（僵尸受到伤害 ×%d）" % DAMAGE_MULTIPLIER,
		bool(data.get("simple_mode", false)), _on_simple_mode_toggled)
	page.add_hint("打开后订阅 entity.damage：每只僵尸受到的伤害翻倍（护盾 / 头盔与本体一起算）。")


## 开关改动：记状态、落盘，并按新状态订阅 / 退订
func _on_simple_mode_toggled(pressed: bool) -> void:
	if pressed == bool(data.get("simple_mode", false)):
		return
	data["simple_mode"] = pressed
	_save_simple_mode(pressed)
	if pressed:
		_subscribe()
		Log.info("[%s] 简单模式已开启：僵尸受到伤害 ×%d" % [id, DAMAGE_MULTIPLIER])
	else:
		_unsubscribe()
		Log.info("[%s] 简单模式已关闭：僵尸受到伤害恢复正常" % id)


## 订阅受伤事件（打开开关时）
func _subscribe() -> void:
	if _subscribed:
		return
	listen(CoreEvents.ENTITY_DAMAGE, _on_entity_damage)
	_subscribed = true


## 退订（关掉开关 / 卸载时）
func _unsubscribe() -> void:
	if not _subscribed:
		return
	unlisten(CoreEvents.ENTITY_DAMAGE, _on_entity_damage)
	_subscribed = false


## `entity.damage`：扣血前、护甲前，payload 就是那本伤害字典
##
## 只认僵尸：植物 / 其它实体原样放行；`pvz:amount` 改了以后，护盾 / 头盔与本体都按新值结算。
func _on_entity_damage(payload: Dictionary) -> void:
	var target: Variant = payload.get(DamageKeys.ENTITY)
	if not (target is Zombie):
		return
	payload[DamageKeys.AMOUNT] = DamageKeys.amount(payload) * DAMAGE_MULTIPLIER


#region 存档
## 读开关（文件不存在 / 读失败都按关处理）
func _load_simple_mode() -> bool:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return false
	return bool(cfg.get_value(SECTION, KEY_SIMPLE_MODE, false))


## 只写自己这一段；写失败只告警，不影响本次会话里的开关
func _save_simple_mode(enabled: bool) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SAVE_PATH)
	cfg.set_value(SECTION, KEY_SIMPLE_MODE, enabled)
	var err := cfg.save(SAVE_PATH)
	if err != OK:
		Log.warn("[%s] 写入 %s 失败(%d)" % [id, SAVE_PATH, err])


func _on_off(enabled: bool) -> String:
	return "开" if enabled else "关"
#endregion
