extends RefCounted
class_name ZombieRegistry
## `zombie` 注册表：僵尸 id → `ZombieDef`（静态数据 + R2GA 动画场景）。
##
## 登记时机与植物一致：`CoreBattleContent.register_all()`（`ModLoader.prepare_install()`），
## 早于任何模组 `on_load()`，所以模组可以直接写 `pvz:cone`。
## 与 `PlantRegistry` 一样不引用 `ModLoader`（避免脚本环），取用方自己传
## `ModLoader.registries` 进来。
##
## 动画走 `ZombieAnimator`（部件遮罩 + 手动推进）；贴图取自 `pak/reanim/`。

## 注册表名
const TABLE := &"zombie"


#region 登记
## 把 `ZombieData.ZOMBIES` 全部登记进 `zombie` 表；返回成功条数
static func register_into(registries: ModRegistries) -> int:
	if registries == null:
		Log.error("ZombieRegistry：注册表集合不可用，僵尸登记被跳过")
		return 0
	var registered := 0
	for data: Dictionary in ZombieData.ZOMBIES:
		var def := ZombieDef.from_dict(data)
		if def.id == &"":
			Log.error("ZombieRegistry：僵尸数据缺 id，登记被跳过（%s）" % String(def.display_name))
			continue
		if def.scene_path == "":
			Log.error("ZombieRegistry：僵尸 %s 没有动画场景，登记被跳过" % String(def.id))
			continue
		if registries.register(TABLE, def.id, def):
			registered += 1
	return registered
#endregion


#region 取用
## 按 id 取僵尸定义；表没建 / 没这条 / id 非法都返回 null（不记 error，查询是正常路径）
static func find(registries: ModRegistries, zombie_id: Variant) -> ZombieDef:
	if registries == null:
		return null
	var table := registries.get_registry(TABLE)
	if table == null:
		Log.warn("ZombieRegistry：`%s` 表还不存在（核心内容没登记？）" % String(TABLE))
		return null
	return table.get_entry(zombie_id) as ZombieDef


## 已登记的僵尸 id（登记顺序 = `ZombieData.ZOMBIES`；表不存在返回空数组）
static func get_registered_ids(registries: ModRegistries) -> Array[StringName]:
	var ids: Array[StringName] = []
	if registries == null:
		return ids
	var table := registries.get_registry(TABLE)
	if table == null:
		return ids
	ids.assign(table.get_ids())
	return ids


## 建一个能直接玩的动画实例（**只创建、不入场景树**，调用方负责 `add_child` / `free`）
##
## 失败返回 null（未登记 / 场景坏 / 场景里没有 AnimationPlayer，已打日志）。
static func create_animator(registries: ModRegistries, zombie_id: Variant) -> ZombieAnimator:
	var def := find(registries, zombie_id)
	if def == null:
		Log.error("ZombieRegistry：没有登记僵尸 %s" % String(zombie_id))
		return null
	var animator := ZombieAnimator.new()
	animator.name = "ZombieAnimator"
	if not animator.setup(def):
		animator.free()
		return null
	return animator


## 建一只**能上场的僵尸实体**（`Zombie`：血量 + 走路 / 啃食 / 倒地 + 落位），仍不入树
##
## 与 `create_animator()` 的分工：只是看外观 / 部件遮罩用前者；要参与战斗（有血量、
## 会死亡、能切状态）用本方法。失败返回 null（未登记 / 定义坏 / 动画建不起来，已打日志）。
static func create_zombie(registries: ModRegistries, zombie_id: Variant) -> Zombie:
	var def := find(registries, zombie_id)
	if def == null:
		Log.error("ZombieRegistry：没有登记僵尸 %s" % String(zombie_id))
		return null
	var zombie := Zombie.new()
	zombie.name = "Zombie"
	if not zombie.setup(def):
		zombie.free()
		return null
	return zombie


## 数据表里的僵尸总数（不依赖注册表，用于日志 / 自检）
static func get_data_count() -> int:
	return ZombieData.ZOMBIES.size()
#endregion
