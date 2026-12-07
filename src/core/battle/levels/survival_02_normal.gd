extends SurvivalLevel
## 生存 · 黑夜（普通）：5 面旗，每阶 10 波。
func _init() -> void:
	setup_survival(SurvivalProgress.Area.NIGHT, SurvivalProgress.Difficulty.NORMAL)
