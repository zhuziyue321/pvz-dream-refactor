extends Node2D
## 紫卡探针（9 张升级卡）：headless 里把玩法跑一遍，看数据 / 组件 / 弹道有没有走通。
##
##   godot --headless --path . res://test/purple_cards_probe.tscn
##
## 只装 `BattleManager`（不走 `BattleScreen`：戴夫台词要点击，headless 会卡住），逐项验：
##   1. 双胞向日葵：一次冒 2 枚阳光；
##   2. 多嘴小蘑菇：上下三行都掉血；
##   3. 猫尾草：跨行追踪，隔着四行的僵尸也打得到；
##   4. 冰西瓜：砸中后僵尸被冻慢（chill）；
##   5. 钢地刺：450 血、一轮扎两段（各 20）；
##   6. 吸金菇：每个扫描节拍问一句「有没有钱可吸」（场上没有金币层时不该吸到）；
##   7. 玉米加农炮：装填 → 就绪 → 开炮 → 落点圈内 1800；
##   8. 模仿者：复制卡的价格 / 冷却取被模仿卡；种下去先是 300 血的**本体**，约 3 秒后
##      播 `explode` 变身成洗淡的豌豆射手（玉米炮占两格那条不受影响）。
##
## 数值断言只判「有没有发生」，不比精确血量（动画帧率 / delta 有浮点差）。

const LEVEL_ID := &"pvz:adventure_01_06"
## 探针自己摆的植物（植物 id, 行, 列）
const PLACEMENTS := [
	[&"pvz:twin_sunflower", 0, 0],
	[&"pvz:gloom_shroom", 2, 1],
	[&"pvz:cattail", 4, 0],
	[&"pvz:winter_melon", 0, 3],
	[&"pvz:spike_rock", 1, 5],
	[&"pvz:gold_magnet", 3, 0],
	[&"pvz:cob_cannon", 2, 6],
]

var _manager: BattleManager = null
var _sun_requests := 0
var _magnet_requests := 0
var _magnet_found := 0
var _sun_values: Array[int] = []
var _hits := 0
var _spike_hits := 0
## 模仿者变身请求次数（事件走通 = 1）
var _morph_requests := 0


func _ready() -> void:
	var level := BattleLevels.create(ModLoader.registries, LEVEL_ID)
	if level == null:
		Log.error("PROBE 取不到关卡 %s" % String(LEVEL_ID))
		get_tree().quit(1)
		return
	var scene := BattleScenes.find(ModLoader.registries, level.scene_id)
	_manager = BattleManager.new()
	_manager.name = "BattleManager"
	add_child(_manager)
	if not _manager.setup(level, scene, 6, ModLoader.registries):
		Log.error("PROBE 战斗管理器装配失败")
		get_tree().quit(1)
		return
	ModLoader.events.subscribe(CoreEvents.BATTLE_SUN_SPAWN_REQUESTED, _on_sun)
	ModLoader.events.subscribe(CoreEvents.BATTLE_COIN_MAGNET_REQUESTED, _on_magnet)
	ModLoader.events.subscribe(CoreEvents.BULLET_HIT, _on_bullet_hit)
	ModLoader.events.subscribe(CoreEvents.ENTITY_DAMAGED, _on_entity_damaged)
	## 模仿者变身：正式流程里这条订阅在 `BattleScreen`，探针不走那个场景，自己补一份
	ModLoader.events.subscribe(CoreEvents.BATTLE_PLANT_MORPH_REQUESTED, _on_morph_requested)
	## 子弹 × 僵尸的碰撞层归 `BattleScreen` 持有，探针里要自己补一份
	var collision := BulletCollision.new()
	collision.name = "BulletCollision"
	add_child(collision)
	collision.setup(_manager)
	Log.info("PROBE 关卡就绪 rows=%d" % _manager.get_row_count())

	for entry: Array in PLACEMENTS:
		var plant := _manager.spawn_plant_at(StringName(entry[0]), int(entry[1]), int(entry[2]))
		Log.info("PROBE 摆 %s at (%d,%d) ok=%s"
			% [String(entry[0]), int(entry[1]), int(entry[2]), str(plant != null)])
	await _wait(0.3)
	## 白天关的蘑菇会睡着（原版也这样）：多嘴小蘑菇要醒着才喷
	var gloom := _manager.get_plant_at(2, 1)
	if gloom != null and gloom.is_asleep():
		gloom.wake_up()
		Log.info("PROBE 多嘴小蘑菇在白天关会睡，探针把它叫醒")

	await _check_twin()
	await _check_gloom()
	await _check_cattail()
	await _check_winter_melon()
	await _check_spike_rock()
	await _check_magnet()
	await _check_cob_cannon()
	await _check_imitater()

	Log.info("PROBE done")
	get_tree().quit()


