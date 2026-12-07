class_name ZombiePreview
extends Node2D
## 开场「展示僵尸」：照 `../stabledecompile-master/Lawn/CutScene.cpp` 的
## `PlaceStreetZombies()` / `FindAndPlaceZombie()` / `FindPlaceForStreetZombies()` /
## `CanZombieGoInGridSpot()` / `PlaceAZombie()` 把本关出怪表摆到街道上。
##
## 数据：`ZombieSpawner` 开场预生成的整关出怪表（= 原版 `mZombiesInWave`），
## 不是「关卡允许表」也不是「只摆 3 只」：
##   · 统计每种僵尸的实际数量，按预览容量（10 / 小鬼关 15 / 浓雾·迷你 boss 18）折算预览只数；
##   · 旗帜 / 雪人 / 雪橇按原版规则跳过（雪橇只在雪橇小游戏里预览，本作还没接模式）；
##   · 泳池关只要出过普僵 / 铁桶，就补 1 只鸭子救生圈（原版 `ZOMBIE_DUCKY_TUBE`）。
##
## 摆法：5x5 街道格子；2x2 巨人先占位、冰车只能落在最右列、蹦极固定 (0,0)；
## 落点含原版随机抖动、屋顶 / 冰车 / 冰橇 / 蹦极 / 气球特例；渲染顺序照
## `mRenderOrder = (gridX % 2) * 2 + gridY * 4`。
##
## 比例适配（本作 1066x600 16:9 视口）：
## 原版镜头右移后看到的棋盘范围是 380..1180（宽 800），本作同样的停靠点看到
## 114..1180（宽 1066）。所以把**原版可见画面按宽度等比铺到本作可见画面**：
##   x' = 本作可见左沿 + (x - 380) * (视口宽 / 800)，y' = y * (视口高 / 600)
## 街道 / 屋顶 / 蹦极 / 冰橇相对背景的位置都不变，只是把 4:3 的横向构图拉到 16:9
## （街道格间距 30 也一起放大，和原版一样允许右侧僵尸被屏幕右沿裁掉一点）。
## 僵尸本体尺寸不变 —— 必须和场上真僵尸一样大。
##
## 与原版的差异：
##   · 冰橇预览的 3 名「同车僵尸」没建（本作连雪橇小游戏都没有，这条分支走不到）；
##   · 蹦极只播 `drop` 动画，原版的上下浮动高度（`PHASE_BUNGEE_CUTSCENE`）未移植；
##   · 僵尸不参与战斗：只建 `ZombieAnimator` + 影子；动作照原版 `Zombie::LoadReanim()`
##     的 `!IsOnBoard()` 分支播 `idle2` / `idle`（棋盘上的僵尸才播 walk，预览不是）。

## 街道格 5x5（原版 `bool aZombieGrid[5][5]`）
const GRID_SIZE := 5
## 原版 `STREET_ZOMBIE_START_X` / `STREET_ZOMBIE_GRID_SIZE_X`（控制台口径）
const ORIGIN_X := 1030.0
const STEP_X := 30.0
## 原版 `STREET_ZOMBIE_START_Y` / `STREET_ZOMBIE_GRID_SIZE_Y`
const ORIGIN_Y := 70.0
const STEP_Y := 90.0
## 奇数列下移 30（原版 `if (theGridX % 2 == 1) mPosY += 30`）
const ODD_COLUMN_Y := 30.0
## 屋顶口径（`STREET_ZOMBIE_ROOF_START_X` / `STREET_ZOMBIE_ROOF_OFFSET`）
const ROOF_START_X := 900.0
const ROOF_OFFSET := 30.0
## 原版 `WIDESCREEN_OFFSETX = -240`：蹦极 x = gridX * 50 + 950 - (-240) / 2
const WIDESCREEN_OFFSET_X := -240.0
## 冰橇落点（原版写死）
const BOBSLED_POS := Vector2(1105.0, 480.0)
## 蹦极落 y（原版写死）
const BUNGEE_Y := 50.0

