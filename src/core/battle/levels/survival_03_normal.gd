extends SurvivalLevel
## 生存 · 泳池（普通）：5 面旗，每阶 10 波。
func _init() -> void:
	setup_survival(SurvivalProgress.Area.POOL, SurvivalProgress.Difficulty.NORMAL)
