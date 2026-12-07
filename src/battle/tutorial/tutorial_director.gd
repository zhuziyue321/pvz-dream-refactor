class_name TutorialDirector
extends BattleMode
## 教程（1-1 / 1-2 / 1-5）的提示条、箭头、草皮闪烁与「走到了第几步」计数。
##
## 这些只有首周目那几关会用到：原版把它们塞在 `Board` 里（`TutorialArrowShow` /
## `mTutorialState` / `DrawBackdrop` 的草皮闪烁），本地按项目规范搬出本体 ——
## 通用战斗界面只留一行 `_tutorial.xxx()` 的转发，关卡脚本照旧调宿主同名方法。
##
## 计数口径（`get_progress()` 的 kind 与 `BattleEventWaitAction.Kind` 同序）：
##   0 = 捡卡，1 = 种植物，2 = 收阳光，3 = 阳光余额，4 = 拿铲子，5 = 铲植物，6 = 铲光草坪，
##   7 = 场上有没有僵尸。

const ADVICE_SCENE := "res://src/battle/tutorial/tutorial_advice.tscn"
## 「指植物」的箭头落点（原版 `TutorialArrowShow(plantX, plantY - 46)`）
const PLANT_ARROW_HEAD_OFFSET := Vector2(0.0, -46.0)

var advice: TutorialAdvice = null

var _target := 0
var _plant_id: StringName = &""
var _sun: Sun = null
## 教程「种草」闪烁期是否开着（开着 + 手里拿着教程那张卡 → 草皮一明一暗）
var _sod_phase := false
var _packet_plant_id: StringName = &""
var _taken_cards: Dictionary = {}
var _sun_collects := 0
var _shovel_takes := 0
var _dug_plants := 0
var _last_sun := -1


## 装配 + 挂到 Overlay 上（HUD 之上，控件自己吃 IGNORE，不挡草坪点击）
func mount(overlay: Control) -> bool:
	if overlay == null:
		Log.error("教程导演：Overlay 为空，提示条没有装上")
		return false
	var instance := AssetRegistry.instantiate(ADVICE_SCENE)
	advice = instance as TutorialAdvice
	if advice == null:
		Log.error("教程导演：提示条场景实例化失败（%s）" % ADVICE_SCENE)
		if instance != null:
			instance.free()
		return false
	overlay.add_child(advice)
	## 计数全靠这几条事件：拿卡 / 用卡 / 阳光余额 / 植物离场（只认铲子那一路）
	if ModLoader.events != null:
		ModLoader.events.subscribe(CoreEvents.CARD_SELECTED, _on_card_taken, 0, self)
		ModLoader.events.subscribe(CoreEvents.CARD_USED, _on_card_used, 0, self)
		ModLoader.events.subscribe(CoreEvents.BATTLE_SUN_CHANGED, _on_sun_changed, 0, self)
	if manager != null:
		manager.plant_removed.connect(_on_plant_removed)
	set_process(true)
	return true


func _exit_tree() -> void:
	if ModLoader.events != null:
		ModLoader.events.unsubscribe_owner(self)
	if manager != null and is_instance_valid(manager) \
			and manager.plant_removed.is_connected(_on_plant_removed):
		manager.plant_removed.disconnect(_on_plant_removed)


func _process(_delta: float) -> void:
	update_arrow()
	update_sod_flash()


#region 台词 / 提示
## 提示条显示一句台词（空串 = 收起）
func show_advice(text: String) -> void:
	if advice != null and is_instance_valid(advice):
		advice.show_advice(text)


## 底部小提示条（原版 `MESSAGE_STYLE_HINT_FAST`）：5 秒后自己收起，不占流程
func show_fast_hint(text: String) -> void:
	if advice != null and is_instance_valid(advice):
		advice.show_fast_hint(text)
#endregion


#region 箭头
## 箭头指向：0 = 收起，1 = 卡槽里的植物卡，2 = 场上的阳光，3 = 卡槽右边的铲子，
## 4 = 一块能种 `plant_id` 的草地（格心），5 = 草坪上第一株活着的植物
##
## 指向某张卡时同时让那张卡按原版 `SeedPacket::Draw()` 的 PICK_UP 状态闪
## （`GetFlashingColor(mMainCounter, 75)`）；箭头移开 / 收起即停。
func point_at(target: int, plant_id: StringName) -> void:
	_target = target
	_plant_id = plant_id
	if target == 0:
		_sun = null
		if advice != null and is_instance_valid(advice):
			advice.hide_pointer()
	if target == 1:
		_packet_plant_id = plant_id
	var hud := _hud()
	if hud != null:
		hud.set_tutorial_flash(plant_id if target == 1 else &"")
		## 指到铲子时同时让铲子图标按原版 `GetFlashingColor()` 闪
		## （`mChallengeState == 15` 那一段，见 `Board::DrawShovel()`）
		hud.set_shovel_flashing(target == 3)
	if target != 0:
		update_arrow()