#region 双胞向日葵
func _check_twin() -> void:
	_sun_requests = 0
	_sun_values.clear()
	## 首颗在 3~12.5 秒之间；给 14 秒看第一轮（一轮两枚、都是 25）
	await _wait(14.0)
	Log.info("PROBE 双胞向日葵 14 秒内发 %d 枚，单枚值=%s（应为 2 / 4 枚且全是 25）"
		% [_sun_requests, str(_sun_values)])


#endregion


#region 多嘴小蘑菇
func _check_gloom() -> void:
	var plant := _manager.get_plant_at(2, 1)
	if plant == null:
		Log.warn("PROBE 多嘴小蘑菇不在场上")
		return
	var zombies: Array[Zombie] = []
	for lane in [1, 2, 3]:
		## 攻击框是植物周围 240x240：僵尸贴到植物右边 40 像素处
		var zombie := _manager.spawn_summoned_zombie(&"pvz:normal", lane,
				plant.position + Vector2(60.0, 0.0))
		if zombie != null:
			zombies.append(zombie)
	var before: Array[int] = []
	for zombie in zombies:
		before.append(zombie.get_health())
	await _wait(2.5)
	var hurt := 0
	for index in zombies.size():
		if zombies[index].get_health() < before[index]:
			hurt += 1
	Log.info("PROBE 多嘴小蘑菇 三行受伤 %d/%d（应 3/3）" % [hurt, zombies.size()])
	for zombie in zombies:
		if is_instance_valid(zombie):
			zombie.die()
	## 后面几项各自占用不同的行，先把这株收掉，免得串味
	_manager.remove_plant(plant)


#endregion


#region 猫尾草
func _check_cattail() -> void:
	## 猫尾草在 4 行（x≈40），僵尸放 0 行最右：跨行 + 远距离，能打到才算全场索敌
	var zombie := _manager.spawn_summoned_zombie(&"pvz:normal", 0, Vector2(600.0, 0.0))
	if zombie == null:
		Log.warn("PROBE 猫尾草：僵尸没出来")
		return
	var before := zombie.get_health()
	await _wait(4.0)
	var hurt := zombie.is_alive() and zombie.get_health() < before
	Log.info("PROBE 猫尾草 跨行追踪打中=%s（%d → %d）场上尖刺弹 %d 枚"
		% [str(hurt), before, zombie.get_health(), _count_bullets(&"pvz:cattail_spike")])
	if is_instance_valid(zombie):
		zombie.die()
	_manager.remove_plant(_manager.get_plant_at(4, 0))


#endregion


#region 冰西瓜
func _check_winter_melon() -> void:
	var zombies: Array[Zombie] = []
	for lane in [0, 1]:
		var zombie := _manager.spawn_summoned_zombie(&"pvz:normal", lane, Vector2(480.0, 0.0))
		if zombie != null:
			zombies.append(zombie)
	## 冰西瓜 3 秒一发、抛物线飞 1.2 秒：给 5 秒足够砸到一轮
	await _wait(5.0)
	var chilled := 0
	var hurt := 0
	for zombie in zombies:
		if not is_instance_valid(zombie) or not zombie.is_alive():
			continue
		Log.info("PROBE 冰西瓜 行 %d 血 %d/%d 冻=%s"
			% [zombie.lane, zombie.get_health(), zombie.get_max_health(), str(zombie.is_chilled())])
		if zombie.is_chilled():
			chilled += 1
		if zombie.get_health() < zombie.get_max_health():
			hurt += 1
	Log.info("PROBE 冰西瓜 受伤 %d/%d 被冻慢 %d/%d（溅射应至少打中 2 只、冻慢 > 0）"
		% [hurt, zombies.size(), chilled, zombies.size()])
	for zombie in zombies:
		if is_instance_valid(zombie):
			zombie.die()
	_manager.remove_plant(_manager.get_plant_at(0, 3))


#endregion


