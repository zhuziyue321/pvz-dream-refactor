class_name CoreEvents
extends RefCounted
## 核心事件的**唯一事件名表 + 统一发射入口**（业务代码只认这里，不写事件名字符串）。
##
## 为什么多这一层：
##   · 事件名原先散落在各脚本里，改一个名字得全文搜；收到这里之后只有一处常量；
##   · `ModLoader.events` 在 autoload 初始化（`_init` 里登记本体内容）期间可能还没进场景树，
##     直接 `ModLoader.events.emit()` 会踩空引用 —— 这里查 `/root/ModLoader` 并缓存总线，
##     建表阶段发射也安全；
##   · 核心命名空间只读：模组拿 `ModLoader.events.emit()` 发 `core.*` / `battle.*` 会被拒，
##     核心事件只能从这里走 `emit()`（内部转 `ModEventBus.emit_core()`）。
##
## 约定（与 `ModEventBus` 一致）：
##   · 事件名 `命名空间.动作`：`core.*` 生命周期 / `battle.*` 战斗 / `entity.*` 实体 /
##     `card.*` `hand.*` 卡槽与手持 / `user.*` 用户 / `settings.*` `key.*` 设置 /
##     `adventure.*` 冒险进度 / `registry.*` 注册表 / `sound.*` 音效 / `save.*` 存档；
##   · payload 是 `Dictionary`；**可取消事件**（`entity.damage`、`battle.plant_placing`、
##     `battle.zombie_spawning`）约定监听把 `payload[ModEventBus.CANCEL_KEY]` 置 true，
##     或改写 `payload["amount"]` / `payload["sun_cost"]` / `payload["plant_id"]` /
##     `payload["zombie_id"]`（`entity.damage` 的 payload 就是伤害字典，键见 `DamageKeys`）；
##   · 可交互事件的「结果键」统一走本类常量：`KEY_CANCELLED` / `KEY_IGNORED` / `KEY_FOUND`，
##     不要手写字符串；
##   · `emit()` 返回同一个 payload，调用方读监听留下的结果；`is_cancelled()` / `cancel()` 是
##     取消语义的唯一读写口；
##   · 事件清单与 payload 字段见 `docs/架构.md` §4，`SCHEMA` 是开发期校验的机器可读版本。
##
## 开发期校验：`bind_bus()` 时按 `OS.is_debug_build()` 打开，`SCHEMA` 里登记的事件在 `emit()`
## 前会检查必填键，缺键直接记 error（正式导出不跑，零开销）。

#region 生命周期 / 启动
## 一个模组装好了：`{id, name, mod}`
const MOD_LOADED := &"mod.loaded"
## 一个模组被跳过：`{id, reason}`
const MOD_SKIPPED := &"mod.skipped"
## 模组启用开关改动（重启后生效）：`{id, enabled, reset}`
const MOD_ENABLED_CHANGED := &"mod.enabled_changed"
## 一个模组即将卸载（`on_unload()` 之前）：`{id}`
const MOD_UNLOADING := &"mod.unloading"
## 一个模组卸载完成（`on_unload()` 与自动退订之后）：`{id}`
const MOD_UNLOADED := &"mod.unloaded"
## 全部模组装完、注册表已冻结：`{count, order, skipped}`
const CORE_MODS_LOADED := &"core.mods_loaded"
## 场景即将切换：`{path}`
const CORE_SCENE_CHANGING := &"core.scene_changing"
## 场景切换完成（新场景已 `_ready`）：`{path}`
const CORE_SCENE_CHANGED := &"core.scene_changed"
## 标题画面资源预热完成：`{resource_count, cached_count}`
const CORE_TITLE_SCREEN_READY := &"core.title_screen_ready"
#endregion


