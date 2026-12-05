extends ReanimAnimator
class_name PlantAnimator
## 播放一株植物由 R2GA 转换出来的动画场景（`PlantDef.scene_path`）。
##
## 场景结构 / 播放器查找 / 镜像都在 `ReanimAnimator` 里；这里只补两件事：
## 角色名走 `PlantDef` 的别名表（`shoot` → `shooting` / `shoot` …），以及 `play_idle()`。
##
## 用法：
##   var animator := PlantRegistry.create_animator(ModLoader.registries, &"pvz:peashooter")
##   add_child(animator)
##   animator.play_role(PlantDef.ROLE_SHOOT, false)   ## 打一发，播完停在末帧
##
## 注意：`loop` 写在 `Animation` 资源上（不是播放器），而动画 `.tres` 由
## `AssetRegistry` 缓存共享 —— 同一株植物的所有实例共用同一份动画，最后调用的
## `loop` 值生效。植物的动作在全局是同一套口径（idle 循环、射击一次性），够用。

## 本实例对应的植物定义（`setup()` 成功后才有）
var definition: PlantDef = null


## 实例化并挂上动画场景；失败返回 false（已打日志，调用方不必判空后再打）
func setup(def: PlantDef) -> bool:
	if def == null:
		Log.error("PlantAnimator：植物定义为空，无法建立动画")
		return false
	if def.scene_path == "":
		Log.error("PlantAnimator：植物 %s 没有动画场景路径" % String(def.id))
		return false
	## 手动推进：战斗动作要靠「可见并集」把身体一起画出来（见 `Plant.play_shoot()`）
	if not _setup_scene(def.scene_path, "PlantAnimator", true):
		return false
	definition = def
	return true


## 回待机（`idle` 循环）；没有 idle 时返回 false
func play_idle() -> bool:
	return play_role(PlantDef.ROLE_IDLE, true)


func _resolve_role(role: StringName) -> StringName:
	if definition == null:
		return &""
	return definition.get_animation_name(role)
