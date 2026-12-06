class_name GoldCoin
extends CoinBase
## 金币：面值 5（原版 `Coin::GetCoinValue()` 的 `COIN_GOLD`）。
##
## 静态贴图 + 背后 `CoinGlow`（原版 `Coin::Draw()` 就这么画，金币没有旋转动画），
## 落地会补一声 `FOLEY_MONEYFALLS` 闷响。

const VALUE := 5
const TEXTURE := "res://pak/reanim/coin_gold_dollar.png"


func coin_value() -> int:
	return VALUE


func coin_kind() -> StringName:
	return &"gold"


func coin_label() -> String:
	return "金币"


func plays_land_sound() -> bool:
	return true


func build_face() -> void:
	make_coin_face(TEXTURE)