## 教程专属：按关卡给的落点掉一颗阳光，顺便记下箭头要跟的那颗
func spawn_sun(position: Vector2, value: int) -> void:
	var spawner := _sun_spawner()
	if spawner == null:
		return
	_sun = spawner.spawn_tutorial(position, value)


## 每帧重算箭头落点：卡槽栏会滑入 / 窗口会改尺寸、阳光会掉下来，所以要跟着走
func update_arrow() -> void:
	if advice == null or not is_instance_valid(advice):
		return
	match _target:
		1:
			var rect := _card_rect(_plant_id)
			if rect.size.x <= 0.0:
				return
			## 原版箭头系统原点 = 种子包左上角（`TutorialArrowShow(mSeedBank->mX + packet.mX, ...)`）
			advice.point_at_seed_packet(_to_advice(rect.position))
		2:
			if _sun == null or not is_instance_valid(_sun):
				return
			## 阳光在世界画布上（受相机平移），先换成屏幕位置再进提示条
			advice.point_at_sun(_to_advice(_sun.get_global_transform_with_canvas().origin))
		3:
			var hud := _hud()
			if hud == null:
				return
			## 铲子：原版 `TutorialArrowShow(shovelRect.x + w/2 - 25, shovelRect.y + h - 65)`
			var shovel := hud.get_shovel_rect()
			if shovel.size.x <= 0.0:
				return
			var origin := Vector2(shovel.position.x + shovel.size.x * 0.5 - 25.0,
				shovel.position.y + shovel.size.y - 65.0)
			advice.point_at_shovel(_to_advice(origin))
		4:
			## 草地上能种这一格：每帧重找（玩家把格子占了就自动换一块）
			var point := _lawn_screen_point(_plant_id)
			if point.x < 0.0:
				return
			advice.point_at_point(_to_advice(point))
		5:
			var plant := _first_plant()
			if plant == null or not is_instance_valid(plant):
				return
			advice.point_at_point(_to_advice(
				plant.get_global_transform_with_canvas().origin + PLANT_ARROW_HEAD_OFFSET))


## 屏幕坐标 → 提示条控件的局部坐标
##
## `Control` 没有 `Node2D` 的 `to_local()`；卡槽在 `HudLayer`、提示条在 `UILayer`、阳光在
## 默认画布（带相机变换），三者坐标系互不相干。调用方各自先换成屏幕坐标（卡槽层没有变换，
## `get_global_rect()` 就是屏幕坐标），这里再用「含画布变换的全局变换」求逆落进提示条自己那儿。
func _to_advice(screen_point: Vector2) -> Vector2:
	if advice == null or not is_instance_valid(advice):
		return screen_point
	return advice.get_global_transform_with_canvas().affine_inverse() * screen_point


## 某张植物卡在屏幕上的矩形；卡槽栏还没建 / 没有这张卡返回空矩形
func _card_rect(plant_id: StringName) -> Rect2:
	var hud := _hud()
	return hud.get_card_rect(plant_id) if hud != null else Rect2()


## 「指草地」这一支：找一块能种下 [param plant_id] 的格子，返回格心的屏幕坐标；
## 找不到返回 (-1, -1)。挑格顺序照原版教程的观感：先中间几行、再从第 3 列往两边铺。
func _lawn_screen_point(plant_id: StringName) -> Vector2:
	if manager == null:
		return Vector2(-1.0, -1.0)
	var map := manager.get_map()
	if map == null:
		return Vector2(-1.0, -1.0)
	var rows := manager.get_row_count()
	for lane: int in [2, 1, 3, 0, 4]:
		if lane < 0 or lane >= rows or not map.can_use_row(lane):
			continue
		for col: int in [2, 1, 3, 0, 4, 5, 6, 7, 8]:
			if col < 0 or col >= BattleManager.PLANT_COLUMNS:
				continue
			if manager.get_plant_at(lane, col) != null:
				continue
			if not _is_cell_plantable(lane, plant_id):
				continue
			return map.get_global_transform_with_canvas() * map.get_cell_center(col, lane)
	return Vector2(-1.0, -1.0)


## 这一格能不能种下这种植物（只判地形能不能容它，不判阳光 / 冷却）
func _is_cell_plantable(lane: int, plant_id: StringName) -> bool:
	if plant_id == &"" or manager == null:
		return true
	var def := PlantRegistry.find(ModLoader.registries, plant_id)
	if def == null:
		return true
	var map := manager.get_map()
	if map == null:
		return true
	## 水生植物只有泳池行放得下
	return not def.is_aquatic() or map.is_pool_row(lane)


