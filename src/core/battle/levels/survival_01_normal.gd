extends SurvivalLevel
## 生存 · 白天（普通）：5 面旗，每阶 10 波。
func _init() -> void:
	setup_survival(SurvivalProgress.Area.DAY, SurvivalProgress.Difficulty.NORMAL)