## 比例适配：原版镜头右移后的可见棋盘范围（`BOARD_IMAGE_WIDTH_OFFSET - BOARD_WIDTH = 380` 起，
## 宽 800）；本作按宽度等比映射到实际视口
const ORIGINAL_VIEW_LEFT := 380.0
const ORIGINAL_VIEW_WIDTH := 800.0

## 预览容量（原版 `aPreviewCapacity`）
const CAPACITY := 10
const CAPACITY_LITTLE_TROUBLE := 15
const CAPACITY_BIG := 18
## 触发大容量的关卡（`IsLittleTroubleLevel` / `IsStormyNightLevel` / `IsBungeeBlitzLevel`）
const LITTLE_TROUBLE_LEVEL := 25
const STORMY_NIGHT_LEVEL := 40
const BUNGEE_BLITZ_LEVEL := 45
const FINAL_BOSS_LEVEL := 50
## 2x2 大僵尸（原版 `Is2x2Zombie`）
const BIG_ZOMBIE_IDS: Array[StringName] = [&"pvz:gargantuar", &"pvz:redeye_gargantuar"]

const ZOMBIE_FLAG := &"pvz:flag"
const ZOMBIE_YETI := &"pvz:yeti"
const ZOMBIE_BOBSLED := &"pvz:bobsled"
const ZOMBIE_ZAMBONI := &"pvz:zamboni"
const ZOMBIE_BUNGEE := &"pvz:bungee"
const ZOMBIE_BALLOON := &"pvz:balloon"
const ZOMBIE_POLE_VAULTER := &"pvz:pole_vaulter"
const ZOMBIE_DUCKY_TUBE := &"pvz:ducky_tube"
## 泳池关「有普僵 / 铁桶就补鸭子圈」的判据（原版 NORMAL / PEA_HEAD / PAIL；本作没有豌豆头）
const DUCKY_TRIGGER_IDS: Array[StringName] = [&"pvz:normal", &"pvz:bucket"]

## 预览动作（原版 `Zombie::LoadReanim()` 的 `!IsOnBoard()` 分支）
##
## 不在棋盘上的僵尸（预览 `fromWave = -2`）**不播走路**：75% 播 `idle2`（12~24 fps），
## 否则播 `idle`（12~18 fps），并且把 `mAnimTime` 随机丢到 0~0.99 秒（相位错开）。
## R2GA 动画按 reanim 12 fps 生成，播放倍率 = 帧率 / 12。
const REANIM_FPS := 12.0
const IDLE2_FPS := Vector2(12.0, 24.0)
const IDLE_FPS := Vector2(12.0, 18.0)
const START_PHASE_MAX := 0.99
## `ZombieInitialize()` 在 `LoadReanim()` 之后覆盖动作 / 帧率的类型（预览会走到非棋盘分支）
## 形如 `id: [动作后缀, 帧率]`；冰车只有 `drive`，蹦极无条件 `drop` @24，投石车非棋盘 `idle` @8。
const PREVIEW_OVERRIDES := {
	&"pvz:zomboni": [&"drive", 12.0],
	&"pvz:bungee": [&"drop", 24.0],
	&"pvz:catapult": [&"idle", 8.0],
}

## 本场管理器（取注册表 / 地图 / 关卡参数）
var _manager: BattleManager = null
## 镜头停靠点（比例适配算可见街道带用）
var _camera: BattleCamera = null
## 当前视口尺寸（画布坐标，1066x600）
var _view_size := Vector2(1066.0, 600.0)
## 本作镜头右移后可见画面左沿（棋盘坐标），即原版 380 映射到的位置
var _view_left := 0.0
## 横向缩放：视口宽 / 原版 800
var _scale_x := 1.0
## 纵向缩放：视口高 / 原版 600（keep_height 下恒为 1）
var _scale_y := 1.0

var _rng := RandomNumberGenerator.new()
## 每只预览僵尸的根节点（影子 + 动画），`clear()` 统一释放
var _roots: Array[Node2D] = []


