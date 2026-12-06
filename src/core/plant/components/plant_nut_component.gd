class_name PlantNutComponent
extends PlantBehaviorComponent
## 坚果墙：照原版 `Plant::AnimateNuts()` 的「三段裂纹脸」+ 裂纹出现那一下的大碎屑。
##
## 原版不是换整张图，而是把 `anim_face` 轨的贴图**覆盖**掉（`SetImageOverride("anim_face", ...)`）：
##   · 血量 < 2/3 → `Wallnut_cracked1`（100x100，整颗带裂纹 + 裂开的表情）；
##   · 血量 < 1/3 → `Wallnut_cracked2`；
##   · 回满血（只有修改器能回）→ 撤掉覆盖，回 `Wallnut_body`。
## 换的那一档还会在 `(mX + 40, mY + 10)` 撒一把 `PARTICLE_WALLNUT_EAT_LARGE`。
##
## 移植口径：`Wallnut.reanim` 里整颗坚果就是 `anim_face` 这一轨（`IMAGE_REANIM_WALLNUT_BODY`、
## 0.7 缩放 + 摇晃），`anim_idle` 是空轨（原版给高坚果留的覆盖口）。所以这里直接每帧把
## `Anim_face` 的 `texture` 顶掉 —— 姿势 / 摇晃 / 眨眼仍由动画轨道给，位置天然对齐；
## 动画播放器每帧都会重新写贴图，所以必须每帧重顶，和原版「override 一直挂着」等价。

## 原版 `IMAGE_REANIM_WALLNUT_BODY / CRACKED1 / CRACKED2`
const NUT_TEXTURES := [
	"res://pak/reanim/Wallnut_body.png",
	"res://pak/reanim/Wallnut_cracked1.png",
	"res://pak/reanim/Wallnut_cracked2.png",
]
## 原版覆盖的是「脸」那条轨道
const FACE_TRACK := &"Anim_face"
## 原版 `PARTICLE_WALLNUT_EAT_LARGE`（`WallnutEatLarge.xml`）：整条系统总共 6 颗
const CRACK_PARTICLES := {
	"texture": "res://pak/particles/WallnutParticlesLarge.png",
	"cols": 5,
	"rows": 1,
	"row": 0,
	"frames": 5,
	"count": 6,
	"system_duration": 200,
	"duration_min": 30.0,
	"duration_max": 60.0,
	"scale_min": 0.9,
	"scale_max": 1.1,
	"speed_min": 100.0,
	"speed_max": 120.0,
	"angle_min": 180.0,
	"angle_max": 210.0,
	"box_x": [-30.0, 10.0],
	"box_y": [-10.0, 30.0],
	"accel_y": 8.0,
	"spin_min": -600.0,
	"spin_max": 600.0,
	"random_launch_spin": true,
	"particle_alpha_fade_from": 0.8,
	"alpha_fade_from": 0.8,
}
## 粒子落点 `(mX + 40, mY + 10)`、层级 `mRenderOrder + 4`
const CRACK_PARTICLE_OFFSET := Vector2(40.0, 10.0)
const CRACK_PARTICLE_Z_OFFSET := 4

## 当前的裂纹档（0 = 完好 / 1 = 一档 / 2 = 二档）
var _stage := 0
var _face: Sprite2D = null
var _textures: Array[Texture2D] = []
## 覆盖哪条轨道 / 碎屑落点：坚果墙是 `Anim_face` + (40, 10)，高坚果是 `Anim_idle` + 同一点
var _crack_track := FACE_TRACK
var _particle_offset := CRACK_PARTICLE_OFFSET
var _particle_definition: Dictionary = CRACK_PARTICLES


func _ready() -> void:
	## 排在 `PlantAnimator` 之后：每帧先让动画写自己的贴图，再顶掉这一帧的
	process_priority = 20
	if plant == null or plant.animator == null:
		return
	_crack_track = StringName(param(&"crack_track", FACE_TRACK))
	var paths: Array = param(&"crack_textures", NUT_TEXTURES)
	for path: Variant in paths:
		_textures.append(AssetRegistry.get_texture(String(path)))
	var offset: Variant = param(&"particle_offset", CRACK_PARTICLE_OFFSET)
	if offset is Vector2:
		_particle_offset = offset
	var particle: Variant = param(&"particles", null)
	if particle is Dictionary:
		_particle_definition = particle
	_face = plant.animator.get_sprite(_crack_track)
	if _face == null:
		Log.warn("坚果：场景里没有 %s 轨道，裂纹不生效" % _crack_track)
		return
	_stage = _crack_stage()
	_apply_texture(_stage)


func _process(_delta: float) -> void:
	if not is_active() or _face == null:
		return
	var stage := _crack_stage()
	if stage > 0:
		## 动画播放器每帧都会把轨道贴图写回来，这里必须每帧重顶
		_face.texture = _textures[stage]
	if stage == _stage:
		return
	_stage = stage
	if stage > 0:
		_spawn_crack_particles()


## 原版 `AnimateNuts()` 的整数除法口径：`< max / 3` → 二档，`< max * 2 / 3` → 一档
func _crack_stage() -> int:
	if plant == null or plant.health == null:
		return 0
	var maximum := plant.health.maximum
	var current := plant.health.current
	if maximum <= 0:
		return 0
	@warning_ignore("integer_division")
	var second := maximum / 3
	@warning_ignore("integer_division")
	var first := maximum * 2 / 3
	if current < second:
		return 2
	if current < first:
		return 1
	return 0


## 换档：顶贴图（0 档回原图，等于撤掉原版的 override）
func _apply_texture(stage: int) -> void:
	if _face != null and stage >= 0 and stage < _textures.size():
		_face.texture = _textures[stage]


func _spawn_crack_particles() -> void:
	if plant == null or not plant.is_inside_tree():
		return
	var parent := plant.get_parent()
	if parent == null:
		return
	var definition: Dictionary = _particle_definition.duplicate()
	definition["z_index"] = plant.z_index + CRACK_PARTICLE_Z_OFFSET
	TodParticle.spawn(parent, plant.position + _particle_offset, definition)
