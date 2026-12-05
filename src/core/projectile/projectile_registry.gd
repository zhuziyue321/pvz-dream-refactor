extends RefCounted
class_name ProjectileRegistry
## `projectile` 注册表：子弹 id → `ProjectileDef`（静态数据 + 贴图 / 动画场景）。
##
## 登记时机与植物 / 僵尸一致：`CoreBattleContent.register_all()`，
## 早于任何模组 `on_load()`。本类不引用 `ModLoader`（避免脚本环），取用方自己传
## `ModLoader.registries` 进来。

## 注册表名
const TABLE := &"projectile"


#region 登记
## 把 `ProjectileData.PROJECTILES` 全部登记进 `projectile` 表；返回成功条数
static func register_into(registries: ModRegistries) -> int:
	if registries == null:
		Log.error("ProjectileRegistry：注册表集合不可用，子弹登记被跳过")
		return 0
	var registered := 0
	for data: Dictionary in ProjectileData.PROJECTILES:
		var def := ProjectileDef.from_dict(data)
		if def.id == &"":
			Log.error("ProjectileRegistry：子弹数据缺 id，登记被跳过（%s）" % String(def.display_name))
			continue
		if def.scene_path == "":
			Log.error("ProjectileRegistry：子弹 %s 没有场景，登记被跳过" % String(def.id))
			continue
		if def.texture_path == "" and def.reanim_path == "":
			Log.error("ProjectileRegistry：子弹 %s 没有贴图也没有动画场景，登记被跳过" % String(def.id))
			continue
		if registries.register(TABLE, def.id, def):
			registered += 1
	return registered
#endregion


#region 取用
## 按 id 取子弹定义；表没建 / 没这条 / id 非法都返回 null（不记 error，查询是正常路径）
static func find(registries: ModRegistries, projectile_id: Variant) -> ProjectileDef:
	if registries == null:
		return null
	var table := registries.get_registry(TABLE)
	if table == null:
		Log.warn("ProjectileRegistry：`%s` 表还不存在（核心内容没登记？）" % String(TABLE))
		return null
	return table.get_entry(projectile_id) as ProjectileDef


## 已登记的子弹 id（登记顺序 = `ProjectileData.PROJECTILES`）
static func get_registered_ids(registries: ModRegistries) -> Array[StringName]:
	var ids: Array[StringName] = []
	if registries == null:
		return ids
	var table := registries.get_registry(TABLE)
	if table == null:
		return ids
	ids.assign(table.get_ids())
	return ids


## 建一颗子弹（**只创建、不入场景树**，调用方负责 `add_child` / `free`）
##
## 从 `ProjectileDef.scene_path` 实例化对应 `.tscn`；失败返回 null
## （未登记 / 场景坏 / 根节点不是 `Projectile`，已打日志）。
static func create(registries: ModRegistries, projectile_id: Variant) -> Projectile:
	var def := find(registries, projectile_id)
	if def == null:
		Log.error("ProjectileRegistry：没有登记子弹 %s" % String(projectile_id))
		return null
	var instance := AssetRegistry.instantiate(def.scene_path)
	if instance == null:
		Log.error("ProjectileRegistry：子弹场景实例化失败（%s）" % def.scene_path)
		return null
	var projectile := instance as Projectile
	if projectile == null:
		Log.error("ProjectileRegistry：子弹场景根不是 Projectile（%s）" % def.scene_path)
		instance.free()
		return null
	projectile.name = "Projectile"
	if not projectile.setup(def):
		projectile.free()
		return null
	return projectile


## 建并发射一颗（`direction_index` 给杨桃选方向，`target` 给追踪弹用）
static func spawn(
	registries: ModRegistries,
	projectile_id: Variant,
	from: Vector2,
	direction_index: int = 0,
	target: Node2D = null
) -> Projectile:
	var projectile := create(registries, projectile_id)
	if projectile == null:
		return null
	projectile.launch(from, direction_index, target)
	return projectile


## 杨桃的 5 个发射角度（度）；非杨桃返回空
static func get_star_angles(registries: ModRegistries) -> PackedFloat32Array:
	var def := find(registries, &"pvz:star")
	return def.star_angles if def != null else PackedFloat32Array()


## 数据表里的子弹总数（不依赖注册表，用于日志 / 自检）
static func get_data_count() -> int:
	return ProjectileData.PROJECTILES.size()
#endregion