## 接管一场战斗；`view_size` 传画布尺寸（`BattleScreen.size`）
func setup(manager: BattleManager, camera: BattleCamera, view_size: Vector2) -> bool:
	if manager == null or manager.get_map() == null:
		Log.error("僵尸预览：战斗管理器或地图为空，无法建立")
		return false
	_manager = manager
	_camera = camera
	_view_size = view_size
	_rng.randomize()
	return true


## 按整关出怪表摆预览；返回实际摆出的只数（0 = 本关没有可预览的僵尸）
func build(all_ids: Array[StringName]) -> int:
	clear()
	if _manager == null:
		return 0
	if _adventure_level() == FINAL_BOSS_LEVEL:
		return 0
	var summary := _count_types(all_ids)
	var total: int = summary["total"]
	var counts: Dictionary = summary["counts"]
	if total <= 0 or counts.is_empty():
		return 0
	_compute_layout()
	var capacity := _preview_capacity()
	var grid := _make_grid()
	var ordered := _ordered_ids(counts)
	## 原版先摆大体型（2x2 巨人 / 冰车），再摆其余
	for zombie_id: StringName in ordered:
		if _is_big(zombie_id) or zombie_id == ZOMBIE_ZAMBONI:
			_find_and_place(zombie_id, grid)
	for zombie_id: StringName in ordered:
		if _is_big(zombie_id) or zombie_id == ZOMBIE_ZAMBONI:
			continue
		var count: int = counts[zombie_id]
		var preview_count := clampi(int(float(count) * float(capacity) / float(total)), 1, count)
		for _i in range(preview_count):
			_find_and_place(zombie_id, grid)
	return _roots.size()


## 收掉所有预览僵尸
func clear() -> void:
	for root: Node2D in _roots:
		if is_instance_valid(root):
			root.queue_free()
	_roots.clear()


## 当前摆出的预览只数
func get_count() -> int:
	return _roots.size()


#region 统计 / 放置
## 统计出怪表里每种可预览僵尸的数量；返回 `{total, counts}`
##
## 照原版：旗帜 / 雪人（非浓雾）/ 雪橇（非雪橇小游戏）跳过且不计入 total；
## 蹦极 / 雪橇的种类计数封顶 1，但 total 仍按实际只数累加。
func _count_types(all_ids: Array[StringName]) -> Dictionary:
	var counts: Dictionary = {}
	var total := 0
	for zombie_id: StringName in all_ids:
		if zombie_id == ZOMBIE_FLAG:
			continue
		if zombie_id == ZOMBIE_YETI and not _is_stormy_night():
			continue
		if zombie_id == ZOMBIE_BOBSLED and not _is_bobsled_bonanza():
			continue
		counts[zombie_id] = int(counts.get(zombie_id, 0)) + 1
		if zombie_id == ZOMBIE_BUNGEE or zombie_id == ZOMBIE_BOBSLED:
			counts[zombie_id] = 1
		total += 1
	## 泳池关：出过普僵 / 铁桶就补一只鸭子圈（原版同序，且不计入 total）
	if _is_pool_stage() and _has_any(counts, DUCKY_TRIGGER_IDS):
		counts[ZOMBIE_DUCKY_TUBE] = 1
	return {"total": total, "counts": counts}


## 已登记顺序（= `ZombieData.ZOMBIES` 顺序，原版按 enum 顺序遍历）
func _ordered_ids(counts: Dictionary) -> Array[StringName]:
	var ordered: Array[StringName] = []
	if _manager.registries != null:
		for zombie_id: StringName in ZombieRegistry.get_registered_ids(_manager.registries):
			if counts.has(zombie_id):
				ordered.append(zombie_id)
	## 注册表里没有的（模组数据缺登记）退到最后，别让它们悄悄消失
	for zombie_id: StringName in counts.keys():
		if not ordered.has(zombie_id):
			ordered.append(zombie_id)
	return ordered


## 预览容量（原版 `aPreviewCapacity`）
func _preview_capacity() -> int:
	if _is_little_trouble():
		return CAPACITY_LITTLE_TROUBLE
	if _is_stormy_night() or ZombieWaves.is_mini_boss_level(_adventure_level()):
		return CAPACITY_BIG
	return CAPACITY


