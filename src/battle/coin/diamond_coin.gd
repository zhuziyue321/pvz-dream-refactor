class_name DiamondCoin
extends CoinBase
## 钻石：面值 100（原版 `Coin::GetCoinValue()` 的 `COIN_DIAMOND`）。
##
## 外观是原版的挂件动画 `REANIM_DIAMOND`，这里走 R2GA 转出来的 `Diamond.tscn` 循环播；
## 原版对钻石的两笔随机：`mAnimTime = RandRangeFloat(0, 0.99)`、
## `mAnimRate = RandRangeFloat(50, 80)`（银 / 金是 `mAnimRate *= Rand(0.6, 1)`，见 `CoinBase`）。
## 落地后停 15 秒才淡出（`GetDisappearTime()` 对钻石翻倍）。

const VALUE := 100
const DIAMOND_SCENE := "res://assets/reanim/coins/diamond/Diamond.tscn"
## 判定框（原版钻石沿用 60x60，这里按贴图 68x52 报）
const DIAMOND_SIZE := Vector2(68.0, 52.0)
## 原版 `mAnimRate = RandRangeFloat(50, 80)`；reanim 的 `<fps>` 是 30，除回去就是播放速率
const DIAMOND_RATE_MIN := 50.0 / 30.0
const DIAMOND_RATE_MAX := 80.0 / 30.0


func coin_value() -> int:
	return VALUE


func coin_kind() -> StringName:
	return &"diamond"


func coin_label() -> String:
	return "钻石"


func disappear_seconds() -> float:
	return DISAPPEAR_DIAMOND_SECONDS


func build_face() -> void:
	make_face_anim(DIAMOND_SCENE, DIAMOND_SIZE, DIAMOND_RATE_MIN, DIAMOND_RATE_MAX)
