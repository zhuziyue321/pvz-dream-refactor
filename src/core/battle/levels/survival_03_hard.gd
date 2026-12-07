extends SurvivalLevel
## 生存 · 泳池（困难）：10 面旗，每阶 20 波。
func _init() -> void:
	setup_survival(SurvivalProgress.Area.POOL, SurvivalProgress.Difficulty.HARD)
