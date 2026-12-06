class_name SilverCoin
extends CoinBase
## 银币：面值 1（原版 `Coin::GetCoinValue()` 的 `COIN_SILVER`）。
##
## 外观与金币同一套（静态贴图 + `CoinGlow`），只是贴图换成银色；
## 原版落地闷响只给金币，银币不播。

const VALUE := 1
const TEXTURE := "res://pak/reanim/coin_silver_dollar.png"


func coin_value() -> int:
	return VALUE


func coin_kind() -> StringName:
	return &"silver"


func coin_label() -> String:
	return "银币"


func build_face() -> void:
	make_coin_face(TEXTURE)
