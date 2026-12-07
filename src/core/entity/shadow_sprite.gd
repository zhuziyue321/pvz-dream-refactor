class_name ShadowSprite
extends Sprite2D
## 角色脚下的一块影子（原版 `Plant::DrawShadow()` / `Zombie::DrawShadow()` 画出来的那张图）。
##
## 固定用原版两张图：白天 `plantshadow.png`、夜晚 `plantshadow2.png`，都是 86x36。
##
## 锚点：原版 `TodDrawImageCelCenterScaledF()` 把 cel 的**中心**放在
## `(theOffsetX + aShadowOffsetX + celW/2, theOffsetY + aShadowOffsetY + celH/2)`
## （`scale == 1` 走 `DrawImageF()` 时左上角正好落在 offset 上，缩放时也绕中心走，
## 两种分支的中心一致）。所以 `ShadowProfile.offset` 按原版当**左上角**给，
## 绘制时把贴图中心摆到 `offset + (43, 18)`，不能直接把 offset 当中心 —— 会整体偏左 43、偏上 18。
##
## 为什么挂在角色根节点下、排在动画播放器前面：原版是「先画影子再画身体」，
## 同层同 z 的兄弟节点按子节点顺序绘制，先加的就是后面那层。
##
## 朝向翻转：原版僵尸往回走时影子偏移另有手调值（`IsWalkingBackwards()` 分支），
## 这里统一按「镜像」近似 —— 身体镜像时中心 x 取反 + 水平翻转，贴图本身左右对称。

## 影子贴图尺寸（`plantshadow.png` / `plantshadow2.png`）
const TEXTURE_SIZE := Vector2(86.0, 36.0)
## 白天影子（原版 `IMAGE_PLANTSHADOW`）
const DAY_TEXTURE := "res://pak/images/plantshadow.png"
## 夜晚影子（原版 `IMAGE_PLANTSHADOW2`）
const NIGHT_TEXTURE := "res://pak/images/plantshadow2.png"

## 影子中心（已含贴图半尺寸；未镜像）
var _center := Vector2.ZERO
## 影子缩放（原版 `aScale`）
var _scale_factor := 1.0
## 竖向额外缩放（原版个别分支只改 `aScaleY`，如屋顶清洁车 1.2）
var _scale_y_factor := 1.0
## 身体是否镜像（`facing` 与原画朝向相反）
var _mirrored := false
## 是否夜晚场景
var _night := false


## 套上一份影子参数并换成当前日夜的贴图
func apply(profile: ShadowProfile) -> void:
	if profile == null:
		return
	visible = profile.visible
	## 原版按中心摆、按中心缩放
	centered = true
	_center = profile.offset + TEXTURE_SIZE * 0.5
	_scale_factor = profile.scale_factor
	_scale_y_factor = profile.scale_y_factor
	_apply_position()
	_apply_texture()


## 身体镜像时把影子镜像到另一边（影子不跟着 Body 的 scale 翻）
func set_mirrored(mirrored: bool) -> void:
	_mirrored = mirrored
	_apply_position()


## 改影子缩放（原版 `aScale` 会随状态变：土豆雷埋着 0.65、起身从 0.65 长到 1）
func set_scale_factor(value: float) -> void:
	_scale_factor = value
	_apply_position()


## 改影子左上角偏移（原版 `DrawShadow()` 的 `aShadowOffsetX/Y`）：小小大僵尸要左让 `20 - 20s`
## 名字别叫 `set_offset`：`Sprite2D` 自带同名原生方法，重写会被判「不会被引擎调用」而按错误打包
func set_shadow_offset(offset: Vector2) -> void:
	_center = offset + TEXTURE_SIZE * 0.5
	_apply_position()


## 切换白天 / 夜晚贴图（原版 `StageIsNight()` 选 `IMAGE_PLANTSHADOW2`）
func set_night(night: bool) -> void:
	_night = night
	_apply_texture()


func _apply_position() -> void:
	if _mirrored:
		scale = Vector2(-_scale_factor, _scale_factor * _scale_y_factor)
		position = Vector2(-_center.x, _center.y)
		return
	scale = Vector2(_scale_factor, _scale_factor * _scale_y_factor)
	position = _center


func _apply_texture() -> void:
	texture = AssetRegistry.get_texture(NIGHT_TEXTURE if _night else DAY_TEXTURE)