#region 钢地刺
func _check_spike_rock() -> void:
	var plant := _manager.get_plant_at(1, 5)
	if plant == null:
		Log.warn("PROBE 钢地刺不在场上")
		return
	Log.info("PROBE 钢地刺 血量上限=%d（应为 450）" % plant.get_max_health())
	var behavior := plant.behavior as PlantSpikeComponent
	if behavior != null:
		Log.info("PROBE 钢地刺 一轮结算时刻=%s 轮长=%.2f"
			% [str(behavior._hit_times), behavior._attack_seconds])
	var zombie := _manager.spawn_summoned_zombie(&"pvz:normal", 1,
			plant.position + Vector2(35.0, 0.0))
	if zombie == null:
		return
	var before := zombie.get_health()
	_spike_hits = 0
	Log.info("PROBE 钢地刺 刺框=%s 僵尸框=%s 有目标=%s"
		% [str(behavior.get_attack_rect()), str(zombie.get_zombie_rect()),
			str(behavior._find_target() != null)])
	## 僵尸每秒结算两段（0.31 / 0.67 秒）：把它的碰撞框钉在刺框中心，2.5 秒应看到 4~5 段各 20
	var spike_center_x := behavior.get_attack_rect().get_center().x
	for _step in 25:
		await _wait(0.1)
		if is_instance_valid(zombie) and zombie.is_alive():
			zombie.position.x += spike_center_x - zombie.get_zombie_rect().get_center().x
	var lost := before - zombie.get_health()
	Log.info("PROBE 钢地刺 2.5 秒掉血 %d、结算 %d 段（应 >= 60 / >= 3 段）"
		% [lost, _spike_hits])
	if is_instance_valid(zombie):
		zombie.die()


#endregion


#region 吸金菇
func _check_magnet() -> void:
	_magnet_requests = 0
	_magnet_found = 0
	## 场上没有金币层：正常结果是「问过几次，一次也没吸到」
	await _wait(4.0)
	Log.info("PROBE 吸金菇 4 秒内询问 %d 次、吸到 %d 次（询问 > 0、吸到 = 0）"
		% [_magnet_requests, _magnet_found])


#endregion


#region 玉米加农炮
func _check_cob_cannon() -> void:
	var cannon := _manager.get_plant_at(2, 6)
	if cannon == null:
		Log.warn("PROBE 玉米炮不在场上")
		return
	## 占两格：卡槽里放一张玉米炮卡，右邻格（2,7）应被拒
	var card := CardRegistry.find(ModLoader.registries, &"pvz:cob_cannon")
	if card != null:
		_manager.seed_bank.setup([card], 2000)
		## 紫卡开局有 35 秒冷却，先把这张卡的冷却清掉，才走得到「占两格」那条校验
		_manager.seed_bank.packets[0].set_cooldown_left(0.0)
		var reject := _manager.get_place_reject_reason(0, 2, 7)
		Log.info("PROBE 玉米炮 右邻格(2,7) 拒绝原因=%s（应为占两格）" % reject)
		Log.info("PROBE 玉米炮 最后一列(2,8) 拒绝原因=%s（应说右边没地方）"
			% _manager.get_place_reject_reason(0, 2, 8))
	## 装填 5 秒 + 上膛 1 秒：7 秒后就绪
	await _wait(7.0)
	var behavior := cannon.behavior as PlantCobCannonComponent
	Log.info("PROBE 玉米炮 就绪=%s" % str(behavior != null and behavior.is_ready_to_fire()))
	var target_zombies: Array[Zombie] = []
	for lane in [1, 2, 3]:
		var zombie := _manager.spawn_summoned_zombie(&"pvz:normal", lane, Vector2(360.0, 0.0))
		if zombie != null:
			target_zombies.append(zombie)
	if target_zombies.is_empty() or behavior == null:
		return
	var map := _manager.get_map()
	var center := map.get_cell_center(4, 2)
	var fired := behavior.fire_at(center, 2)
	Log.info("PROBE 玉米炮 开炮=%s（落点 %s）" % [str(fired), str(center)])
	await _wait(2.2)
	var killed := 0
	for zombie in target_zombies:
		if not is_instance_valid(zombie) or not zombie.is_alive():
			killed += 1
	Log.info("PROBE 玉米炮 落点圈内倒下 %d/%d（1800 伤害应全倒）"
		% [killed, target_zombies.size()])
	for zombie in target_zombies:
		if is_instance_valid(zombie) and zombie.is_alive():
			zombie.die()


#endregion


