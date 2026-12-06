class_name Ladder
extends Node2D
## 场上的一把梯子（原版 `GridItem` 的 `GRIDITEM_LADDER`）：只做贴图，不参与碰撞。
##
## 梯子由梯子僵尸架在坚果 / 高坚果 / 南瓜头那一格；之后任何地面僵尸走到这格都不再啃植物，
## 改从梯子上翻过去（见 `ZombieClimbComponent`）。植物被吃掉 / 铲掉后梯子仍留在格子上，
## 直到本场结束 —— 与原版 `GridItem` 同生命周期。
##
## 贴图用 `Zombie_ladder_5.png`（原版 `GridItem::DrawLadder()` 的 `IMAGE_REANIM_ZOMBIE_LADDER_5`），
## 画在格子左上 `(25, -4)`、缩放 0.8。

const TEXTURE_PATH := "res://pak/reanim/Zombie_ladder_5.png"
## 原版 `DrawLadder()` 的贴图偏移与缩放
const DRAW_OFFSET := Vector2(25.0, -4.0)
const DRAW_SCALE := 0.8
## 压在植物（行步长 +10）之上、僵尸（+30）之下
const Z_OFFSET := 20

var lane := 0
var col := 0

var _sprite: Sprite2D = null


## 在 `at`（格子左上角，战场坐标）摆一把梯子
func setup(grid_lane: int, grid_col: int, at: Vector2) -> void:
	lane = grid_lane
	col = grid_col
	position = at
	z_index = lane * Entity.Z_INDEX_STEP + Z_OFFSET
	_sprite = Sprite2D.new()
	_sprite.name = "Sprite"
	_sprite.centered = false
	_sprite.texture = AssetRegistry.get_texture(TEXTURE_PATH)
	_sprite.position = DRAW_OFFSET
	_sprite.scale = Vector2(DRAW_SCALE, DRAW_SCALE)
	add_child(_sprite)
