extends Node2D
## 坚果保龄球2 探针（迷你游戏 32）：验关卡参数 / 巨型坚果卡 / 巨型碾过 / 命中掉钱档位。
##
##   godot --headless --path . res://test/bowling2_probe.tscn
##
## 不起 BattleScreen（进关要点击），本节点自己当宿主（只需答 `get_battle_manager()` /
## `is_flow_cancelled()`）：
##   1. 关卡参数：30 波、出怪里有铁网门与舞王、卡池三张（含巨型坚果）；
##   2. 卡面：`giant_wall_nut` 的缩略图变换 = 0.375 / (52, 59)（原版 `DrawSeedPacket()`）；
##   3. 巨型坚果：2 倍速直线碾过铁桶（1800 穿头盔），撞完不换行、继续往前；
##   4. 掉钱：普通坚果第 2 次 1 银、第 3 次 2 银、第 4 次 3 银、第 5 次 1 金。

const LEVEL_ID := &"pvz:minigame_02_bowling2"
const GIANT := &"pvz:giant_wall_nut"
const WALL_NUT := &"pvz:wall_nut_bowling"

var _manager: BattleManager = null
var _level: BattleLevel = null


## 宿主口子：关卡 / 保龄球模式靠它拿战斗管理器
func get_battle_manager() -> BattleManager:
	return _manager


## 宿主口子：流程取消判定（本探针不跑流程，恒 false）
func is_flow_cancelled() -> bool:
	return false


func _ready() -> void:
	_level = BattleLevels.create(ModLoader.registries, LEVEL_ID)
	if _level == null:
		Log.error("PROBE 坚果保龄球2 关卡取不到")
		get_tree().quit(1)
		return
	var scene := BattleScenes.find(ModLoader.registries, _level.scene_id)
	_manager = BattleManager.new()
	_manager.name = "BattleManager"
	add_child(_manager)
	if not _manager.setup(_level, scene, 1, ModLoader.registries):
		Log.error("PROBE 战斗管理器装配失败")
		get_tree().quit(1)
		return
	_level.bind_host(self)
	_check_level()
	_check_card()
	_check_coin_rewards()
	await _check_giant_crush()
	Log.info("PROBE done")
	get_tree().quit()


func _check_level() -> void:
	var allowed: Array[StringName] = _level.allowed_zombies
	Log.info("PROBE level=%s waves=%d bowling=%s cards=%s allowed=%s"
		% [String(_level.level_id), _level.get_wave_count(1), str(_level.is_bowling),
			str(_level.conveyor_cards), str(allowed)])
	var ok: bool = _level.get_wave_count(1) == 30 and _level.is_bowling \
		and _level.conveyor_cards.has(GIANT) \
		and allowed.has(&"pvz:screen_door") and allowed.has(&"pvz:dancer")
	Log.info("PROBE level ok=%s" % str(ok))


func _check_card() -> void:
	var card: CardDef = CardRegistry.find(ModLoader.registries, GIANT)
	var thumb: Array = SeedPacketWidget.THUMBNAIL_TABLE.get(&"giant_wall_nut", [])
	Log.info("PROBE card exists=%s name=%s thumb=%s"
		% [str(card != null), card.display_name if card != null else "", str(thumb)])
	var ok: bool = card != null and thumb.size() == 2 \
		and is_equal_approx(float(thumb[0]), 0.375)
	Log.info("PROBE card ok=%s" % str(ok))


## 掉钱档位：直接喂 5 次命中，看回调收到的币种
##
## 第 5 次命中会顺带记「五颗星」成就 —— 探针跑完把成就位恢复回去，别污染玩家档。
func _check_coin_rewards() -> void:
	var profile := UserManager.get_current_profile()
	var saved_achievements: Array = profile.earned_achievements.duplicate() if profile != null else []
	var got: Array[StringName] = []
	var nut := BowlingNut.new()
	nut.name = "CoinProbeNut"
	_manager.get_battlefield().add_child(nut)
	var hooked := nut.setup(_manager, WALL_NUT, 2,
		func(kind: StringName, _at: Vector2) -> void: got.append(kind), true)
	for _i in 5:
		nut._reward_hit()
	Log.info("PROBE coins hooked=%s got=%s" % [str(hooked), str(got)])
	var silvers := 0
	for kind: StringName in got:
		if kind == &"silver":
			silvers += 1
	var ok: bool = got.size() == 7 and silvers == 6 and got[6] == &"gold"
	Log.info("PROBE coins ok=%s" % str(ok))
	nut.queue_free()
	if profile != null:
		profile.earned_achievements = saved_achievements
		UserManager.save_users()


## 巨型坚果：铁桶（头盔 1100 + 本体 270）一发 1800 穿死，且不换行继续滚
func _check_giant_crush() -> void:
	var zombie := _manager.spawn_zombie(&"pvz:bucket", 2)
	if zombie == null:
		Log.error("PROBE 铁桶没生成")
		return
	zombie.position.x = 300.0
	var nut := BowlingNut.new()
	nut.name = "GiantProbeNut"
	nut.position = _manager.get_map().get_plant_anchor(0, 2)
	_manager.get_battlefield().add_child(nut)
	if not nut.setup(_manager, GIANT, 2):
		Log.error("PROBE 巨型坚果装配失败")
		return
	Log.info("PROBE giant setup scale=%s speed=%.0f lane=%d"
		% [str(nut._animator.scale), nut._roll_speed(), nut.lane])
	var waited := 0.0
	while waited < 3.0 and zombie.is_alive():
		await get_tree().create_timer(0.1).timeout
		waited += 0.1
	var hit_x := nut.position.x
	## 撞死之后还要继续往前滚（不弹回、不换行）
	await get_tree().create_timer(0.3).timeout
	Log.info("PROBE giant killed=%s waited=%.1f lane=%d x=%.0f→%.0f running=%s"
		% [str(not zombie.is_alive()), waited, nut.lane, hit_x, nut.position.x, str(nut._running)])
	var ok: bool = not zombie.is_alive() and nut.lane == 2 \
		and nut.position.x > hit_x and nut.position.x > 300.0
	Log.info("PROBE giant ok=%s" % str(ok))
