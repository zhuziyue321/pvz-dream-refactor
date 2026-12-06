class_name GraveStone
extends Node2D
## 夜晚关的墓碑（原版 `GridItemType::GRIDITEM_GRAVESTONE`，`Lawn/GridItem.cpp`）。
##
## 一棵墓碑只管两件事：**画自己**（从土里升起来 / 被咬咬碑啃掉）与**占住这一格**
## （`BattleManager` 拿它挡种植）。「最后一波之后从墓碑里爬僵尸」也归管理器调度，
## 本类只回答 `is_risen()`。
##
## 贴图：`assets/image/battle/tombstones.png`（5 列 × 4 行，每格 86×91，RGBA）画墓碑，
## `pak/images/Tombstone_mounds.png`（同尺寸）画土包，两层的 `look` 一致。
## pak 里墓碑是 `Tombstones.jpg`（彩图，黑底）+ `Tombstones_.png`（灰度蒙版）两张，
## `_` 结尾的蒙版不能直接当贴图画（那是一整块白色剪影），所以离线烘进 alpha 存到 assets。
## 原版 `DrawGraveStone()` 的落点 = 格子左上 + (-4, -9)，底边压在格子底边上方 9 px：
##   · `look` 决定用第几列 / 第几行（原版 `mGridCelLook` / `mGridCelRow`）：
##     顶行（`lane == 0`）固定第 1 行，特殊墓碑（`GRIDITEM_STATE_GRAVESTONE_SPECIAL`）取第 0 行，
##     其余取第 2~3 行；每关会随机挑一座变特殊（原版 `Board::PickSpecialGraveStone()`）；
##   · 升起时只露上半段（原版 `TodAnimateCurve(0, 100, counter, 1000, 0, EASE_IN_OUT)`
##     折出来的可见高度），高度到 91 就是完全立起来。
##
## 与原版的差异：
##   · 原版用 `mGridItemCounter` 从 -Rand(50) 涨到 100（0.5~1.5 秒）驱动升起；
##     这里等价成「随机 0~0.5 秒延迟 + 1 秒缓入缓出」，可见高度曲线相同；
##   · 被咬掉时原版只是 `mDead` + 淡出；这里同样淡出 0.5 秒再 `queue_free()`。

## 升起完成时发一次（管理器据此放「最后一波之后的墓碑僵尸」）
signal risen()
## 从场上消失（淡出结束 / 立刻移除）时发一次
signal removed()

## 墓碑 / 土包贴图（同尺寸、同切格）
const TOMBSTONE_TEXTURE := "res://assets/image/battle/tombstones.png"
const MOUND_TEXTURE := "res://pak/images/Tombstone_mounds.png"
## 每格像素（原版 `IMAGE_TOMBSTONES` 430x364 = 5 列 × 4 行）
const CEL_SIZE := Vector2(86.0, 91.0)
## 列数（原版 `NUM_MOUNDS` / 墓碑图的列数）
const LOOK_COLUMNS := 5
## 相对格子左上的绘制偏移（原版 `DrawGraveStone()` 的 (-4, -9)）
const DRAW_OFFSET := Vector2(-4.0, -9.0)
## 升起前的随机延迟上限（原版 `mGridItemCounter = -Rand(50)`，0~0.5 秒）
const RISE_DELAY_MAX := 0.5
## 升起时长（原版 counter 从 0 长到 100 tick）
const RISE_SECONDS := 1.0
## 被咬掉后的淡出时长
const FADE_SECONDS := 0.5
## 升起时扬起的土（`pak/particles/GraveStoneRise.xml`）
const RISE_PARTICLE := {
	"texture": "res://pak/images/dirtsmall.png",
	"cols": 8,
	"rows": 2,
	"row": 1,
	"frames": 8,
	"count": 8,
	"duration": 30.0,
	"duration_max": 40.0,
	"system_duration": 120.0,
	"scale_min": 0.7,
	"scale_max": 0.9,
	"box_x": [0.0, 75.0],
	"box_y": [-25.0, 25.0],
	"speed_min": 100.0,
	"speed_max": 200.0,
	"angle_min": 150.0,
	"angle_max": 210.0,
	"friction_x": 0.02,
	"friction_y": 0.02,
	"accel_y": 5.0,
	"spin_min": -1720.0,
	"spin_max": 1720.0,
	"random_launch_spin": true,
	"alpha_fade_from": 0.92,
	"random_angle": false,
}

## 墓碑节点组（原版 `GetGraveStoneAt()` 的替代：咬咬碑按组找本格墓碑）
const GRAVESTONE_GROUP := &"pvz:gravestone"

## 所在行 / 列（-1 = 还没摆）
var lane: int = -1
var col: int = -1
## 墓碑 / 土包的切格（列 0..4，行 0..3）
var look: int = 0

var _tombstone: Sprite2D = null
var _mound: Sprite2D = null
## 升起前还要等多久 / 已经升起多少（0~1）
var _delay_left := 0.0
var _rise := 0.0
var _risen := false
## 淡出剩余秒数（> 0 = 正在消失）
var _fade_left := 0.0
var _dying := false


