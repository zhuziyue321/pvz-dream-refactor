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

## 不裁的口径（世界 y 到不了这里）
const CLIP_OFF := 1.0e9
## 闪白 shader 里那条裁剪线的 uniform 名（见 `ReanimAnimator.HIT_FLASH_SHADER`）
const CLIP_BOTTOM_PARAM := &"clip_bottom"

## 旗帜僵尸的旗杆（原版 `AttachReanim(&Zombie_flaghand, ...)`，偏移 0,0）
const FLAG_POLE_SCENE := "res://assets/reanim/zombies/zombie_flagpole/Zombie_flagpole.tscn"
const FLAG_HAND_TRACK := &"Zombie_flaghand"
## 旗杆场景里那条 12 帧的挥舞动画（R2GA 把整条时间轴装进 `AnimLib` 的 `ALL_ANIMS`）
const FLAG_POLE_ANIMATION := &"ALL_ANIMS"
## 原版 `PlayReanim("Zombie_flag", LOOP, 0, 15.0f)`：旗子按 15fps 挥，数据是 12fps
const FLAG_POLE_SPEED := 15.0 / 12.0

## 本实例对应的僵尸定义（`setup()` 成功后才有）
var definition: ZombieDef = null

## 运行时贴图覆盖（节点名 → 贴图）：头盔 / 护盾破损分档用
##
## 原版 `TakeHelmDamage()` 的 `SetImageOverride()`：动画的 `texture` 轨道每帧都会把
## 贴图写回去，所以覆盖必须在 `advance()` 之后、每帧重写一次（`_after_advance()`）。
var _texture_overrides: Dictionary = {}
## 挂在 track 上的附件：`{node, track, offset, base}`（旗帜僵尸的旗杆）
var _attachments: Array[Dictionary] = []
## 本实例的旗杆节点（`install_flag_pole()` 之后才有，重复调用直接忽略）
var _flag_pole: Node2D = null
## 节点名 → `Sprite2D`（遮罩 / 覆盖 / 附件都按 track 名找）
var _sprite_cache: Dictionary = {}

## 受击闪白：一层一个 shader uniform（原版三层各自的 `m*JustGotShotCounter`）
##
## shader 本身与植物共用（`ReanimAnimator.HIT_FLASH_SHADER`，口径见那边的注释）；
## 差别只在分组数量：僵尸按身体 / 头盔 / 盾牌各给一份材质，植物整层一份够用。
var _hit_flash_shader: Shader = null
## 分组（`body` / `helmet` / `shield`）→ 独立 ShaderMaterial，互不串光
var _flash_materials: Dictionary = {}
## 节点名 → 分组；默认身体，头盔 / 盾牌 track 单独分出来
var _sprite_groups: Dictionary = {}
## 分组 → 当前闪白强度（0~1）/ 回弹像素（0~3）
var _hit_flash: Dictionary = {}
var _hit_recoil: Dictionary = {}
## 出土裁剪线（世界 y）：像素画到这条线以下就 discard（原版 `DrawReanim()` 的 `g->SetClipRect`）
var _clip_bottom := CLIP_OFF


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
	## 原版 `Zombie::GetDrawPos()` 绕 reanim 的脚底 `(30,120)` 缩放（`30 - 30s` / `120 - 120s` 的补偿），
	## 不是植物的格子底边中点。小小大僵尸的 0.5 倍靠这一条脚底不动。
	set_draw_pivot(Vector2(30.0, 120.0))
	# 原版 `Zombie::AnimateZombie()`：镜像时 `anOffsetX += 90 * mScaleZombie`。
	# 受击框 / 啃食框按 `mWidth(120) - x - w` 镜像（轴在 x=60），画面必须同步右移 90 才不脱框
	mirror_shift_x = 90.0
	_apply_body_transform()
	definition = def
	for sprite: Sprite2D in _sprites:
		_sprite_cache[String(sprite.name)] = sprite
	set_visibility_mask(def.hidden_prefixes, def.shown_prefixes)
	_setup_hit_flash()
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


## 追加强制显示前缀并立即生效：进泳池挂鸭子救生圈 / 水面波纹
## （原版 `ReanimShowPrefix("zombie_duckytube")` 与 `SetupWaterTrack()` 的同一套遮罩）
func add_shown_prefix(prefix: StringName) -> void:
	var text := String(prefix)
	if _shown_prefixes.has(text):
		return
	_shown_prefixes.append(text)
	_apply_mask()


