class_name DiamondCoin
extends CoinBase
## 钻石：面值 100（原版 `Coin::GetCoinValue()` 的 `COIN_DIAMOND`）。
##
## 原版是挂件动画，这里走 R2GA 转出来的 `Diamond.tscn` 循环播；
## 落地后停 15 秒才淡出（`GetDisappearTime()` 对钻石翻倍）。

const VALUE := 100
const DIAMOND_SCENE := "res://assets/reanim/coins/diamond/Diamond.tscn"
## 钻石动画名（R2GA 把整条时间轴叫 `ALL_ANIMS`）
const DIAMOND_ANIM := &"ALL_ANIMS"


func coin_value() -> int:
	return VALUE


func coin_kind() -> StringName:
	return &"diamond"


func coin_label() -> String:
	return "钻石"


func disappear_seconds() -> float:
	return DISAPPEAR_DIAMOND_SECONDS


func build_face() -> void:
	var instance := AssetRegistry.instantiate(DIAMOND_SCENE)
	var diamond := instance as Node2D
	if diamond == null:
		Log.error("钻石：场景实例化失败（%s）" % DIAMOND_SCENE)
		if instance != null:
			instance.free()
		return
	diamond.name = "Diamond"
	add_child(diamond)
	var player := diamond.get_node_or_null(^"AnimLib") as AnimationPlayer
	if player != null:
		player.play(DIAMOND_ANIM)
	_size = Vector2(68.0, 52.0)