## 摆到一格：`look` 决定切格，[param delay] 是升起前的随机等待（原版 `Rand(50)` 那一段）
func setup(lane_: int, col_: int, look_: int, delay: float = -1.0) -> void:
	lane = lane_
	col = col_
	look = maxi(look_, 0)
	_delay_left = randf_range(0.0, RISE_DELAY_MAX) if delay < 0.0 else maxf(delay, 0.0)
	add_to_group(GRAVESTONE_GROUP)
	_build_sprites()
	_apply_visible_height(0.0)
	set_process(true)


func _ready() -> void:
	if _tombstone == null:
		_build_sprites()
		_apply_visible_height(_rise * CEL_SIZE.y)


#region 施工
func _build_sprites() -> void:
	if _tombstone != null:
		return
	var tombstone_texture := AssetRegistry.get_texture(TOMBSTONE_TEXTURE)
	var mound_texture := AssetRegistry.get_texture(MOUND_TEXTURE)
	if tombstone_texture == null or mound_texture == null:
		Log.error("墓碑：取不到贴图（%s / %s）" % [TOMBSTONE_TEXTURE, MOUND_TEXTURE])
		return
	_tombstone = _make_layer(tombstone_texture, "Tombstone")
	_mound = _make_layer(mound_texture, "Mound")
	## 土包压在墓碑下面（原版先画 mound 再画 tombstone）
	move_child(_mound, 0)


func _make_layer(texture: Texture2D, node_name: String) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.name = node_name
	sprite.texture = texture
	sprite.centered = false
	sprite.region_enabled = true
	add_child(sprite)
	return sprite
#endregion


#region 每帧
func _process(delta: float) -> void:
	if _dying:
		_fade_left -= delta
		modulate.a = clampf(_fade_left / FADE_SECONDS, 0.0, 1.0)
		if _fade_left <= 0.0:
			_finish_remove()
		return
	if _risen or delta <= 0.0:
		return
	if _delay_left > 0.0:
		_delay_left -= delta
		return
	var previous := _rise
	_rise = minf(_rise + delta / RISE_SECONDS, 1.0)
	## 原版缓入缓出：两头慢、中间快（`TodCurves::CURVE_EASE_IN_OUT`）
	_apply_visible_height(_ease_in_out(_rise) * CEL_SIZE.y)
	if previous <= 0.0 and _rise > 0.0:
		_play_rise_particle()
	if _rise >= 1.0 and not _risen:
		_risen = true
		risen.emit()


## 原版 `TodAnimateCurve` 的 EASE_IN_OUT（t 为 0~1 的进度）
static func _ease_in_out(t: float) -> float:
	var clamped := clampf(t, 0.0, 1.0)
	if clamped < 0.5:
		return 2.0 * clamped * clamped
	return 1.0 - 2.0 * (1.0 - clamped) * (1.0 - clamped)


## 按当前可见高度切两块贴图：上沿贴齐、下沿压在地面（原版 `DrawImageCelF` 的 height 参数）
func _apply_visible_height(height: float) -> void:
	var visible := clampf(height, 0.0, CEL_SIZE.y)
	var cel := Vector2(float(look % LOOK_COLUMNS) * CEL_SIZE.x,
		float((look / LOOK_COLUMNS) % 4) * CEL_SIZE.y)
	for sprite: Sprite2D in [_mound, _tombstone]:
		if sprite == null:
			continue
		sprite.visible = visible > 0.5
		sprite.region_rect = Rect2(cel, Vector2(CEL_SIZE.x, visible))
		sprite.position = Vector2(0.0, CEL_SIZE.y - visible)


func _play_rise_particle() -> void:
	var parent := get_parent()
	if parent == null:
		return
	## 落点 = 格子中心贴近地面（节点原点在格子左上 + DRAW_OFFSET，换回格子坐标）
	TodParticle.spawn(parent,
		position + Vector2(CEL_SIZE.x * 0.5 - DRAW_OFFSET.x, CEL_SIZE.y - DRAW_OFFSET.y),
		RISE_PARTICLE)
#endregion


#region 查询 / 收场
## 已经完整立起来（原版 `mGridItemCounter >= 100`：最后一波之后才从这里爬僵尸）
func is_risen() -> bool:
	return _risen


## 正在消失 / 已经消失
func is_dying() -> bool:
	return _dying


## 变成特殊墓碑（原版 `Board::PickSpecialGraveStone()` 写 `GRIDITEM_STATE_GRAVESTONE_SPECIAL`）：
## 贴图换第 0 行那批带字的墓碑，只影响外观；顶行墓碑原版仍画第 1 行（`DrawGraveStone()` 先判 `mGridY == 0`）。
func make_special() -> void:
	if lane == 0:
		return
	look = look % LOOK_COLUMNS
	if _tombstone != null:
		_apply_visible_height(_ease_in_out(_rise) * CEL_SIZE.y)


## 被咬咬碑啃掉（原版 `GridItemDie()`）：淡出后移除
func die() -> void:
	if _dying:
		return
	_dying = true
	_fade_left = FADE_SECONDS


## 咬咬碑组件按组找到本格墓碑后调这个名字（`PlantGraveBusterComponent._eat_gravestone()`）
func remove_grave() -> void:
	die()


## 立刻移除（清场 / 换关时用）
func remove_now() -> void:
	if _dying:
		return
	_finish_remove()


func _finish_remove() -> void:
	_dying = true
	set_process(false)
	removed.emit()
	queue_free()
#endregion