## 找一个能站这只僵尸的街道格并落位（原版 `FindAndPlaceZombie()`）
func _find_and_place(zombie_id: StringName, grid: Array) -> void:
	var cell := _find_place(zombie_id, grid)
	if zombie_id != ZOMBIE_BUNGEE:
		grid[cell.x][cell.y] = true
	if _is_big(zombie_id):
		grid[cell.x - 1][cell.y] = true
		grid[cell.x][cell.y - 1] = true
		grid[cell.x - 1][cell.y - 1] = true
	_place(zombie_id, cell.x, cell.y)
	## 蹦极狂欢：同一行再补两只（原版 `IsBungeeBlitzLevel()`）
	if zombie_id == ZOMBIE_BUNGEE and _adventure_level() == BUNGEE_BLITZ_LEVEL:
		_place(ZOMBIE_BUNGEE, 1, cell.y)
		_place(ZOMBIE_BUNGEE, 2, cell.y)


## 找空位（原版 `FindPlaceForStreetZombies()`）：蹦极固定 (0,0)，其余在合法格里等权抽
func _find_place(zombie_id: StringName, grid: Array) -> Vector2i:
	if zombie_id == ZOMBIE_BUNGEE:
		return Vector2i.ZERO
	var picks: Array[Vector2i] = []
	for grid_x in range(GRID_SIZE):
		for grid_y in range(GRID_SIZE):
			if _can_go_in_grid_spot(zombie_id, grid_x, grid_y, grid):
				picks.append(Vector2i(grid_x, grid_y))
	if picks.is_empty():
		## 原版 `TodTrace("No place for street zombie!!")` + 回落到 (2,2)
		return Vector2i(2, 2)
	return picks[_rng.randi_range(0, picks.size() - 1)]


## 这一格放不放得下（原版 `CanZombieGoInGridSpot()`，逐条照抄）
func _can_go_in_grid_spot(zombie_id: StringName, grid_x: int, grid_y: int,
		grid: Array) -> bool:
	if grid[grid_x][grid_y]:
		return false
	if _is_big(zombie_id):
		if grid_x == 0 or grid_y == 0:
			return false
		if grid[grid_x - 1][grid_y] or grid[grid_x][grid_y - 1] \
				or grid[grid_x - 1][grid_y - 1]:
			return false
	if grid_x == GRID_SIZE - 1:
		if grid_y == 0:
			return false
	else:
		if zombie_id == ZOMBIE_ZAMBONI:
			return false
		if grid_x == 0 and _is_pool_stage():
			return false
	if _is_roof_stage() and grid_x == 0 and grid_y == 0:
		return false
	if grid_x == GRID_SIZE - 1 and _is_fog_stage() and zombie_id == ZOMBIE_BALLOON:
		return false
	if _is_big(zombie_id) or zombie_id == ZOMBIE_ZAMBONI \
			or zombie_id == ZOMBIE_BOBSLED or zombie_id == ZOMBIE_POLE_VAULTER:
		if grid_x == 0:
			return false
		if grid_x == 1 and (_is_pool_stage() or grid_y == 0):
			return false
	return true


