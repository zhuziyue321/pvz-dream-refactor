class_name CoreEvents
extends RefCounted
## 核心事件的**唯一事件名表 + 统一发射入口**（业务代码只认这里，不写事件名字符串）。
##
## 为什么多这一层：
##   · 事件名原先散落在各脚本里，改一个名字得全文搜；收到这里之后只有一处常量；
##   · `ModLoader.events` 在 autoload 初始化（`_init` 里登记本体内容）期间可能还没进场景树，
##     直接 `ModLoader.events.emit()` 会踩空引用 —— 这里查 `/root/ModLoader` 并缓存总线，
##     建表阶段发射也安全。
##
## 约定（与 `ModEventBus` 一致）：
##   · 事件名 `命名空间.动作`：`core.*` 生命周期 / `battle.*` 战斗 / `entity.*` 实体 /
##     `card.*` `hand.*` 卡槽与手持 / `user.*` 用户 / `settings.*` `key.*` 设置 /
##     `adventure.*` 冒险进度 / `registry.*` 注册表 / `sound.*` 音效；
##   · payload 是 `Dictionary`；**可取消事件**（`entity.damage`、`battle.plant_placing`）约定
##     监听把 `payload[ModEventBus.CANCEL_KEY]` 置 true，或改写 `payload["amount"]` / `payload["sun_cost"]`
##     （`entity.damage` 的 payload 就是伤害字典，键见 `DamageKeys`，可改输入键、加自己命名空间的键）；
##   · `emit()` 返回同一个 payload，调用方读监听留下的结果。
##
## 事件清单与 payload 字段见 `docs/架构.md` §4。

#region 生命周期 / 启动
## 一个模组装好了：`{id, name, mod}`
const MOD_LOADED := &"mod.loaded"
## 一个模组被跳过：`{id, reason}`
const MOD_SKIPPED := &"mod.skipped"
## 模组启用开关改动（重启后生效）：`{id, enabled, reset}`
const MOD_ENABLED_CHANGED := &"mod.enabled_changed"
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
## 一株植物要冒钱（金盏花）：`{position, kind, plant}`
## `position` 是钱的板坐标（60x60 框左上 = 格子左上附近），`kind` = `gold` / `silver`；
## 战斗场景负责换算屏幕坐标、生成 `CoinBase` 并走 `COIN_MOTION_COIN`
const BATTLE_COIN_SPAWN_REQUESTED := &"battle.coin_spawn_requested"
## 一株吸金菇要吸一枚钱：`{position, plant}`
## 战斗场景挑最近的、已经能捡的 `CoinBase` 让它飞进钱袋；吸到就回填 `found = true`
const BATTLE_COIN_MAGNET_REQUESTED := &"battle.coin_magnet_requested"
## **可取消**：种植前（校验已通过、还没扣费）：`{card_index, lane, col, plant_id, sun_cost, cancelled}`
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
## 一只僵尸出场：`{zombie, lane, zombie_id}`
const BATTLE_ZOMBIE_SPAWNED := &"battle.zombie_spawned"
## 一只僵尸倒下：`{zombie, lane}`
const BATTLE_ZOMBIE_DIED := &"battle.zombie_died"
## 一只僵尸走进房子：`{zombie, lane}`
const BATTLE_ZOMBIE_HOUSE_REACHED := &"battle.zombie_house_reached"
## 小丑僵尸炸开（原版 `Zombie::UpdateJackInTheBox()` 的爆炸那一拍）：`{zombie, lane, position}`
##
## `position` 是僵尸身体中心（棋盘坐标）。砸罐子关据此把 3×3 内的罐子一起炸开
## （原版 `Challenge::ScaryPotterJackExplode()`）；不是砸罐子关就当普通爆炸，没人听。
const BATTLE_JACKBOX_EXPLODED := &"battle.jackbox_exploded"
## 一行的小推车被僵尸触发（原版 LawnMower::StartMower）：`{lane}`
const BATTLE_LAWN_MOWER_TRIGGERED := &"battle.lawn_mower_triggered"
## 暂停 / 恢复：`{paused: bool}`
const BATTLE_PAUSED := &"battle.paused"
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


#region 用户 / 设置 / 冒险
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
#endregion


## 进程内缓存的总线：由 `ModLoader` 创建时注入（`unload_all()` 只清监听，对象本身不换）
##
## 为什么不做 `/root/ModLoader` 节点查找：`ModLoader._init()` 里登记本体内容时节点还没进树，
## 用绝对路径取节点会报「outside the active scene tree」—— 注入式没有这个时序坑。
static var _cached_bus: ModEventBus = null


## 注入总线（只给 `ModLoader` 初始化用；正常业务不要调）
static func bind_bus(bus: ModEventBus) -> void:
	_cached_bus = bus


## 发出一个核心事件，返回同一个 payload（监听可在里面塞结果 / 置 `cancelled`）
static func emit(event: StringName, payload: Dictionary = {}) -> Dictionary:
	var bus := _bus()
	if bus == null:
		return payload
	return bus.emit(event, payload)


## 这个事件有没有监听者（高频事件先问一句，没人听就别构造 payload）
static func has_listeners(event: StringName) -> bool:
	var bus := _bus()
	return bus != null and bus.has_listeners(event)


## 取事件总线：`ModLoader` 注入的那一个（总线还没建好时返回 null，事件静默丢弃）
static func _bus() -> ModEventBus:
	if _cached_bus != null and is_instance_valid(_cached_bus):
		return _cached_bus
	return null