## 草坪上第一株还活着的植物（「指植物」用；没有返回 null）
func _first_plant() -> Plant:
	if manager == null:
		return null
	for plant: Plant in manager.get_plants():
		if plant != null and is_instance_valid(plant):
			return plant
	return null
#endregion


#region 草皮闪烁
## 教程「种草」闪烁期开 / 关：这一段里**只要手里拿着教程那张卡**，草皮就一明一暗
##
## 对应原版 `SeedPacket::MouseDown` → `SetTutorialState(TUTORIAL_LEVEL_1_PLANT_PEASHOOTER)`
## 进这个状态（`Board::DrawBackdrop()` 开始把草皮按 `GetFlashingColor()` 再画一遍），
## 种下 / 把卡放回 / 教程结束离开这个状态就停。
func set_sod_flash(active: bool) -> void:
	_sod_phase = active
	update_sod_flash()


## 每帧与开关时都调一次：手里拿着教程那张卡 → 草皮闪
func update_sod_flash() -> void:
	var map := manager.get_map() if manager != null else null
	if map == null or not is_instance_valid(map):
		return
	map.set_sod_flash(_sod_phase and _is_holding_card())


func _is_holding_card() -> bool:
	var seed_bank := _seed_bank()
	if _packet_plant_id == &"" or seed_bank == null:
		return false
	var card := seed_bank.get_card(seed_bank.selected_index)
	return card != null and card.plant_id == _packet_plant_id
#endregion


#region 进度计数
## 教程等待条件的唯一数据源；返回 `{"count": n}` 或 `{"value": n}`
func get_progress(kind: int, plant_id: StringName) -> Dictionary:
	match kind:
		0:
			var taken := 0
			if plant_id == &"":
				for value: int in _taken_cards.values():
					taken += value
			else:
				taken = int(_taken_cards.get(plant_id, 0))
			## 玩家手快「拿卡 → 种下」连着点完时，种下也算捡过卡
			return {"count": maxi(taken, _count_plants(plant_id))}
		1:
			return {"count": _count_plants(plant_id)}
		2:
			return {"count": _sun_collects}
		3:
			var seed_bank := _seed_bank()
			return {"value": seed_bank.sun if seed_bank != null else 0}
		4:
			return {"count": _shovel_takes}
		5:
			return {"count": _dug_plants}
		6:
			return {"count": 1 if _count_plants(&"") == 0 else 0}
		7:
			## 场上还站着几只僵尸（`wait_zombie_appear()` 只看「有没有」）
			return {"count": _count_zombies()}
	return {}


## 拿铲子计数（1-5 铲子教学）；由宿主在 `take_shovel()` 那一拍调
func note_shovel_taken() -> void:
	_shovel_takes += 1


func _count_plants(plant_id: StringName) -> int:
	if manager == null:
		return 0
	var count := 0
	for plant: Plant in manager.get_plants():
		if plant == null or not is_instance_valid(plant):
			continue
		if plant_id == &"" or plant.id == plant_id:
			count += 1
	return count


func _count_zombies() -> int:
	if manager == null:
		return 0
	var count := 0
	for zombie: Zombie in manager.get_zombies():
		if zombie != null and is_instance_valid(zombie):
			count += 1
	return count


## 只有「被铲掉」的植物才算（被吃 / 被炸不算，原版也只看铲子那一路）
func _on_plant_removed(plant: Plant) -> void:
	if plant != null and plant.death_cause == &"shovel":
		_dug_plants += 1


func _on_card_taken(payload: Dictionary) -> void:
	var id := StringName(payload.get("card_id", &""))
	_taken_cards[id] = int(_taken_cards.get(id, 0)) + 1
	## 原版拿起种子包就离开 PICK_UP 状态（`SeedPacket::MouseDown` →
	## `SetTutorialState(TUTORIAL_LEVEL_1_PLANT_PEASHOOTER)` → `TutorialArrowRemove()`）
	if _target == 1 and id == _plant_id:
		point_at(0, &"")


func _on_card_used(payload: Dictionary) -> void:
	var id := StringName(payload.get("card_id", &""))
	_taken_cards[id] = maxi(int(_taken_cards.get(id, 0)), 1)


func _on_sun_changed(payload: Dictionary) -> void:
	var value := int(payload.get("value", 0))
	if _last_sun >= 0 and value > _last_sun:
		_sun_collects += 1
	_last_sun = value
#endregion


#region 宿主引用
func _hud() -> BattleHud:
	return host.get_battle_hud() if host != null and host.has_method("get_battle_hud") else null


func _seed_bank() -> SeedBank:
	return host.get_seed_bank() if host != null and host.has_method("get_seed_bank") else null


func _sun_spawner() -> SkySunSpawner:
	return host.get_sun_spawner() if host != null and host.has_method("get_sun_spawner") else null
#endregion