## 落一只（原版 `PlaceAZombie()`）：原版坐标先算完，再经 `_project()` 做比例适配
func _place(zombie_id: StringName, grid_x: int, grid_y: int) -> void:
	var x := float(grid_x) * STEP_X + (ROOF_START_X if _is_roof_stage() else ORIGIN_X)
	var y := float(grid_y) * STEP_Y + ORIGIN_Y
	if grid_x % 2 == 1:
		y += ODD_COLUMN_Y
	if _is_roof_stage():
		y -= float(grid_y * 2 - grid_x * 7) + ROOF_OFFSET
		x -= 5.0
	var order := (grid_x % 2) * 2 + grid_y * 4
	if zombie_id == ZOMBIE_ZAMBONI:
		y -= 10.0
		x -= 30.0
	elif _is_little_trouble():
		y += float(_rand(50) - 25)
		x += float(_rand(50) - 25)
	elif _is_big(zombie_id):
		x += float(_rand(15) - 20)
	elif grid_y == GRID_SIZE - 1 and _can_show_almanac():
		x += float(_rand(15))
	else:
		y += float(_rand(15))
		x += float(_rand(15))
	if zombie_id == ZOMBIE_BUNGEE:
		order = -1
		x = float(grid_x) * 50.0 + 950.0 - WIDESCREEN_OFFSET_X / 2.0
		y = BUNGEE_Y
	elif zombie_id == ZOMBIE_BOBSLED:
		order = 1000
		x = BOBSLED_POS.x
		y = BOBSLED_POS.y
	elif zombie_id == ZOMBIE_BALLOON:
		y -= 30.0
	_spawn(zombie_id, _project(Vector2(x, y)), order)


## 比例适配：原版可见画面坐标 → 本作可见画面坐标
##
## x 按「本作可见左沿 + (原版 x - 380) * 视口宽 / 800」铺开；y 按视口高 / 600 缩放。
func _project(original: Vector2) -> Vector2:
	return Vector2(_view_left + (original.x - ORIGINAL_VIEW_LEFT) * _scale_x,
		original.y * _scale_y)


## 算映射：原版镜头停靠点看到的画面 → 本作镜头停靠点看到的画面
func _compute_layout() -> void:
	_view_left = 0.0
	if _camera != null:
		_view_left = _camera.get_look_zombie_position().x \
			- _manager.get_map().get_battle_origin().x
	_scale_x = _view_size.x / ORIGINAL_VIEW_WIDTH
	_scale_y = _view_size.y / BattleMap.BOARD_SIZE.y if BattleMap.BOARD_SIZE.y > 0.0 else 1.0


## 建空的 5x5 占用表（`grid[x][y]`）
func _make_grid() -> Array:
	var grid: Array = []
	for _x in range(GRID_SIZE):
		var column: Array[bool] = []
		column.resize(GRID_SIZE)
		column.fill(false)
		grid.append(column)
	return grid
#endregion


#region 建节点
## 建一只预览僵尸：影子 + 动画，挂在本层（坐标为棋盘坐标）
func _spawn(zombie_id: StringName, at: Vector2, order: int) -> void:
	if _manager.registries == null:
		Log.error("僵尸预览：注册表为空，%s 无法建立" % String(zombie_id))
		return
	var animator := ZombieRegistry.create_animator(_manager.registries, zombie_id)
	if animator == null:
		return
	var root := Node2D.new()
	root.name = "Preview_%s_%d" % [String(zombie_id).get_slice(":", 1), _roots.size()]
	root.position = at
	root.z_index = order
	## 小小大僵尸：预览里的僵尸也照场上缩到 0.5（原版预览建的是真 `Zombie`，同一个 `mScaleZombie`）
	var body_scale := _zombie_scale()
	## 影子先加：同层兄弟按子节点顺序绘制，影子要压在身体下面
	var profile := ShadowProfile.for_zombie(zombie_id)
	if profile != null and profile.visible:
		var shadow := ShadowSprite.new()
		shadow.name = &"Shadow"
		root.add_child(shadow)
		shadow.apply(profile)
		shadow.set_night(_is_night())
		if not is_equal_approx(body_scale, 1.0):
			shadow.set_scale_factor(profile.scale_factor * body_scale)
			shadow.set_shadow_offset(profile.offset + Vector2(20.0 * body_scale - 20.0, 0.0))
	root.add_child(animator)
	add_child(root)
	if not is_equal_approx(body_scale, 1.0):
		animator.set_draw_scale(body_scale)
	_play_preview_anim(animator)
	# 旗帜僵尸：预览里也得有旗杆（原版预览建的是真 `Zombie`，一样 `AttachReanim`）
	if animator.definition != null and animator.definition.has_flag_pole():
		animator.install_flag_pole()
	_roots.append(root)


