class_name SilverCoin
extends CoinBase
## 银币：面值 1（原版 `Coin::GetCoinValue()` 的 `COIN_SILVER`）。
##
## 外观是原版的挂件动画 `REANIM_COIN_SILVER`（`Coin_silver.reanim`）：柔光 + 背光 + 银面 +
## 阴影四条轨一起转，立面靠逐帧改横向 `sx` 模拟绕竖轴翻 —— 不是贴图旋转。
## 转面场景由 R2GA 转到 `assets/reanim/coins/silver/CoinSilver.tscn`。
## 原版落地闷响只给金币，银币不播。

const VALUE := 1
const FACE_SCENE := "res://assets/reanim/coins/silver/CoinSilver.tscn"


func coin_value() -> int:
	return VALUE


func coin_kind() -> StringName:
	return &"silver"


func coin_label() -> String:
	return "银币"


func build_face() -> void:
	make_face_anim(FACE_SCENE, COIN_BOX_SIZE)
