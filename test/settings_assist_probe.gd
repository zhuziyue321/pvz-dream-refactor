extends Node2D
## 设置项外挂探针：验 `src/battle/assist/` 三个节点在战斗侧的行为（headless）。
##
##   godot --headless --path . res://test/settings_assist_probe.tscn
##
## 不走 `BattleScreen`（戴夫台词 / 选卡要点击），只装 `BattleManager`，再按
## `BattleScreen._create_assists()` 的方式手工建三个外挂节点，逐项验：
##   1. 自动收阳光：普通阳光落地 0.35 秒后自己进收集；
##   2. 教程阳光（`linger = 0`）不会被自动收；
##   3. 自动收钱币：落地 0.3 秒后自己进收集；
##   4. 伤害数字：开开关后僵尸挨一下，草坪层多一个 `DamageNumber`；
##   5. 保龄球只打护甲：路障 370 一下打掉、本体血量不变（`ARMOR_ONLY`）；
##   6. 一键收集：场上阳光一起进收集；
##   7. 模态登记：`GlobalUtils` 的开关是纯查询，不依赖设置面板。
##
## 跑完把改过的 `GameplaySettings` 全部还原（不会污染 `user://settings.cfg`）。

const LEVEL_ID := &"pvz:adventure_01_06"
const SUN_SCENE := "res://src/battle/sun/sun.tscn"
const COIN_SCENE := "res://src/battle/coin/gold_coin.tscn"

var _manager: BattleManager = null
var _collector: AutoCollector = null
var _numbers: DamageNumberLayer = null
var _extras: BattleExtras = null
var _failures := 0

## 跑之前的设置值（跑完还原）
var _saved := {}


func _ready() -> void:
	_save_settings()

	var level := BattleLevels.create(ModLoader.registries, LEVEL_ID)
	if level == null:
		_fail("取不到关卡 %s" % String(LEVEL_ID))
		_finish()
		return
	var scene := BattleScenes.find(ModLoader.registries, level.scene_id)
	_manager = BattleManager.new()
	_manager.name = "BattleManager"
	add_child(_manager)
	if not _manager.setup(level, scene, 6, ModLoader.registries):
		_fail("战斗管理器装配失败")
		_finish()
		return

	_build_assists()
	await _check_sun_auto()
	await _check_tutorial_sun()
	await _check_coin_auto()
	await _check_damage_number()
	await _check_bowling_armor()
	await _check_collect_all()
	_check_modal()

	if _failures > 0:
		Log.error("PROBE 失败 %d 项" % _failures)
	else:
		Log.info("PROBE 全部通过")
	_finish()


## 照 `BattleScreen._create_assists()` 的口径装三个外挂节点
func _build_assists() -> void:
	_collector = AutoCollector.new()
	_collector.name = "AutoCollector"
	add_child(_collector)

	_numbers = DamageNumberLayer.new()
	_numbers.name = "DamageNumberLayer"
	add_child(_numbers)
	if not _numbers.setup(_manager.get_battlefield()):
		_fail("伤害数字层装配失败")

	_extras = BattleExtras.new()
	_extras.name = "BattleExtras"
	_extras.setup(func() -> bool: return true, func() -> bool: return true,
			func(_slot: int) -> void: pass, func() -> void: pass)
	add_child(_extras)


#region 自动收集
## 1 / 2：普通阳光落地后自己进收集；教程那颗（linger 0）不动
func _check_sun_auto() -> void:
	GameplaySettings.set_auto_collect_sun(true)
	var sun_id := _spawn_sun(400.0, 300.0, Sun.LINGER_SECONDS).get_instance_id()
	## 收完会飞走并 queue_free，所以「不见了」也算收走
	var collected := await _wait_until(func() -> bool: return _sun_state(sun_id) in [-1, Sun.State.COLLECTED], 1.2)
	_expect(collected, "普通阳光应被自动收走（现在 %d）" % _sun_state(sun_id))
	Log.info("PROBE 1 自动收阳光：state=%d" % _sun_state(sun_id))


func _check_tutorial_sun() -> void:
	var sun := _spawn_sun(300.0, 300.0, 0.0)
	var sun_id := sun.get_instance_id()
	await get_tree().create_timer(0.8).timeout
	_expect(_sun_state(sun_id) == Sun.State.LANDED, "教程阳光不该被自动收（现在 %d）" % _sun_state(sun_id))
	_expect(not sun.will_fade(), "教程阳光应报告不会淡出")
	Log.info("PROBE 2 教程阳光：state=%d 不淡出=%s" % [_sun_state(sun_id), not sun.will_fade()])
	sun.queue_free()


## 3：金币落地 0.3 秒后自己进收集
func _check_coin_auto() -> void:
	GameplaySettings.set_auto_collect_coin(true)
	var coin := AssetRegistry.instantiate(COIN_SCENE) as CoinBase
	if coin == null:
		_fail("金币场景实例化失败")
		return
	coin.setup(Vector2(49.0, 558.0))
	coin.setup_ground(300.0, Rect2(100.0, 0.0, 600.0, 300.0))
	add_child(coin)
	coin.position = Vector2(400.0, 300.0)
	var coin_id := coin.get_instance_id()
	var landed := await _wait_until(func() -> bool: return _coin_state(coin_id) == CoinBase.State.IDLE, 1.5)
	_expect(landed, "金币应先落地（现在 %d）" % _coin_state(coin_id))
	if landed:
		var collected := await _wait_until(
				func() -> bool: return _coin_state(coin_id) in [-1, CoinBase.State.FLY, CoinBase.State.DONE], 0.8)
		_expect(collected, "金币落地后应被自动收走（现在 %d）" % _coin_state(coin_id))
		Log.info("PROBE 3 自动收钱币：state=%d" % _coin_state(coin_id))