## 去掉一条强制显示前缀（头盔掉了不能再让 `Anim_cone` 强制显示）
func remove_shown_prefix(prefix: StringName) -> void:
	var text := String(prefix)
	if not _shown_prefixes.has(text):
		return
	_shown_prefixes.remove_at(_shown_prefixes.find(text))
	_apply_mask()


## 某个 track 现在挂的贴图（原版没有对应接口；覆盖前先存一份，之后好还原）
func get_track_texture(node_name: StringName) -> Texture2D:
	var sprite := _sprite_cache.get(String(node_name)) as Sprite2D
	return sprite.texture if sprite != null else null


## 运行时替换某个 track 的贴图（原版 `SetImageOverride()`；传 null 清掉覆盖回到动画原图）
func set_texture_override(node_name: StringName, texture: Texture2D) -> void:
	var text := String(node_name)
	if texture == null:
		if _texture_overrides.erase(text):
			_apply_texture_overrides()
		return
	_texture_overrides[text] = texture
	_apply_texture_overrides()


## 把节点挂到某个 track 上（旗帜僵尸的旗杆走这条：原版 `AttachReanim`）
##
## 原版 `GetAttachmentOverlayMatrix()` 给的是**相对基准姿势**的矩阵：
## `当前姿势 × 基准帧姿势的逆`（基准帧 = 挂上去那一刻的 track 姿势，`mFrameBasePose`/`mFrameStart`）。
## 所以挂件自己的贴图坐标是按僵尸原点写死的；这里跟着 track 的「位移 / 旋转变化量」走，
## 不是把挂件原点直接放到 track 上 —— 否则旗杆会整体往右下挪一大截、歪得离谱。
## 绘制层级跟着 track 走（原版 `mRenderInBack`：旗手和旗一起画在身体后面）。
func attach_to_track(node: Node2D, track: StringName, offset: Vector2 = Vector2.ZERO,
		scale: float = 1.0, behind: bool = true) -> void:
	if node == null or _body == null:
		return
	if node.get_parent() != _body:
		_body.add_child(node)
	var track_sprite := _sprite_cache.get(String(track)) as Sprite2D
	if track_sprite != null:
		## 原版 `DrawRenderGroup()`：`mRenderInBack` 的 track 先画挂件再画自己（挂件在后面），
		## 其余 track 先画自己再画挂件（挂件压在上面）
		var index := track_sprite.get_index()
		_body.move_child(node, index if behind else index + 1)
	_attachments.append({
		"node": node,
		"track": String(track),
		"offset": offset,
		"scale": scale,
		"base": track_sprite.transform if track_sprite != null else Transform2D.IDENTITY,
	})
	_sync_attachments()


## 整只倒地后旗杆不再画（原版 `mHasObject` 清掉、旗杆随尸体不再显示）
func set_attachments_visible(visible: bool) -> void:
	for entry: Dictionary in _attachments:
		var node := entry.get("node") as Node2D
		if node != null and is_instance_valid(node):
			node.visible = visible


## 旗帜僵尸：把旗杆场景挂到 `Zombie_flaghand` 上（原版 `AttachReanim`，偏移 0,0）
##
## 旗杆 / 旗子两张 `Sprite2D` 在场景里是**空图、坐标 0**，全靠 `AnimLib` 的 `ALL_ANIMS`
## 上贴图 + 摆位置：不播这条动画，整根旗杆是透明的，画面上只剩旗手一只「空握」的悬空手。
## 基准姿势取**挂上去这一刻**的手部姿势（原版 `mFrameStart`），所以调用方要先播好动作再挂。
func install_flag_pole() -> void:
	if _body == null:
		return
	if _flag_pole != null and is_instance_valid(_flag_pole):
		return
	var pole := AssetRegistry.instantiate(FLAG_POLE_SCENE) as Node2D
	if pole == null:
		Log.warn("ZombieAnimator：取不到旗杆场景（%s）" % FLAG_POLE_SCENE)
		return
	attach_to_track(pole, FLAG_HAND_TRACK)
	var player := pole.get_node_or_null(^"AnimLib") as AnimationPlayer
	if player == null:
		Log.warn("ZombieAnimator：旗杆场景里没有 AnimLib（%s）" % FLAG_POLE_SCENE)
		return
	_install_flag_pole_loop(player)
	player.play(FLAG_POLE_ANIMATION, -1.0, FLAG_POLE_SPEED)
	_flag_pole = pole