## 预览僵尸的动作由原版 `LoadReanim()` 的 `!IsOnBoard()` 分支决定：
## 待机（`idle2` / `idle`）+ 随机帧率 + 随机相位。**不要统一播 walk** ——
## walk 是棋盘上（`IsOnBoard()`）僵尸的动作，预览僵尸站着不动，播 walk 会原地迈步。
func _play_preview_anim(animator: ZombieAnimator) -> void:
	var def := animator.definition
	if def == null:
		return
	var entry := _preview_anim(def)
	var anim_name: StringName = entry[0]
	if anim_name == &"":
		return
	animator.play(anim_name, true, float(entry[1]) / REANIM_FPS,
		_rng.randf_range(0.0, START_PHASE_MAX))


## 取预览动作与帧率：`[完整动画名, 帧率]`；空名 = 原版两种待机都没有（什么都不播）
func _preview_anim(def: ZombieDef) -> Array:
	var override: Array = PREVIEW_OVERRIDES.get(def.id, [])
	if not override.is_empty():
		return [StringName(def.reanim_name + "_" + String(override[0])), float(override[1])]
	if def.animations.has(&"idle2") and _rand(4) > 0:
		return [StringName(def.reanim_name + "_idle2"),
			_rng.randf_range(IDLE2_FPS.x, IDLE2_FPS.y)]
	if def.animations.has(&"idle"):
		return [StringName(def.reanim_name + "_idle"),
			_rng.randf_range(IDLE_FPS.x, IDLE_FPS.y)]
	## 舞王 / 小鬼这类没有 idle 的：按角色别名退到 moonwalk / land …
	return [def.get_animation_name(ZombieDef.ROLE_IDLE), REANIM_FPS]
#endregion


#region 关卡 / 场景判据
func _adventure_level() -> int:
	return _manager.level.adventure_level if _manager != null and _manager.level != null else 0


func _is_big(zombie_id: StringName) -> bool:
	return BIG_ZOMBIE_IDS.has(zombie_id)


func _has_any(counts: Dictionary, ids: Array[StringName]) -> bool:
	for zombie_id: StringName in ids:
		if int(counts.get(zombie_id, 0)) > 0:
			return true
	return false


func _is_night() -> bool:
	return _manager.get_map() != null and _manager.get_map().is_night()


func _is_pool_stage() -> bool:
	return _manager.get_map() != null and _manager.get_map().is_pool_stage()


func _is_roof_stage() -> bool:
	return _manager.get_map() != null and _manager.get_map().is_roof_stage()


func _is_fog_stage() -> bool:
	return _manager.get_map() != null and _manager.get_map().is_fog()


## 原版 `IsStormyNightLevel()`：冒险 4-10
func _is_stormy_night() -> bool:
	return _adventure_level() == STORMY_NIGHT_LEVEL


## 原版 `IsLittleTroubleLevel()`：冒险 3-5 / 迷你游戏「小小大僵尸」（关卡脚本写 `is_little_trouble`）
func _is_little_trouble() -> bool:
	if _manager != null and _manager.level != null and _manager.level.is_little_trouble:
		return true
	return _adventure_level() == LITTLE_TROUBLE_LEVEL


## 本关僵尸缩放（`BattleLevel.zombie_scale`）：预览与场上同一份口径
func _zombie_scale() -> float:
	if _manager != null and _manager.level != null:
		return maxf(_manager.level.zombie_scale, 0.01)
	return 1.0


## 原版 `GAMEMODE_CHALLENGE_BOBSLED_BONANZA`：本作还没接小游戏模式，冒险里一律 false
func _is_bobsled_bonanza() -> bool:
	return false


## 原版 `CanShowAlmanac()`：通关一轮或当前关卡 >= 15；本作图鉴常驻，按关卡进度判
func _can_show_almanac() -> bool:
	return _adventure_level() >= 15


## 原版 `Rand(n)`：0..n-1 的整数
func _rand(count: int) -> int:
	return _rng.randi_range(0, maxi(count - 1, 0))
#endregion
