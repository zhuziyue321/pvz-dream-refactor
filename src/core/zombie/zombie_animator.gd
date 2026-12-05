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

## 运行时贴图覆盖（节点名 → 贴图）：头盔 / 护盾破损分档用
##
## 原版 `TakeHelmDamage()` 的 `SetImageOverride()`：动画的 `texture` 轨道每帧都会把
## 贴图写回去，所以覆盖必须在 `advance()` 之后、每帧重写一次（`_after_advance()`）。
var _texture_overrides: Dictionary = {}
## 挂在 track 上的附件：`{node, track, offset}`（旗帜僵尸的旗杆）
var _attachments: Array[Dictionary] = []
## 节点名 → `Sprite2D`（遮罩 / 覆盖 / 附件都按 track 名找）
var _sprite_cache: Dictionary = {}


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
	for sprite: Sprite2D in _sprites:
		_sprite_cache[String(sprite.name)] = sprite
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


## 去掉一条隐藏前缀（头盔掉了要把 `Anim_hair` 放出来）
func remove_hidden_prefix(prefix: StringName) -> void:
	var text := String(prefix)
	if not _hidden_prefixes.has(text):
		return
	_hidden_prefixes.remove_at(_hidden_prefixes.find(text))
	_apply_mask()


## 去掉一条强制显示前缀（头盔掉了不能再让 `Anim_cone` 强制显示）
func remove_shown_prefix(prefix: StringName) -> void:
	var text := String(prefix)
	if not _shown_prefixes.has(text):
		return
	_shown_prefixes.remove_at(_shown_prefixes.find(text))
	_apply_mask()


## 运行时替换某个 track 的贴图（原版 `SetImageOverride()`；传 null 清掉覆盖回到动画原图）
func set_texture_override(node_name: StringName, texture: Texture2D) -> void:
	var text := String(node_name)
	if texture == null:
		if _texture_overrides.erase(text):
			_apply_texture_overrides()
		return
	_texture_overrides[text] = texture
	_apply_texture_overrides()


## 把节点挂到某个 track 上（只同步位置 / 朝向，不复制轨道动画）
##
## 旗帜僵尸的旗杆走这条：原版 `AttachReanim(&Zombie_flaghand, ...)`，
## 位置每帧取 `Zombie_flaghand` 的当前坐标。
func attach_to_track(node: Node2D, track: StringName, offset: Vector2 = Vector2.ZERO) -> void:
	if node == null or _body == null:
		return
	if node.get_parent() != _body:
		_body.add_child(node)
	_attachments.append({"node": node, "track": String(track), "offset": offset})
	_sync_attachments()


## 整只倒地后旗杆不再画（原版 `mHasObject` 清掉、旗杆随尸体不再显示）
func set_attachments_visible(visible: bool) -> void:
	for entry: Dictionary in _attachments:
		var node := entry.get("node") as Node2D
		if node != null and is_instance_valid(node):
			node.visible = visible


## 当前动画还剩多少秒（撑杆跳按动画时长算跳跃时间）
func get_current_animation_length() -> float:
	for player: AnimationPlayer in _players:
		if player.current_animation == "":
			continue
		var animation := player.get_animation(player.current_animation)
		if animation != null:
			return animation.length
	return 0.0


## 播动画后立刻做一次后处理：换动作的第一帧就要有破损贴图 / 挂件位置
func play(anim_name: StringName, loop: bool = true, speed: float = 1.0) -> bool:
	var ok := super.play(anim_name, loop, speed)
	if ok:
		_after_advance()
	return ok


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


#region 内部：每帧后处理
## 手动推进后的收尾：`AnimationPlayer` 每帧会写回 `texture` / `position` 轨道，
## 覆盖贴图与附件位置都得在它之后重写一遍（与部件遮罩同一套口径）
func _after_advance() -> void:
	if not _texture_overrides.is_empty():
		_apply_texture_overrides()
	if not _attachments.is_empty():
		_sync_attachments()


## 把覆盖贴图按回对应 track 的 `Sprite2D`
func _apply_texture_overrides() -> void:
	for node_name: String in _texture_overrides:
		var sprite := _sprite_cache.get(node_name) as Sprite2D
		if sprite != null:
			sprite.texture = _texture_overrides[node_name] as Texture2D


## 让挂件跟着 track 走（位置 + 朝向；挂件已经挂在 Body 下，镜像由 Body 承担）
func _sync_attachments() -> void:
	for entry: Dictionary in _attachments:
		var node := entry.get("node") as Node2D
		var track := _sprite_cache.get(String(entry.get("track", ""))) as Sprite2D
		if node == null or not is_instance_valid(node) or track == null:
			continue
		node.position = track.position + (entry.get("offset", Vector2.ZERO) as Vector2)
		node.rotation = track.rotation
		node.scale = track.scale
#endregion
