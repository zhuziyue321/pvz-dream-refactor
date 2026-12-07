extends SurvivalLevel
## 生存 · 屋顶（困难）：10 面旗，每阶 20 波。
func _init() -> void:
	setup_survival(SurvivalProgress.Area.ROOF, SurvivalProgress.Difficulty.HARD)
