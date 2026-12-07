extends RefCounted
class_name ZombieWaves
## 一关的**出怪表**：把原版 `Board::PickZombieWaves()` 的「一波」算法搬成纯数据计算。
##
## 本类不建节点、不认识地图与表现层，只回答「第 N 波该出哪些僵尸」；
## 实际放怪（挑行 / 入场偏移 / 入树）由 `ZombieSpawner` 做。
##
## **本关允许哪些僵尸由关卡脚本给**（`BattleLevel.allowed_zombies`，原版
## `gZombieAllowedLevels` 的 1~50 行已经拆进各自的关卡脚本）：
## 这样一关的出怪种类和它的波数 / 场景 / 流程一起写在同一个文件里，
## 改一关不用动全局表，模组关卡也不用「登记到第几关」。
##
## 与原版逐项对齐（`Lawn/Board.cpp` 的 `PickZombieWaves()` / `PickZombieType()` /
## `PutInMissingZombies()` / `GetIntroducedZombieType()`）：
##   · 每波点数：首周目 `wave / 3 + 1`；二周目（且不是 1-5）`wave * 2 / 5 + 1`；
##   · 旗帜波：先补 `min(点数, 8)` 只普僵 + 1 只旗帜僵尸，点数再 ×2.5；
##   · 关卡点数倍率（保龄球 / 小小大僵尸 ×4）乘在旗帜波之后**剩下的**点子上（原版同序）；
##   · 新登场僵尸：中间波与最后一波各一只（矿工 / 气球提前到第 7 波）；
##   · 最后一波：本关允许的类型里没出过的各补一只（`PutInMissingZombies()`）；
##   · 剩余点数按 `mPickWeight` 抽，抽不起就停（原版不拿普僵补余额）。
##
## 与原版的差异（都是因为本作还没接对应系统，写在这里免得重踩）：
##   · 割草机行保护（`mWaveRowGotLawnMowered`）没接 —— 选行在 `ZombieSpawner` 里均等随机；
##   · 时间顺序之外的模式差异走 `opts`：生存的点数按跨阶波号算、无限关不补最后一波；
##   · 4-10 的雪人、5-10 的僵王不进自然出怪（关卡脚本的允许列表里本来也没有）；
##   · 旗帜波判定与 `BattleFlow.is_flag_wave()` 同源（首周目不足 10 波整关一旗、1-1 无旗）。

## 原版 `MAX_ZOMBIES_IN_WAVE`：一波最多几只
const MAX_ZOMBIES_IN_WAVE := 50
## 原版 `aPlainZombiesNum = min(aZombiePoints, 8)`：旗帜波先补的普僵上限
const FLAG_WAVE_PLAIN_CAP := 8
## 原版旗帜波的点数倍率（`aZombiePoints *= 2.5f`）
const FLAG_WAVE_MULTIPLIER := 2.5
## 迷你 boss 关剩余点数倍率（原版 `IsMiniBossLevel()` 分支的 `aZombiePoints *= 3`）
const MINI_BOSS_MULTIPLIER := 3
## 原版 `mLevel == 50` 的终波额外放一只伽刚特尔
const FINAL_BOSS_LEVEL := 50
const FINAL_BOSS_ZOMBIE := &"pvz:gargantuar"
## 新登场僵尸「提前到第 7 波」的两类（原版 `ZOMBIE_DIGGER` / `ZOMBIE_BALLOON`）
const EARLY_INTRO_IDS: Array[StringName] = [&"pvz:digger", &"pvz:balloon"]
## 只能在水面出现的僵尸（原版 `Board::IsZombieTypePoolOnly()`）
const POOL_ONLY_IDS: Array[StringName] = [&"pvz:snorkel", &"pvz:dolphin_rider"]
## 能进泳池的僵尸（原版 `Zombie::ZombieTypeCanGoInPool()`；植物僵尸六种里窝瓜头不可入水）
const POOL_CAPABLE_IDS: Array[StringName] = [
	&"pvz:normal",
	&"pvz:flag",
	&"pvz:cone",
	&"pvz:bucket",
	&"pvz:snorkel",
	&"pvz:dolphin_rider",
	&"pvz:balloon",
	&"pvz:pea_head",
	&"pvz:wallnut_head",
	&"pvz:jalapeno_head",
	&"pvz:gatling_head",
	&"pvz:tallnut_head",
]
## 上不了屋顶坡道的僵尸（原版 `Zombie::ZombieTypeCanGoOnHighGround()`）
const ROOF_BLOCKED_IDS: Array[StringName] = [&"pvz:zomboni", &"pvz:bobsled"]