#region 模仿者
func _check_imitater() -> void:
	## 复制一张 100 阳光 / 7.5 秒冷却的豌豆射手
	var target := CardRegistry.find(ModLoader.registries, &"pvz:peashooter")
	if target == null:
		Log.warn("PROBE 模仿者：找不到豌豆射手卡")
		return
	var copy := CardDef.make_imitater_copy(target)
	if copy == null:
		Log.warn("PROBE 模仿者：复制卡造不出来")
		return
	Log.info("PROBE 模仿者卡 id=%s plant=%s 阳光=%d 冷却=%.1f 开局冷却=%.1f 复制=%s 算紫卡=%s"
		% [String(copy.id), String(copy.plant_id), copy.sun_cost, copy.refresh_seconds,
			copy.get_initial_cooldown(), str(copy.is_imitater_copy), str(copy.is_upgrade())])
	_manager.seed_bank.setup([copy], 2000)
	_manager.add_sun(2000)
	var plant := _manager.place_plant(0, 4, 2)
	if plant == null:
		Log.warn("PROBE 模仿者：复制卡种不下去（%s）"
			% _manager.get_place_reject_reason(0, 4, 2))
		return
	var tint := plant.animator.modulate if plant.animator != null else Color.WHITE
	Log.info("PROBE 模仿者 本体 id=%s 目标=%s 血量=%d 洗淡=%s（应为 imitater / peashooter / 300 / false）"
		% [String(plant.id), String(plant.imitater_target), plant.get_max_health(),
			str(tint != Color.WHITE)])
	## 本体先站 2 秒（`morph_ticks = 200`），再播 1.15 秒 `explode`；2.2 秒时应该还是本体
	await _wait(2.2)
	var midway := _manager.get_plant_at(4, 2)
	Log.info("PROBE 模仿者 2.2 秒时 id=%s（应仍是 imitater，正在播 explode）"
		% (String(midway.id) if midway != null else "空"))
	## 80% 处冒 `PARTICLE_IMITATER_MORPH`（2.0 + 0.92 秒）：这时场上应有 2 支 TodParticle
	await _wait(0.75)
	Log.info("PROBE 模仿者 2.95 秒时场上粒子 %d 支（应为 2：云 + 碎雾）" % _count_particles())
	await _wait(0.9)
	var morphed := _manager.get_plant_at(4, 2)
	if morphed == null:
		Log.warn("PROBE 模仿者 变身后格子上没有植物")
		return
	var body_tint := morphed.animator.modulate if morphed.animator != null else Color.WHITE
	Log.info("PROBE 模仿者 变身事件 %d 次；结果 id=%s 洗淡=%s 复制=%s 叠层=%d"
		% [_morph_requests, String(morphed.id), str(body_tint != Color.WHITE),
			str(morphed.is_imitater_copy), morphed.stack_level]
		+ "（应为 1 / peashooter / true / true / 0）")
#endregion


func _on_sun(payload: Dictionary) -> void:
	_sun_requests += 1
	if _sun_values.size() < 8:
		_sun_values.append(int(payload.get("value", 0)))


func _on_magnet(payload: Dictionary) -> void:
	_magnet_requests += 1
	if bool(payload.get("found", false)):
		_magnet_found += 1


## 模仿者变身（正式流程里由 `BattleScreen` 收事件再转给管理器；探针照抄这一跳）
func _on_morph_requested(payload: Dictionary) -> void:
	_morph_requests += 1
	var plant := payload.get("plant") as Plant
	if plant == null:
		return
	_manager.morph_plant(plant, StringName(payload.get("target_id", &"")))


func _on_bullet_hit(payload: Dictionary) -> void:
	_hits += 1
	var bullet := payload.get("bullet") as Bullet
	var target := payload.get("target") as Entity
	if bullet == null or target == null:
		Log.info("PROBE 命中事件（弹/目标为空）keys=%s" % str(payload.keys()))
		return
	Log.info("PROBE 命中 %s → %s 伤害 %d 效果=%s"
		% [String(bullet.definition.id), target.name, int(payload.get("damage", 0)),
			str(payload.get("effects"))])


## 钢地刺 / 植物直接扣血走 `entity.damaged`（没有子弹），这里只记钢地刺那一路
func _on_entity_damaged(payload: Dictionary) -> void:
	var source := payload.get("pvz:source") as Plant
	if source == null or source.id != &"pvz:spike_rock":
		return
	_spike_hits += 1
	Log.info("PROBE 钢地刺 结算第 %d 段，扣 %d" % [_spike_hits, int(payload.get("pvz:applied", 0))])


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


## 场上某种子弹当前有几枚（诊断用）
func _count_bullets(bullet_id: StringName) -> int:
	var count := 0
	for child: Node in _manager.get_battlefield().get_children():
		var bullet := child as Bullet
		if bullet != null and bullet.definition != null and bullet.definition.id == bullet_id:
			count += 1
	return count


## 场上还有几支一次性粒子（诊断用）
func _count_particles() -> int:
	var count := 0
	for child: Node in _manager.get_battlefield().get_children():
		if child is TodParticle:
			count += 1
	return count
