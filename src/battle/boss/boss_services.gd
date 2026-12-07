class_name BossServices
extends BattleMode
## 僵王（冒险 5-10 的最终 boss，另加四场迷你 boss 复用同一套）：召唤 / 踩踏 / 蹦极 / 砸车 / 吐球。
##
## 原版这些都写在 `Board` 上（`BossSpawnZombie` / `BossCanStompRow` / `KillAllPlantsNearMissile`…）；
## 本地搬成一个服务节点，挂在 `BattleManager` 上（它是「谁在场上」的宿主），
## 管理器只留 `spawn_final_boss() / get_boss()` 两行转发，文件里不再出现 boss 逻辑。
##
## 组件侧只认 [method services] 给的 Callable 字典（`ZombieBossComponent.configure()`），
## 不反向 import 本类。

## 僵王出生点：原版 `mPosX = mPosY = 0`，活动框在 `Rect(700, 80, 90, 430)`
const POSITION := Vector2.ZERO
## 吐球起点（原版 `x = 455`，y 再往上抬 90 px）
const BALL_X := 455.0
const BALL_Y_OFFSET := -90.0
## 开死亡演出那发爆炸（原版 `BossStartDeath()`：`AddTodParticle(700, 150, 400000, ...)`）
const EXPLOSION_SOUND := "res://pak/sounds/bossexplosion.ogg"
## 同事还播僵尸喊叫（原版 `FOLEY_GARGANTUDEATH`）
const DEATH_FOLEY := "res://pak/sounds/gargantudeath.ogg"
## 死亡动画里那 8 发小爆炸（原版 `PlayDeathAnim()` 的 `PARTICLE_BOSS_EXPLOSION`）
const SMALL_EXPLOSION_SOUND := "res://pak/sounds/bossexplosion.ogg"
## 僵王投放的蹦极：起始高度 / 下落速度（原版 `mAltitude = mPosY - 30`、8 px/tick）
const BUNGEE_START_HEIGHT := 30.0
const BUNGEE_DROP_SPEED := 800.0

var _boss: Zombie = null
## 场上那一颗火 / 冰球（原版只留一个 `mBossFireBallReanimID`，吐新球时先把旧的销毁）
var _ball: BossBall = null


## 登场：位置 / 层级 / 服务注入都在这里定
func spawn() -> Zombie:
	if level == null or not level.is_final_boss:
		return null
	if _boss != null and is_instance_valid(_boss) and _boss.is_alive():
		return _boss
	var zombie := ZombieRegistry.create_zombie(manager.registries, &"pvz:boss")
	if zombie == null:
		Log.error("僵王：建不出来（`pvz:boss` 缺失）")
		return null
	zombie.set_shadow_night(manager.is_night_stage())
	zombie.set_cell(0)
	zombie.position = POSITION
	zombie.z_index = ZombieBossComponent.TOP_Z_INDEX
	if zombie.boss == null:
		Log.error("僵王：没挂上行为组件")
		zombie.free()
		return null
	zombie.boss.configure(services(), level.boss_zombie_pool)
	manager.attach_zombie(zombie)
	_boss = zombie
	Log.info("僵王登场（血量 %d）" % zombie.get_health())
	return zombie


## 场上的僵王（死掉 / 没出生为 null）
func get_boss() -> Zombie:
	if _boss != null and is_instance_valid(_boss) and _boss.is_alive():
		return _boss
	return null


func health() -> int:
	var zombie := get_boss()
	return zombie.get_health() if zombie != null else 0


## 血量上限（HUD 画比例用）
func max_health() -> int:
	var zombie := get_boss()
	return zombie.get_max_health() if zombie != null else 0


## 组件用的服务表（只给 Callable，组件不认识本类）
func services() -> Dictionary:
	return {
		&"has_plants": Callable(self, "has_plants"),
		&"squish_plants": Callable(self, "squish_plants"),
		&"spawn_zombie": Callable(self, "spawn_zombie"),
		&"spawn_bungee": Callable(self, "spawn_bungee"),
		&"spawn_ball": Callable(self, "spawn_ball"),
		&"kill_all": Callable(self, "burn_all_except_boss"),
		&"kill_balls": Callable(self, "destroy_balls"),
		&"boss_explosion": Callable(self, "boss_explosion"),
		&"boss_small_explosion": Callable(self, "boss_small_explosion"),
		&"boss_shake": Callable(self, "boss_shake"),
		&"boss_defeated": Callable(self, "notify_defeated"),
	}