#region 波次计划
## 造一波的僵尸清单（不建实体）
##
## [param allowed] 本关允许的种类（关卡脚本的 `allowed_zombies`，已按登记顺序）；
## [param wave_number] 1 起（与 `BattleFlow.wave_started` 同口径）；
## [param is_flag] 用流程给的判定，保证出怪内容与进度条 / 大波提示一致；
## [param points_multiplier] 点数倍率（原版 `aZombiePoints *= 4` 的坚果保龄球等）；
## [param respect_first_wave] 随机抽怪是否看僵尸的 `first_wave`（挑战关允许列表直接全开）。
## [param opts] 特殊模式的附加项（都可不传）：
##   · `absolute_wave_index`：生存模式跨阶的 0 起波号（点数按它算，原版
##     `mSurvivalStage * 每阶波数 + aWave`）；
##   · `survival_points`：按生存的 `wave * 2 / 5 + 1` 算点数；
##   · `allow_missing_fill`：最后一波是否补齐没出过的类型（生存无限关不补）；
##   · `mini_boss`：迷你 boss 关的点数 ×3（关卡数据 `BattleLevel.is_mini_boss`）；
##   · `final_boss`：最后一波固定补一只巨人（关卡数据 `BattleLevel.is_final_boss`）。
static func build_wave(registries: ModRegistries, allowed: Array[StringName],
		adventure_level: int, round_index: int,
		wave_number: int, is_flag: bool, total_waves: int,
		rng: RandomNumberGenerator = null, points_multiplier: float = 1.0,
		respect_first_wave: bool = true, opts: Dictionary = {}) -> Array[StringName]:
	var generator := rng
	if generator == null:
		generator = RandomNumberGenerator.new()
		generator.randomize()
	var wave_index := maxi(wave_number - 1, 0)
	var absolute_index := int(opts.get("absolute_wave_index", -1))
	var points_index := absolute_index if absolute_index >= 0 else wave_index
	var points := base_wave_points(points_index, round_index, adventure_level,
		bool(opts.get("survival_points", false)))
	var ids: Array[StringName] = []

	## 旗帜波：普僵 + 旗帜僵尸（原版先写死这两批，再让剩余点数随机）
	## 植物僵尸两关是例外（`Board::InitZombieWaves()` 的 WAR_AND_PEAS 分支）：只乘 2.5，
	## 不补普僵、也不补旗帜僵尸（那两关本来就没有这两型）
	if is_flag:
		if bool(opts.get("flag_wave_plain", true)):
			var plain := mini(points, FLAG_WAVE_PLAIN_CAP)
			points = int(float(points) * FLAG_WAVE_MULTIPLIER)
			for _i in range(plain):
				ids.append(&"pvz:normal")
				points -= value_of(registries, &"pvz:normal")
			ids.append(&"pvz:flag")
			points -= value_of(registries, &"pvz:flag")
		else:
			points = int(float(points) * FLAG_WAVE_MULTIPLIER)

	## 关卡点数额率（原版这一支排在旗帜波之后：`aZombiePoints *= 4`）——
	## 放前面会把旗帜波的 `min(points, 8)` 和 2.5 倍一起放大，大波会肥得离谱
	points = roundi(float(points) * maxf(points_multiplier, 0.0))

	## 迷你 boss 关（1-10 / 2-10 / 3-10 / 4-10）：旗帜波补完后再乘 3（原版同序）
	## 由关卡数据 `BattleLevel.is_mini_boss` 经 `opts["mini_boss"]` 传进来
	if bool(opts.get("mini_boss", false)):
		points *= MINI_BOSS_MULTIPLIER

	## 本关新登场的僵尸：中间波与最后一波各固定一只
	var intro := get_introduced_type(registries, allowed, adventure_level)
	if intro != &"" and _is_intro_wave(intro, wave_index, total_waves) \
			and ids.size() < MAX_ZOMBIES_IN_WAVE:
		ids.append(intro)
		points -= value_of(registries, intro)

	## 最后一波：5-10 固定一只巨人，再把本关允许、但没出过的各补一只
	## （原版 `mLevel == 50` 的固定刷怪 + `PutInMissingZombies()` 同序）
	if wave_index == total_waves - 1:
		if bool(opts.get("final_boss", false)) and allowed.has(FINAL_BOSS_ZOMBIE) \
				and ids.size() < MAX_ZOMBIES_IN_WAVE:
			ids.append(FINAL_BOSS_ZOMBIE)
			points -= value_of(registries, FINAL_BOSS_ZOMBIE)
		## 生存无限关不补（原版 `!IsSurvivalEndless` 才走 PutInMissingZombies）
		if bool(opts.get("allow_missing_fill", true)):
			points -= _append_missing_types(registries, allowed, ids)

	## 剩余点数：按权重抽（先排掉买不起的，再抽 —— 原版 `PickZombieType()` 的做法）
	while points > 0 and ids.size() < MAX_ZOMBIES_IN_WAVE:
		var picked := _pick_type(registries, allowed, wave_index, points, generator,
			respect_first_wave)
		if picked == &"":
			break
		ids.append(picked)
		points -= value_of(registries, picked)
	return ids


## 本波的基础点数：原版 `aZombiePoints`（未乘旗帜波 2.5 的那一份）
##
## 原版三条分支在本作只剩这几条：
##   生存 → `wave * 2 / 5 + 1`（原版 `IsSurvivalMode()` 那一支，波号是跨阶累计的）；
##   二周目冒险且不是 1-5 → 同上；其余 → `wave / 3 + 1`。
static func base_wave_points(wave_index: int, round_index: int, adventure_level: int,
		survival: bool = false) -> int:
	if survival or (round_index > 1 and adventure_level != 5):
		return floori(float(wave_index) * 2.0 / 5.0) + 1
	return floori(float(wave_index) / 3.0) + 1


