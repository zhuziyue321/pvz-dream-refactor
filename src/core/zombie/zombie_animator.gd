extends ReanimAnimator
class_name ZombieAnimator
## 播放一种僵尸由 R2GA 转换出来的动画场景（`ZombieDef.scene_path`）。
##
## 比植物多一层：僵尸 reanim 把路障 / 铁桶 / 铁网门 / 假发 / 旗手手 / 鸭圈都塞在**同一条
## 时间轴**上，原版靠 `AssignRenderGroupToPrefix` 按类型显隐；场景里没有 render group，
## 只能按节点名前缀把不该显示的 `Sprite2D` 每帧按回 `visible = false`
## （`ZombieDef.hidden_prefixes` / `shown_prefixes`，数据照 `Zombie::SetupReanimLayers()`）。
## 为了压住 `AnimationPlayer` 写的 `visible` 轨道，实例用**手动推进**
## （`ReanimAnimator` 内部 `advance()`），因此这里不要在外面再调 `advance()`。
##
## 用法：
##   var animator := ZombieRegistry.create_animator(ModLoader.registries, &"pvz:cone")
##   add_child(animator)
##   animator.play_walk()

## 本实例对应的僵尸定义（`setup()` 成功后才有）
var definition: ZombieDef = null


## 实例化并挂上动画场景（含部件遮罩）；失败返回 false
func setup(def: ZombieDef) -> bool:
	if def == null:
		Log.error("ZombieAnimator：僵尸定义为空，无法建立动画")
		return false
	if def.scene_path == "":
		Log.error("ZombieAnimator：僵尸 %s 没有动画场景路径" % String(def.id))
		return false
	if not _setup_scene(def.scene_path, "ZombieAnimator", true):
		return false
	definition = def
	set_visibility_mask(def.hidden_prefixes, def.shown_prefixes)
	return true


## 追加默认隐藏的部件前缀并立即生效：掉头 / 掉胳膊这类运行时变化用
##
## 与 `ZombieDef.hidden_prefixes` 的静态遮罩并存；`shown` 仍然优先
## （原版 `ReanimShowPrefix(..., RENDER_GROUP_HIDDEN)` 与 `SetupReanimLayers()` 也是两层）。
func add_hidden_prefixes(prefixes: Array[StringName]) -> void:
	for prefix: StringName in prefixes:
		var text := String(prefix)
		if _hidden_prefixes.has(text):
			continue
		_hidden_prefixes.append(text)
	_apply_mask()


func play_idle() -> bool:
	return play_role(ZombieDef.ROLE_IDLE, true)


func play_walk() -> bool:
	return play_role(ZombieDef.ROLE_WALK, true)


func play_eat() -> bool:
	return play_role(ZombieDef.ROLE_EAT, true)


## 倒地：播完停在末帧（`animation_finished` 会带完整动画名）
func play_die() -> bool:
	return play_role(ZombieDef.ROLE_DIE, false)


func _resolve_role(role: StringName) -> StringName:
	if definition == null:
		return &""
	return definition.get_animation_name(role)
