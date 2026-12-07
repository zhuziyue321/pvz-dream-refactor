extends SurvivalLevel
## 生存 · 黑夜（困难）：10 面旗，每阶 20 波。
func _init() -> void:
	setup_survival(SurvivalProgress.Area.NIGHT, SurvivalProgress.Difficulty.HARD)