## 迷你 boss 关（原版 `LawnApp::IsMiniBossLevel()`）：冒险 10 / 20 / 30 / 40
##
## 出怪 / 预览实际都读关卡数据 `BattleLevel.is_mini_boss`；这个静态判定留给没有关卡对象
## 的调用方做兜底（例如只拿关号算波数的测试），不要再往业务里加调用点。
static func is_mini_boss_level(adventure_level: int) -> bool:
	return adventure_level > 0 and adventure_level % 10 == 0 and adventure_level < 50


## 本关「新登场的僵尸」：允许列表里 `starting_level == 本关` 的第一种
## （原版 `GetIntroducedZombieType()`；1-1 没有）
static func get_introduced_type(registries: ModRegistries, allowed: Array[StringName],
		adventure_level: int) -> StringName:
	if adventure_level <= 1 or registries == null:
		return &""
	for zombie_id: StringName in allowed:
		var def := ZombieRegistry.find(registries, zombie_id)
		if def != null and def.starting_level == adventure_level:
			return zombie_id
	return &""


## 这一关能不能进随机池 / 最后一波补齐（原版 `CanZombieSpawnOnLevel()`）：
## 在关卡脚本给的允许列表里 + `pick_weight > 0`（权重 0 的旗帜 / 伴舞 / 小鬼只由
## 固定规则放，不参与随机）
static func is_allowed(registries: ModRegistries, allowed: Array[StringName],
		zombie_id: StringName) -> bool:
	if not allowed.has(zombie_id):
		return false
	var def := ZombieRegistry.find(registries, zombie_id)
	return def != null and def.pick_weight > 0


## 出怪价值（原版 `mZombieValue`；数据缺失按 1 记，免得一排 0 把循环卡死）
static func value_of(registries: ModRegistries, zombie_id: StringName) -> int:
	var def := ZombieRegistry.find(registries, zombie_id)
	return maxi(def.value, 1) if def != null else 1
#endregion


#region 行类型规则（`ZombieSpawner` 选行用）
## 只能出现在水面的僵尸（原版 `Board::IsZombieTypePoolOnly()`）
static func is_pool_only(zombie_id: StringName) -> bool:
	return POOL_ONLY_IDS.has(zombie_id)


## 能不能进泳池行（原版 `Zombie::ZombieTypeCanGoInPool()`）
static func can_enter_pool(zombie_id: StringName) -> bool:
	return POOL_CAPABLE_IDS.has(zombie_id)


## 能不能上屋顶坡道（原版 `Zombie::ZombieTypeCanGoOnHighGround()`）
static func can_walk_roof(zombie_id: StringName) -> bool:
	return not ROOF_BLOCKED_IDS.has(zombie_id)
#endregion


#region 内部
## 新登场僵尸该不该出现在这一波：矿工 / 气球是第 7 波 + 最后一波，其余是中间波 + 最后一波
static func _is_intro_wave(zombie_id: StringName, wave_index: int, total_waves: int) -> bool:
	if wave_index == total_waves - 1:
		return true
	if EARLY_INTRO_IDS.has(zombie_id):
		return wave_index + 1 == 7
	return wave_index == floori(float(total_waves) / 2.0)


## 最后一波补齐全类型；返回这些僵尸占掉的点数（原版同样扣成负数就不再随机抽）
static func _append_missing_types(registries: ModRegistries, allowed: Array[StringName],
		ids: Array[StringName]) -> int:
	var added := 0
	for zombie_id: StringName in allowed:
		if ids.size() >= MAX_ZOMBIES_IN_WAVE:
			break
		if ids.has(zombie_id) or not is_allowed(registries, allowed, zombie_id):
			continue
		ids.append(zombie_id)
		added += value_of(registries, zombie_id)
	return added


## 按权重抽一只「价值 ≤ 剩余点数」的僵尸；抽不到返回空
static func _pick_type(registries: ModRegistries, allowed: Array[StringName],
		wave_index: int, points: int, rng: RandomNumberGenerator,
		respect_first_wave: bool = true) -> StringName:
	var candidates: Array[StringName] = []
	var weights: Array[int] = []
	var total_weight := 0
	for zombie_id: StringName in allowed:
		var def := ZombieRegistry.find(registries, zombie_id)
		if def == null or def.value <= 0 or def.value > points:
			continue
		if respect_first_wave and wave_index + 1 < def.first_wave:
			continue
		if not is_allowed(registries, allowed, zombie_id):
			continue
		candidates.append(zombie_id)
		weights.append(def.pick_weight)
		total_weight += def.pick_weight
	if candidates.is_empty() or total_weight <= 0:
		return &""
	var roll := rng.randi_range(0, total_weight - 1)
	for i in range(candidates.size()):
		roll -= weights[i]
		if roll < 0:
			return candidates[i]
	return candidates[candidates.size() - 1]
#endregion
