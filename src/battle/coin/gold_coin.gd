class_name GoldCoin
extends CoinBase
## 金币：面值 5（原版 `Coin::GetCoinValue()` 的 `COIN_GOLD`）。
##
## 外观是原版的挂件动画 `REANIM_COIN_GOLD`（`Coin_gold.reanim`）：柔光 + 背光 + 金面 +
## 阴影四条轨一起转，立面靠逐帧改横向 `sx` 模拟绕竖轴翻 —— 不是贴图旋转。
## 转面场景由 R2GA 转到 `assets/reanim/coins/gold/CoinGold.tscn`。
## 落地会补一声 `FOLEY_MONEYFALLS` 闷响。

const VALUE := 5
const FACE_SCENE := "res://assets/reanim/coins/gold/CoinGold.tscn"


func coin_value() -> int:
	return VALUE


func coin_kind() -> StringName:
	return &"gold"


func coin_label() -> String:
	return "金币"


func plays_land_sound() -> bool:
	return true


func build_face() -> void:
	make_face_anim(FACE_SCENE, COIN_BOX_SIZE)
