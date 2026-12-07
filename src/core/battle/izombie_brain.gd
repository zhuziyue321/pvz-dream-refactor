class_name IzombieBrain
extends Node2D
## 我是僵尸的一颗脑子（原版 `GridItem` 的 `GRIDITEM_IZOMBIE_BRAIN`）。
##
## 原版每个 `ParticleBrain` 血量记成 `mGridItemCounter = 70`，僵尸每 4 tick 咬一口、每口 -1
##（= 2.8 秒吃完）；这里换算成 280 点血、每口 4 点，节拍与 `ZombieEatComponent` 一致。
##
## 位置照原版 `Challenge::IZombieInitLevel()`：`GridToPixelX(0) - 40`、
## `GridToPixelY(0, row) + 40`，即草坪左沿外、房子门口那一列。
## 贴图 `pak/images/brain.png`（32x31），根节点就是原版 `mPosX/mPosY`。

## 一颗脑子的血量（原版 70 口 × 每口 4 点）
const MAX_HEALTH := 280

## 被吃干净时发一次（参数 = 行号）
signal eaten(lane: int)

## 所在行
var lane: int = -1
## 当前血量
var health: int = MAX_HEALTH
## 是否已经被吃 / 被砸掉
var _gone := false

var _sprite: Sprite2D = null


func setup(lane_: int, at: Vector2) -> void:
	lane = lane_
	position = at
	z_index = lane_ * Entity.Z_INDEX_STEP + 12
	_sprite = Sprite2D.new()
	_sprite.name = "Brain"
	_sprite.texture = AssetRegistry.get_texture("res://pak/images/brain.png")
	## 原版 GridItem 的绘制原点在 `mPosX/mPosY`，贴图右下对齐；这里保持左上对齐
	_sprite.centered = false
	add_child(_sprite)


func is_alive() -> bool:
	return not _gone and health > 0


## 被咬一口：返回 true = 这一口把脑子吃完了
func take_bite(amount: int) -> bool:
	if not is_alive():
		return false
	health = maxi(health - maxi(amount, 0), 0)
	if health > 0:
		return false
	_gone = true
	visible = false
	eaten.emit(lane)
	queue_free()
	return true


## 被巨人一锤砸扁（原版 `GRIDITEM_STATE_BRAIN_SQUISHED`，直接算吃掉）
func squish() -> void:
	if not is_alive():
		return
	health = 0
	_gone = true
	visible = false
	eaten.emit(lane)
	queue_free()