## 旗杆是不是还挂在手上（被碾 / 掉头前要先看一眼）
func has_flag_pole() -> bool:
	return _flag_pole != null and is_instance_valid(_flag_pole)


## 旗杆脱手（原版 `DropFlag()` 的收尾）：把杆从手上摘掉，交给粒子去飞
##
## 原版还会 `ReanimShowPrefix("anim_innerarm", NORMAL)`、藏 `Zombie_flaghand` /
## `Zombie_innerarm_screendoor`；本作的遮罩是纯前缀表，这里只摘杆，手臂那层留给
## `ZombieDef` 的静态遮罩（反正旗手这时候已经被碾死了）。
func release_flag_pole() -> void:
	var pole := _flag_pole
	_flag_pole = null
	if pole == null or not is_instance_valid(pole):
		return
	detach_from_track(pole)
	pole.queue_free()


## 把 `ALL_ANIMS` 换成本实例的循环副本（场景里那份 `Animation` 是共享子资源，不能手改）
func _install_flag_pole_loop(player: AnimationPlayer) -> void:
	var source := player.get_animation(FLAG_POLE_ANIMATION)
	if source == null or source.loop_mode == Animation.LOOP_LINEAR:
		return
	var looping := source.duplicate() as Animation
	if looping == null:
		Log.warn("ZombieAnimator：旗杆动画复制不出副本，按原始资源播")
		return
	looping.loop_mode = Animation.LOOP_LINEAR
	var library := AnimationLibrary.new()
	for key: StringName in player.get_animation_list():
		var animation: Animation = looping if key == FLAG_POLE_ANIMATION else player.get_animation(key)
		if animation != null:
			library.add_animation(key, animation)
	player.remove_animation_library(&"")
	player.add_animation_library(&"", library)


## 受击闪白强度（0~1）：身体 / 头盔 / 盾牌各自一路，对应原版三层 additive 绘制
func set_hit_flash(body: float, helmet: float, shield: float) -> void:
	_set_group_flash(&"body", body)
	_set_group_flash(&"helmet", helmet)
	_set_group_flash(&"shield", shield)


## 僵尸不走基类那一路「整层一份材质」：那会把三层分组材质盖成一份，掉头盔 / 掉盾就分不出来了。
## 要闪就 `set_hit_flash()`。
func set_flash(_amount: float) -> void:
	pass


## 护甲回弹像素（0~3）：原版把渲染原点右移，这里直接加到 track 的局部 x 上
func set_hit_recoil(helmet: float, shield: float) -> void:
	_hit_recoil[&"helmet"] = maxf(helmet, 0.0)
	_hit_recoil[&"shield"] = maxf(shield, 0.0)


## 出土裁剪（原版 `Zombie::DrawReanim()` 的 `g->SetClipRect()`）：世界 y 超过这条线的像素不画。
##
## 原版把裁剪矩形折成 `clipHeight = mBodyY + min(mPhaseCounter, 40)`、画高 `191 - clipHeight`，
## 换算到节点本地就是「脚底那条线（reanim 113）再上移 0~40 px」；调用方给的是**世界 y**，
## 因为屏幕上这条线要落在墓碑格子踩实的位置，不随 `mAltitude` 漂。
## 传 `CLIP_OFF` 恢复不裁（爬完 / 中途退出都要调）。
func set_rise_clip(world_bottom: float) -> void:
	if is_equal_approx(world_bottom, _clip_bottom):
		return
	_clip_bottom = world_bottom
	_write_rise_clip()


func clear_rise_clip() -> void:
	set_rise_clip(CLIP_OFF)


## 现在是不是在裁（调试 / 回归看这个）
func has_rise_clip() -> bool:
	return _clip_bottom < CLIP_OFF


## 当前裁剪线（世界 y；`CLIP_OFF` = 不裁）
func get_rise_clip() -> float:
	return _clip_bottom


## 裁剪线写进每一份分组材质（每只僵尸自己一份，不会串到别人身上）
func _write_rise_clip() -> void:
	for material: ShaderMaterial in _flash_materials.values():
		material.set_shader_parameter(CLIP_BOTTOM_PARAM, _clip_bottom)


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
func play(anim_name: StringName, loop: bool = true, speed: float = 1.0,
		start_time: float = 0.0, blend_seconds: float = 0.0) -> bool:
	var ok := super.play(anim_name, loop, speed, start_time, blend_seconds)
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
	_apply_hit_recoil()