#region 注册表
## 一条内容登记成功：`{table, id, namespace}`
const REGISTRY_REGISTERED := &"registry.registered"
## 一条内容被撤销：`{table, id}`
const REGISTRY_UNREGISTERED := &"registry.unregistered"
## 一张表冻结完成：`{table, entries}`
const REGISTRY_FROZEN := &"registry.frozen"
## 登记被拒：`{table, id, reason}`（标识符非法 / 已冻结 / 重复 / null 内容）
const REGISTRY_REJECTED := &"registry.rejected"
#endregion


#region 战斗流程
## 进关装配**开始前**（关卡数据已就绪、卡槽 / 管理器还没建）：`{level, level_id, is_replay}`
##
## 想改卡槽候选 / 出怪表 / 关卡参数的模组用这个（`battle.level_entered` 已经装配完了）。
const BATTLE_PREPARING := &"battle.preparing"
## 进关装配完成、流程即将开始：`{level, level_id, scene_id, round, wave_count, is_replay}`
const BATTLE_LEVEL_ENTERED := &"battle.level_entered"
## 关卡结算完成（`BattleManager.end_battle()` 在战利品动画播完后发）：
## `{won, level, next_level, round, unlocked, coins, result}`
const BATTLE_LEVEL_FINISHED := &"battle.level_finished"
## 中途退出关卡：`{level}`
const BATTLE_LEVEL_EXITED := &"battle.level_exited"
## 战斗段第一次开打：`{level_id}`
const BATTLE_STARTED := &"battle.started"
## 战斗段阶段变化：`{phase, previous}`
const BATTLE_PHASE_CHANGED := &"battle.phase_changed"
## 发一波僵尸：`{wave, total, is_flag}`
const BATTLE_WAVE_STARTED := &"battle.wave_started"
## 最后一波已发完：`{}`
const BATTLE_ALL_WAVES_SPAWNED := &"battle.all_waves_spawned"
## 本场分出胜负（只发一次）：`{won, level_id}`
const BATTLE_FINISHED := &"battle.finished"
## 阳光余额变化：`{value}`
const BATTLE_SUN_CHANGED := &"battle.sun_changed"
## 一株植物要冒阳光（向日葵 / 阳光菇）：`{position, value, plant}`
## `position` 是阳光根节点（reanim 原点）的板坐标，由植物自己算好；战斗场景交给阳光生成器
const BATTLE_SUN_SPAWN_REQUESTED := &"battle.sun_spawn_requested"
## 一颗阳光飞到卡槽（记账完成）：`{value, position}`（`position` = 阳光消失前的画面坐标）
const BATTLE_SUN_COLLECTED := &"battle.sun_collected"
## 一株植物要冒钱（金盏花）：`{position, kind, plant}`
## `position` 是钱的板坐标（60x60 框左上 = 格子左上附近），`kind` = `gold` / `silver`；
## 战斗场景负责换算屏幕坐标、生成 `CoinBase` 并走 `COIN_MOTION_COIN`
const BATTLE_COIN_SPAWN_REQUESTED := &"battle.coin_spawn_requested"
## 一枚钱落袋（飞进钱袋、记账完成）：`{value, kind, position}`
const BATTLE_COIN_COLLECTED := &"battle.coin_collected"
## 一株吸金菇要吸一枚钱：`{position, plant}`
## 战斗场景挑最近的、已经能捡的 `CoinBase` 让它飞进钱袋；吸到就回填 `KEY_FOUND = true`
const BATTLE_COIN_MAGNET_REQUESTED := &"battle.coin_magnet_requested"
## **可取消**：种植前（校验已通过、还没扣费）：`{card_index, lane, col, plant_id, sun_cost, cancelled}`
##
## 监听可以取消（`cancel()`）、改 `sun_cost`（实际扣费）或改 `plant_id`（换成别的植物实体）；
## 改出来的植物 id 不存在时这次种植失败（`create_plant()` 返回 null）。
const BATTLE_PLANT_PLACING := &"battle.plant_placing"
## 一株植物种下：`{plant, card_index, lane, col, plant_id}`
const BATTLE_PLANT_PLACED := &"battle.plant_placed"
## 一株植物从场上消失：`{plant, lane, col, cause}`
## `cause` = `shovel`（铲子/关卡主动拔）、`morph`（模仿者变身收掉本体）或空（被吃 / 打死）
const BATTLE_PLANT_REMOVED := &"battle.plant_removed"
## 模仿者本体要变身：`{plant, target_id, lane, col}`
## 由 `PlantImitaterComponent` 在 `anim_explode` 播完后发，战斗场景转给
## `BattleManager.morph_plant()`：收掉本体、原地建被模仿的植物（洗淡）
const BATTLE_PLANT_MORPH_REQUESTED := &"battle.plant_morph_requested"
## **可取消**：一只僵尸即将出场：`{zombie_id, lane, wave, summoned, cancelled}`
##
## 普通出场与召唤（舞王伴舞）都会发；监听可以取消，也可以改 `zombie_id` / `lane`。
const BATTLE_ZOMBIE_SPAWNING := &"battle.zombie_spawning"
## 一只僵尸出场：`{zombie, lane, zombie_id}`
const BATTLE_ZOMBIE_SPAWNED := &"battle.zombie_spawned"
## 一只僵尸倒下：`{zombie, lane}`
const BATTLE_ZOMBIE_DIED := &"battle.zombie_died"
## 一只僵尸走进房子：`{zombie, lane}`
const BATTLE_ZOMBIE_HOUSE_REACHED := &"battle.zombie_house_reached"
## 小丑僵尸炸开（原版 `Zombie::UpdateJackInTheBox()` 的爆炸那一拍）：`{zombie, lane, position}`
##
## `position` 是僵尸身体中心（棋盘坐标）。砸罐子关据此把 3×3 内的罐子一起炸开
##（原版 `Challenge::ScaryPotterJackExplode()`）；不是砸罐子关就当普通爆炸，没人听。
const BATTLE_JACKBOX_EXPLODED := &"battle.jackbox_exploded"
## 一行的小推车被僵尸触发（原版 LawnMower::StartMower）：`{lane}`
const BATTLE_LAWN_MOWER_TRIGGERED := &"battle.lawn_mower_triggered"
## 暂停 / 恢复：`{paused: bool}`
const BATTLE_PAUSED := &"battle.paused"
## 选卡界面成功弹出：`{level_id, slots, candidate_count}`
const BATTLE_CARD_CHOOSE_OPENED := &"battle.card_choose_opened"
#endregion