func _spawn_sun(at_x: float, ground_y: float, linger: float) -> Sun:
	var sun := AssetRegistry.instantiate(SUN_SCENE) as Sun
	sun.setup(25, Vector2(400.0, 300.0))
	add_child(sun)
	sun.position = Vector2(at_x, ground_y)
	sun.begin_fall(ground_y, linger)
	return sun
#endregion


#region 伤害数字 / 保龄球
## 4：开「显示僵尸受伤」后挨一下，草坪层多一个 DamageNumber
func _check_damage_number() -> void:
	GameplaySettings.set_show_damage(true)
	var zombie := _manager.spawn_zombie(&"pvz:cone", 2)
	if zombie == null:
		_fail("路障僵尸生成失败")
		return
	var before := _count_numbers()
	zombie.take_damage(DamageKeys.create(20, null))
	var after := _count_numbers()
	_expect(after == before + 1, "开开关后应多一个伤害数字（%d → %d）" % [before, after])
	Log.info("PROBE 4 伤害数字：%d → %d" % [before, after])

	GameplaySettings.set_show_damage(false)
	zombie.take_damage(DamageKeys.create(20, null))
	_expect(_count_numbers() == after, "关掉开关后不该再弹数字")


## 5：保龄球打路障 → 头盔打掉、本体血量不变
func _check_bowling_armor() -> void:
	var zombie := _manager.spawn_zombie(&"pvz:cone", 3)
	if zombie == null:
		_fail("路障僵尸生成失败（保龄球）")
		return
	var body := zombie.health.current
	zombie.take_bowling_hit(null)
	_expect(zombie.helmet_health == 0, "路障头盔应被打掉（剩 %d）" % zombie.helmet_health)
	_expect(zombie.health.current == body,
			"本体血量不该掉（%d → %d）" % [body, zombie.health.current])
	Log.info("PROBE 5 保龄球：头盔 %d、本体 %d" % [zombie.helmet_health, zombie.health.current])


## 6：一键收集把场上阳光一起收走
func _check_collect_all() -> void:
	var sun := _spawn_sun(500.0, 300.0, Sun.LINGER_SECONDS)
	sun.position.y = 300.0
	var sun_id := sun.get_instance_id()
	await get_tree().process_frame
	_extras.call("_collect_all_drops")
	await get_tree().process_frame
	_expect(_sun_state(sun_id) in [-1, Sun.State.COLLECTED],
			"一键收集应把阳光收走（现在 %d）" % _sun_state(sun_id))
	Log.info("PROBE 6 一键收集：state=%d" % _sun_state(sun_id))


## 7：模态登记是通用查询
func _check_modal() -> void:
	GlobalUtils.set_modal_overlay(&"probe_modal", true)
	_expect(GlobalUtils.is_modal_overlay_open(), "登记后应报告有模态")
	GlobalUtils.set_modal_overlay(&"probe_modal", false)
	_expect(not GlobalUtils.is_modal_overlay_open(), "撤销后应报告没有模态")
	Log.info("PROBE 7 模态登记：通过")
#endregion


#region 小工具
## 状态取值：按实例 id 取（实例释放后返回 -1）
##
## 用 id 而不是对象引用：lambda 捕获已释放的节点会刷「Lambda capture was freed」；
## 标成 `Sun` / `CoinBase` 的参数也收不住「previously freed」的引用，会直接报类型错。
func _sun_state(sun_id: int) -> int:
	var node := instance_from_id(sun_id)
	if node == null:
		return -1
	return int((node as Sun).get_state())


func _coin_state(coin_id: int) -> int:
	var node := instance_from_id(coin_id)
	if node == null:
		return -1
	return int((node as CoinBase).get_state())


func _count_numbers() -> int:
	var count := 0
	for child in _manager.get_battlefield().get_children():
		if child is DamageNumber:
			count += 1
	return count


## 每帧问一次条件，超时返回 false（headless 下 timer 照常走）
func _wait_until(condition: Callable, timeout_seconds: float) -> bool:
	var left := timeout_seconds
	while left > 0.0:
		if bool(condition.call()):
			return true
		await get_tree().process_frame
		left -= get_process_delta_time()
	return bool(condition.call())


func _save_settings() -> void:
	_saved = {
		"sun": GameplaySettings.is_auto_collect_sun(),
		"coin": GameplaySettings.is_auto_collect_coin(),
		"damage": GameplaySettings.is_show_damage(),
	}


func _restore_settings() -> void:
	GameplaySettings.set_auto_collect_sun(bool(_saved.get("sun", false)))
	GameplaySettings.set_auto_collect_coin(bool(_saved.get("coin", false)))
	GameplaySettings.set_show_damage(bool(_saved.get("damage", false)))


func _expect(ok: bool, message: String) -> void:
	if ok:
		return
	_fail(message)


func _fail(message: String) -> void:
	_failures += 1
	Log.error("PROBE 失败：%s" % message)


func _finish() -> void:
	_restore_settings()
	## 留一帧让排队释放的节点走掉，退出时不留 ObjectDB 泄漏告警
	if is_instance_valid(_manager):
		_manager.queue_free()
	if is_instance_valid(_extras):
		_extras.queue_free()
	if is_instance_valid(_numbers):
		_numbers.queue_free()
	if is_instance_valid(_collector):
		_collector.queue_free()
	await get_tree().process_frame
	get_tree().quit(1 if _failures > 0 else 0)
#endregion