## 摘掉一个挂件（黄油到期 / 旗手收场时用；节点留给调用方销毁）
func detach_from_track(node: Node2D) -> void:
	if node == null:
		return
	for index in range(_attachments.size() - 1, -1, -1):
		if _attachments[index].get("node") == node:
			_attachments.remove_at(index)


## 把覆盖贴图按回对应 track 的 `Sprite2D`
func _apply_texture_overrides() -> void:
	for node_name: String in _texture_overrides:
		var sprite := _sprite_cache.get(node_name) as Sprite2D
		if sprite != null:
			sprite.texture = _texture_overrides[node_name] as Texture2D


## 让挂件跟着 track 走：`当前姿势 × 基准姿势的逆`（原版 `GetAttachmentOverlayMatrix()`）
func _sync_attachments() -> void:
	for entry: Dictionary in _attachments:
		var raw_node: Variant = entry.get("node")
		## 挂件可能已经被 queue_free（黄油到期 / 僵尸收场）：先判有效性再 cast，
		## 否则 `as Node2D` 会对已释放对象报 “Trying to cast a freed object”
		if not is_instance_valid(raw_node):
			continue
		var node := raw_node as Node2D
		var track := _sprite_cache.get(String(entry.get("track", ""))) as Sprite2D
		if node == null or track == null:
			continue
		var base: Transform2D = entry.get("base", Transform2D.IDENTITY)
		var overlay := track.transform * base.affine_inverse()
		## 原版 `AttachEffect::mOffset.m00/m11`：缩放作用在挂件自身坐标系上，再加偏移
		var attach_scale := float(entry.get("scale", 1.0))
		if not is_equal_approx(attach_scale, 1.0):
			overlay = Transform2D(overlay.x * attach_scale, overlay.y * attach_scale,
				overlay.origin)
		overlay.origin += entry.get("offset", Vector2.ZERO) as Vector2
		node.transform = overlay


## 给三层各建一份 ShaderMaterial：头盔 / 盾牌按 `ZombieParticles.TRACKS` 取 track，
## 其余 track 都算身体（原版 render group 的三层 additive 在这里合成一次绘制）
func _setup_hit_flash() -> void:
	if _sprites.is_empty() or definition == null:
		return
	_hit_flash_shader = Shader.new()
	_hit_flash_shader.code = HIT_FLASH_SHADER
	var helmet_track := String(ZombieParticles.TRACKS.get(definition.helmet_kind, &""))
	var shield_track := String(ZombieParticles.TRACKS.get(definition.shield_kind, &""))
	for sprite: Sprite2D in _sprites:
		var name_text := String(sprite.name)
		var group: StringName = &"body"
		if helmet_track != "" and name_text == helmet_track:
			group = &"helmet"
		elif shield_track != "" and name_text == shield_track:
			group = &"shield"
		_sprite_groups[name_text] = group
		if not _hit_flash.has(group):
			_hit_flash[group] = 0.0
			_hit_recoil[group] = 0.0
		sprite.material = _flash_material(group)


func _flash_material(group: StringName) -> ShaderMaterial:
	if _flash_materials.has(group):
		return _flash_materials[group] as ShaderMaterial
	var material := ShaderMaterial.new()
	material.shader = _hit_flash_shader
	material.set_shader_parameter("hit_flash", 0.0)
	## 材质可能是出土中途才建的（部件遮罩变化不走这里，但保底写一次当前裁剪线）
	material.set_shader_parameter(CLIP_BOTTOM_PARAM, _clip_bottom)
	_flash_materials[group] = material
	return material


func _set_group_flash(group: StringName, amount: float) -> void:
	var value := clampf(amount, 0.0, 1.0)
	_hit_flash[group] = value
	var material := _flash_materials.get(group) as ShaderMaterial
	if material != null:
		material.set_shader_parameter("hit_flash", value)


## 每次 advance 之后把回弹量加到 track 局部 x 上（原版是加在渲染原点上）
##
## 只在动画还在推进时加：轨道停住（倒地末帧、尸体停留）后位置不再被每帧重写，
## 再往上加就会一路漂出去。
func _apply_hit_recoil() -> void:
	if _hit_recoil.is_empty() or not is_playing():
		return
	for sprite: Sprite2D in _sprites:
		var group: StringName = _sprite_groups.get(String(sprite.name), &"body")
		var offset := float(_hit_recoil.get(group, 0.0))
		if not is_zero_approx(offset):
			sprite.position.x += offset
#endregion