#region 实体 / 子弹
## **可取消、可改伤害**：扣血之前，payload 就是伤害字典（键见 `DamageKeys`）：
## `pvz:entity` / `pvz:amount` / `pvz:requested` / `pvz:source` / `pvz:flags` / `pvz:type`，
## 以及摊平的效果键（`pvz:chill` / `pvz:freeze` / `pvz:butter`）。
## 模组可改输入键、加自己命名空间的键；取消看 `ModEventBus.CANCEL_KEY`（`cancelled`）
const ENTITY_DAMAGE := &"entity.damage"
## 扣血之后：同一本字典，另含 `pvz:absorbed` / `pvz:applied` / `pvz:health` / `pvz:maximum`
## `pvz:applied` = 真正扣到血量上的量，`pvz:absorbed` = 被护盾 / 无敌吃掉的量
const ENTITY_DAMAGED := &"entity.damaged"
## 回血之后：`{entity, amount, health, maximum}`
const ENTITY_HEALED := &"entity.healed"
## 实体死亡：`{entity, cause}`
const ENTITY_DIED := &"entity.died"
## 实体从场上移除：`{entity, cause}`
const ENTITY_REMOVED := &"entity.removed"
## 子弹命中：`{bullet, target, damage, source, type, effects}`（`source` = 发射者，`type` / `effects` 跟伤害一致）
const BULLET_HIT := &"bullet.hit"
#endregion


