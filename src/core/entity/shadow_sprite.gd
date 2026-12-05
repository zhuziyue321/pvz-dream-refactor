class_name ShadowSprite
extends Sprite2D
## 角色脚下的一块影子（原版 `Plant::DrawShadow()` / `Zombie::DrawShadow()` 画出来的那张图）。
##
## 固定用原版两张图：白天 `plantshadow.png`、夜晚 `plantshadow2.png`（86x36，中心锚点，
## 原版 `TodDrawImageCelCenterScaledF` 也是按中心摆放）。位置 / 缩放来自 `ShadowProfile`。
##
## 为什么挂在角色根节点下、排在动画播放器前面：原版是「先画影子再画身体」，
## 同层同 z 的兄弟节点按子节点顺序绘制，先加的就是后面那层。
##
## 朝向翻转：原版僵尸往回走时影子偏移另有手调值（`IsWalkingBackwards()` 分支），
## 这里统一按「镜像」近似 —— 身体镜像时偏移 x 取反，贴图本身左右对称，不用翻。

## 白天影子（原版 `IMAGE_PLANTSHADOW`）
const DAY_TEXTURE := "res://pak/images/plantshadow.png"
## 夜晚影子（原版 `IMAGE_PLANTSHADOW2`）
const NIGHT_TEXTURE := "res://pak/images/plantshadow2.png"

## 未镜像时的本地偏移
var _offset := Vector2.ZERO
## 身体是否镜像（`facing` 与原画朝向相反）
var _mirrored := false
## 是否夜晚场景
var _night := false


## 套上一份影子参数并换成当前日夜的贴图
func apply(profile: ShadowProfile) -> void:
	if profile == null:
		return
	visible = profile.visible
	_offset = profile.offset
	scale = Vector2(profile.scale_factor, profile.scale_factor)
	_apply_position()
	_apply_texture()


## 身体镜像时把偏移 x 取反（影子不跟着 Body 的 scale 翻）
func set_mirrored(mirrored: bool) -> void:
	_mirrored = mirrored
	_apply_position()


## 切换白天 / 夜晚贴图（原版 `StageIsNight()` 选 `IMAGE_PLANTSHADOW2`）
func set_night(night: bool) -> void:
	_night = night
	_apply_texture()


func _apply_position() -> void:
	position = Vector2(-_offset.x if _mirrored else _offset.x, _offset.y)


func _apply_texture() -> void:
	texture = AssetRegistry.get_texture(NIGHT_TEXTURE if _night else DAY_TEXTURE)
