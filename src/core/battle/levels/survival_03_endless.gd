extends SurvivalLevel
## 生存 · 泳池（无限）：不限旗数，每阶 20 波，记录最高旗数。
func _init() -> void:
	setup_survival(SurvivalProgress.Area.POOL, SurvivalProgress.Difficulty.ENDLESS)