#region 卡槽 / 手持
## 拿起一张卡：`{index, card_id}`
const CARD_SELECTED := &"card.selected"
## 放下手里的卡：`{}`
const CARD_DESELECTED := &"card.deselected"
## 点了不能用的卡：`{index, reason}`
const CARD_REJECTED := &"card.rejected"
## **可放行**：一张卡因为「冷却中 / 阳光不足」被判不能用时问一句：
## `{index, card, card_id, reason, ignored}`；监听把 `ignored` 置 true = 这张卡视为能用。
## 放行只免「拦」：用掉时照常扣阳光、照常进冷却（调试页「创造模式」走这条）。
## 监听必须**确定性**返回（同一状态重复问要给同一答案）：结果会按状态缓存，UI 不再每帧问。
const CARD_USE_CHECK := &"card.use_check"
## 某张卡冷却完毕：`{index, card_id}`
const CARD_READY := &"card.ready"
## 一张卡被用掉（种植成功、已扣阳光进冷却）：`{index, card_id, sun_cost}`
const CARD_USED := &"card.used"
## 选卡阶段确认开打（原版「开始战斗」）：`{}`
const CARD_CHOOSE_CONFIRMED := &"card.choose_confirmed"
## 手持物拿到手上：`{item_id, display_name}`
const HAND_TAKEN := &"hand.taken"
## 手持物放下：`{item_id, display_name}`
const HAND_CLEARED := &"hand.cleared"
## 手持物点击触发：`{item_id, at}`
const HAND_TRIGGERED := &"hand.triggered"
## 铲子状态变了：`{held}`
const HAND_SHOVEL_TOGGLED := &"hand.shovel_toggled"
#endregion


#region 用户 / 设置 / 冒险 / 存档
## 当前用户切换：`{name, previous}`
const USER_SWITCHED := &"user.switched"
## 新建用户：`{name, id}`
const USER_CREATED := &"user.created"
## 用户改名：`{old_name, new_name}`
const USER_RENAMED := &"user.renamed"
## 删除用户：`{name}`
const USER_DELETED := &"user.deleted"
## 用户列表变化（新建 / 改名 / 删除）：`{}`
const USER_LIST_CHANGED := &"user.list_changed"
## 当前档的字段被原地改写：`{name}`
const USER_PROFILE_CHANGED := &"user.profile_changed"
## 屏幕比例变化：`{index, label, width}`
const SETTINGS_RATIO_CHANGED := &"settings.ratio_changed"
## 音量变化：`{music, sfx}`
const SETTINGS_VOLUME_CHANGED := &"settings.volume_changed"
## 快捷键改绑：`{action, binding}`
const KEY_BINDING_CHANGED := &"key.binding_changed"
## 冒险进度推进（通关结算后）：`{level, next_level, round, unlocked, coins, is_replay}`
const ADVENTURE_PROGRESS_CHANGED := &"adventure.progress_changed"
## 一关通关结算完成（与 `battle.level_finished` 同一次结算）：`{level, round, next_level, ...}`
const ADVENTURE_LEVEL_COMPLETED := &"adventure.level_completed"
## 音效播放：`{path, volume_db}`
const SOUND_PLAYED := &"sound.played"
## 存档即将写入：`{target, path}`（`target` = `users` / `adventure`；可在这里补自己的段）
const SAVE_BEFORE_WRITE := &"save.before_write"
## 存档写入完成：`{target, path, ok}`
const SAVE_AFTER_WRITE := &"save.after_write"
#endregion


#region 结果键
## 取消：任一监听置 true 即中断后续监听，调用方据此放弃动作
const KEY_CANCELLED := ModEventBus.CANCEL_KEY
## 放行（`card.use_check`）：监听置 true = 这张卡视为能用
const KEY_IGNORED := &"ignored"
## 命中（`battle.coin_magnet_requested`）：监听置 true = 已吸到一枚钱
const KEY_FOUND := &"found"
#endregion