## 僵王是不是正在砸车（原版 `ZombiePhase::PHASE_BOSS_DROP_RV`）
##
## 5-10 的传送带在砸车那一拍把花盆权重顶到 500（原版 `Challenge::UpdateConveyorBelt()`），
## 让玩家先补一波盆再挨砸。
func is_dropping_rv() -> bool:
	var zombie := get_boss()
	if zombie == null or zombie.boss == null:
		return false
	return zombie.boss.get_phase() == ZombieBossComponent.Phase.RV


## 场上空花盆数（格子里只有花盆一株；5-10 传送带调权重用）
func count_empty_flower_pots() -> int:
	var count := 0
	for plant: Plant in manager.get_plants():
		if plant != null and is_instance_valid(plant) and plant.is_alive() \
				and plant.id == &"pvz:flower_pot" \
				and manager.get_plants_at(plant.lane, plant.col).size() == 1:
			count += 1
	return count


## 一段矩形范围内还有没有活植物（原版 `BossCanStompRow()` 的 `HasPlant`）
func has_plants(lane_from: int, lane_to: int, col_from: int, col_to: int) -> bool:
	for lane in range(lane_from, lane_to + 1):
		for col in range(col_from, col_to + 1):
			for plant: Plant in manager.get_plants_at(lane, col):
				if is_instance_valid(plant) and plant.is_alive():
					return true
	return false


## 踩踏 / 砸车：把矩形范围内的植物连带花盆一起压死
func squish_plants(lane_from: int, lane_to: int, col_from: int, col_to: int) -> void:
	for lane in range(lane_from, lane_to + 1):
		for col in range(col_from, col_to + 1):
			for plant: Plant in manager.get_plants_at(lane, col):
				if is_instance_valid(plant) and plant.is_alive():
					plant.die()


## 召唤：落点固定 `x`（原版 `mPosX = 600`），走召唤通道（不随机错开、计入存活表）
func spawn_zombie(zombie_id: StringName, lane: int, x: float) -> Zombie:
	return manager.spawn_summoned_zombie(zombie_id, lane, Vector2(x, 0.0))


## 蹦极：三只分别吊到 `col` / `col+1` / `col+2`，每只在这一列里按原版权重挑格
## （原版 `BossBungeeSpawn()` → `PickBungeeZombieTarget(mTargetCol + i)`，行不固定）
##
## 僵王投放的蹦极起始高度只有 30 px（原版 `mAltitude = mPosY - 30`，8 px/tick 落，约 4 tick），
## 不是波次蹦极从 600 px 吊下来的那套。
func spawn_bungee(col: int) -> Zombie:
	var cell := manager.pick_bungee_target([], col)
	if cell.x < 0:
		cell = Vector2i(col, manager.get_spawn_rng().randi_range(0, maxi(manager.get_row_count() - 1, 0)))
	var row := cell.y
	var zombie := ZombieRegistry.create_zombie(manager.registries, &"pvz:bungee")
	if zombie == null or zombie.bungee == null:
		return null
	zombie.set_shadow_night(manager.is_night_stage())
	zombie.from_wave = 0
	zombie.set_cell(row)
	zombie.bungee.target_cell = cell
	zombie.bungee.start_height = BUNGEE_START_HEIGHT
	zombie.bungee.dive_seconds = BUNGEE_START_HEIGHT / BUNGEE_DROP_SPEED
	var x := 700.0
	var map := manager.get_map()
	var y := float(row) * 100.0
	if map != null:
		y = map.get_zombie_y(x, row)
	zombie.position = Vector2(x, y)
	manager.attach_zombie(zombie)
	return zombie