## 必填键表（开发期校验用；没登记的事件不校验）
##
## 只收「调用方一定会带」的键，可选结果键（`cancelled` / `ignored` / `found`）不在此列。
const SCHEMA: Dictionary = {
	&"mod.loaded": [&"id", &"name"],
	&"mod.skipped": [&"id", &"reason"],
	&"mod.enabled_changed": [&"id", &"enabled"],
	&"mod.unloading": [&"id"],
	&"mod.unloaded": [&"id"],
	&"core.mods_loaded": [&"count", &"order"],
	&"core.scene_changing": [&"path"],
	&"core.scene_changed": [&"path"],
	&"core.title_screen_ready": [&"resource_count", &"cached_count"],
	&"registry.registered": [&"table", &"id"],
	&"registry.unregistered": [&"table", &"id"],
	&"registry.frozen": [&"table", &"entries"],
	&"registry.rejected": [&"table", &"id", &"reason"],
	&"battle.preparing": [&"level", &"level_id"],
	&"battle.level_entered": [&"level", &"level_id"],
	&"battle.level_finished": [&"won"],
	&"battle.level_exited": [&"level"],
	&"battle.started": [&"level_id"],
	&"battle.phase_changed": [&"phase"],
	&"battle.wave_started": [&"wave", &"total"],
	&"battle.finished": [&"won", &"level_id"],
	&"battle.sun_changed": [&"value"],
	&"battle.sun_spawn_requested": [&"position", &"value"],
	&"battle.sun_collected": [&"value"],
	&"battle.coin_spawn_requested": [&"position", &"kind"],
	&"battle.coin_collected": [&"value", &"kind"],
	&"battle.coin_magnet_requested": [&"position", &"plant"],
	&"battle.plant_placing": [&"card_index", &"lane", &"col", &"plant_id", &"sun_cost"],
	&"battle.plant_placed": [&"plant", &"lane", &"col", &"plant_id"],
	&"battle.plant_removed": [&"plant", &"lane", &"col"],
	&"battle.plant_morph_requested": [&"plant", &"target_id", &"lane", &"col"],
	&"battle.zombie_spawning": [&"zombie_id", &"lane"],
	&"battle.zombie_spawned": [&"zombie", &"lane", &"zombie_id"],
	&"battle.zombie_died": [&"zombie", &"lane"],
	&"battle.zombie_house_reached": [&"zombie", &"lane"],
	&"battle.jackbox_exploded": [&"zombie", &"lane", &"position"],
	&"battle.lawn_mower_triggered": [&"lane"],
	&"battle.paused": [&"paused"],
	&"battle.card_choose_opened": [&"level_id", &"slots"],
	&"entity.healed": [&"entity", &"amount"],
	&"entity.died": [&"entity"],
	&"entity.removed": [&"entity"],
	&"bullet.hit": [&"bullet", &"target"],
	&"card.selected": [&"index", &"card_id"],
	&"card.rejected": [&"index", &"reason"],
	&"card.use_check": [&"index", &"card_id", &"reason"],
	&"card.ready": [&"index", &"card_id"],
	&"card.used": [&"index", &"card_id"],
	&"hand.taken": [&"item_id"],
	&"hand.cleared": [&"item_id"],
	&"hand.triggered": [&"item_id"],
	&"hand.shovel_toggled": [&"held"],
	&"user.switched": [&"name"],
	&"user.created": [&"name", &"id"],
	&"user.renamed": [&"old_name", &"new_name"],
	&"user.deleted": [&"name"],
	&"settings.ratio_changed": [&"index"],
	&"settings.volume_changed": [&"music", &"sfx"],
	&"key.binding_changed": [&"action", &"binding"],
	&"adventure.progress_changed": [&"level"],
	&"adventure.level_completed": [&"level"],
	&"sound.played": [&"path"],
	&"save.before_write": [&"target"],
	&"save.after_write": [&"target", &"ok"],
}