## 吐球：火 / 冰各半由组件决定，这里只管建球、摆起点。
## 原版 `BossHeadSpit()` 先 `ReanimationDie()` 旧球，所以这里也先收掉上一颗
func spawn_ball(fire: bool, lane: int) -> BossBall:
	if lane < 0 or lane >= manager.get_row_count():
		return null
	destroy_balls()
	var ball := BossBall.new()
	ball.setup(fire, lane)
	ball.squish_service = Callable(self, "squish_plants_at_ball")
	var map := manager.get_map()
	ball.row_map = map
	var y := float(lane) * 100.0
	if map != null:
		y = map.get_zombie_y(BALL_X, lane)
	ball.position = Vector2(BALL_X, y + BALL_Y_OFFSET)
	manager.get_battlefield().add_child(ball)
	_ball = ball
	return ball


## 销毁场上那颗球（原版 `BossHeadSpit()` / `BossStartDeath()` / `BossDie()` 都做这一步）
func destroy_balls() -> void:
	if _ball != null and is_instance_valid(_ball):
		_ball.queue_free()
	_ball = null


## 火 / 冰球压植物：球心与本行植物框中心横向差 ≤ `BossBall.SQUISH_HALF_WIDTH`
##
## 顺带照原版 `UpdateBossFireball()` 压推车：同一行、`mPosX > aPosX && mPosX < aPosX + 50`
## 的车直接 `SquishMower()`（屋顶买了清洁车才会有车，没车时这段是空转）。
func squish_plants_at_ball(lane: int, x: float) -> void:
	for plant: Plant in manager.get_plants():
		if not is_instance_valid(plant) or not plant.is_alive() or plant.lane != lane:
			continue
		var rect := plant.get_collision_rect()
		if absf(rect.get_center().x - x) <= BossBall.SQUISH_HALF_WIDTH \
				and x >= rect.position.x - 20.0 and x <= rect.position.x + rect.size.x + 20.0:
			plant.die()
	var mower := manager.get_mower_for_lane(lane)
	if mower != null and is_instance_valid(mower) \
			and mower.position.x > x and mower.position.x < x + 50.0:
		mower.squish_by_ball()


## 开死亡演出时清场（原版 `BossStartDeath()` 烧掉除自己以外的所有僵尸）
func burn_all_except_boss() -> void:
	## 复制一份再遍历：`die()` 会走 `_zombies` 的摘除回调，直接遍历会漏掉后面的
	for zombie: Zombie in manager.get_zombies().duplicate():
		if zombie == _boss or not is_instance_valid(zombie) or not zombie.is_alive():
			continue
		zombie.die(DeathMethods.ASH)


## 开死亡演出那一发（原版 `BossStartDeath()`）：爆炸粒子压在最上层，同时爆炸声 + 僵尸喊叫
func boss_explosion() -> void:
	BossParticles.explode(manager.get_battlefield(), BossParticles.EXPLOSION_AT)
	SoundManager.play_sfx_with_pool(AssetRegistry.get_audio(EXPLOSION_SOUND))
	SoundManager.play_sfx_with_pool(AssetRegistry.get_audio(DEATH_FOLEY))


## 死亡动画里的小爆炸（原版 `PlayDeathAnim()` 的僵王分支：8 个定时点各放一发，
## 位置随机撒在 `(600~750, 50~300)`，渲染层同样压顶）
func boss_small_explosion() -> void:
	var battlefield := manager.get_battlefield()
	if battlefield == null:
		return
	var rng := manager.get_spawn_rng()
	var at := Vector2(rng.randf_range(600.0, 750.0), rng.randf_range(50.0, 300.0))
	BossParticles.explode(battlefield, at)
	SoundManager.play_sfx_with_pool(AssetRegistry.get_audio(SMALL_EXPLOSION_SOUND))


## 原版 `Board::ShakeBoard(1, n)`：落地 / 砸车 / 死亡收尾的抖屏
func boss_shake() -> void:
	var source: Node = _boss if _boss != null and is_instance_valid(_boss) else null
	if source == null:
		source = manager.get_battlefield()
	if source == null or not source.is_inside_tree():
		return
	var camera := source.get_viewport().get_camera_2d() as BattleCamera
	if camera != null:
		camera.shake(Vector2(2.0, -3.0), 0.2)


## 头收回完毕：本关判胜（胜负不再看波次）
func notify_defeated() -> void:
	finish_flow()