## 进程内缓存的总线：由 `ModLoader` 创建时注入（`unload_all()` 只清监听，对象本身不换）
##
## 为什么不做 `/root/ModLoader` 节点查找：`ModLoader._init()` 里登记本体内容时节点还没进树，
## 用绝对路径取节点会报「outside the active scene tree」—— 注入式没有这个时序坑。
static var _cached_bus: ModEventBus = null
## 开发期必填键校验开关（`bind_bus()` 时按 `OS.is_debug_build()` 打开；探针可手动改）
static var _validation_enabled := false


#region 注入 / 发射
## 注入总线（只给 `ModLoader` 初始化用；正常业务不要调）
static func bind_bus(bus: ModEventBus) -> void:
	_cached_bus = bus
	_validation_enabled = OS.is_debug_build()


## 发出一个核心事件，返回同一个 payload（监听可在里面塞结果 / 置 `cancelled`）
static func emit(event: StringName, payload: Dictionary = {}) -> Dictionary:
	if _validation_enabled:
		_validate_or_log(event, payload)
	var bus := _bus()
	if bus == null:
		return payload
	return bus.emit_core(event, payload)


## 下一帧再发（表现类事件用；可取消 / 改值的核心玩法事件必须同步 `emit()`）
static func emit_deferred(event: StringName, payload: Dictionary = {}) -> void:
	var bus := _bus()
	if bus != null:
		bus.emit_deferred_core(event, payload)


## 这个事件有没有监听者（高频事件先问一句，没人听就别构造 payload）
static func has_listeners(event: StringName) -> bool:
	var bus := _bus()
	return bus != null and bus.has_listeners(event)


## 取消一个可取消事件（唯一写法，不要手写 `payload[&"cancelled"] = true`）
static func cancel(payload: Dictionary) -> void:
	payload[ModEventBus.CANCEL_KEY] = true


## 这次事件是否已被取消
static func is_cancelled(payload: Dictionary) -> bool:
	return bool(payload.get(ModEventBus.CANCEL_KEY, false))


## 置一个布尔结果键（`KEY_IGNORED` / `KEY_FOUND`）
static func set_flag(payload: Dictionary, key: StringName, value: bool = true) -> void:
	payload[key] = value


## 读一个布尔结果键（缺省 false）
static func get_flag(payload: Dictionary, key: StringName) -> bool:
	return bool(payload.get(key, false))


## 开发期开关（探针 / 无头工具用；正式运行跟随 `OS.is_debug_build()`）
static func set_validation(enabled: bool) -> void:
	_validation_enabled = enabled


static func is_validation_enabled() -> bool:
	return _validation_enabled


## 调试：返回缺失的必填键（没登记 schema 的事件返回空数组）
static func validate(event: StringName, payload: Dictionary) -> Array[String]:
	var missing: Array[String] = []
	var required: Variant = SCHEMA.get(event)
	if not (required is Array):
		return missing
	for key: Variant in required:
		if not payload.has(key):
			missing.append(String(key))
	return missing
#endregion


#region 诊断
## 打开 / 关闭分发日志（转发给总线）
static func set_trace(enabled: bool) -> void:
	var bus := _bus()
	if bus != null:
		bus.set_trace(enabled)


## 每事件监听数 + emit 次数（调试页用）
static func get_stats() -> Dictionary:
	var bus := _bus()
	return bus.get_stats() if bus != null else {}


## 清空 emit 计数
static func reset_stats() -> void:
	var bus := _bus()
	if bus != null:
		bus.reset_stats()
#endregion


## 校验并记日志（只在开发期跑；缺键不阻断分发，避免模组写错就玩不了）
static func _validate_or_log(event: StringName, payload: Dictionary) -> void:
	var missing := validate(event, payload)
	if missing.is_empty():
		return
	Log.error("CoreEvents：事件「%s」缺必填键 %s（payload 键：%s）"
		% [String(event), str(missing), str(payload.keys())])


## 取事件总线：`ModLoader` 注入的那一个（总线还没建好时返回 null，事件静默丢弃）
static func _bus() -> ModEventBus:
	if _cached_bus != null and is_instance_valid(_cached_bus):
		return _cached_bus
	return null
