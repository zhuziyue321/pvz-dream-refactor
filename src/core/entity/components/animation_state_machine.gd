class_name AnimationStateMachine
extends Node
## 实体动画状态机：「现在画面播哪一段」的唯一真相源，植物 / 僵尸共用（`Entity.anim_state`）。
##
## 为什么需要：切换动画原本散在宿主与各行为组件里（植物 `play_idle/play_shoot`、
## 僵尸 `play_walk/play_eat`、大嘴花自己 `play_action`），「一次性动作播完回哪个状态」
## 「倒地之后谁都不许盖掉」全靠各自约定。收进这里后：
##   · 状态 = 角色名 + 循环口径 + 倍率 + 回退状态（+ 可选的可见并集）；
##   · 一次性状态播完自动回退到 `fallback`；没有 `fallback` 就停在末帧；
##   · `locked` 状态（倒地）不被普通切换覆盖，只能 `force` / `unlock()`。
##
## **行为状态仍归宿主**（`Zombie.State`、大嘴花的 `_state`）：本组件只答「画面在播哪一段」，
## 不参与「能不能走 / 能不能咬」这类判定（红线 6）。
##
## 状态里的 `role` / `speed` 可以写 `Callable`：僵尸走路角色（撑杆跳 `run` → `walk`）
## 和倍率（`mVelX` / 冰冻）都是现算的，登记时只能给「怎么算」。
##
## 用法（`Entity` 装配时自动建好并调 `setup()`）：
##   anim_state.register(&"walk", &"walk", true, Callable(self, "_walk_speed"))
##   anim_state.register(&"shoot", &"shoot", false, 1.0, &"idle")
##   anim_state.play(&"walk")

## 状态真的变了才发（重播同一状态不发）；参数是「旧状态 → 新状态」
signal state_changed(previous: StringName, next_state: StringName)
## 一次性状态播完（回退之前发；参数是刚播完的状态名）
signal state_finished(finished_state: StringName)

## `play()` 的 `speed` 参数取这个值 = 用登记时的倍率
const NO_SPEED := -1.0

## 宿主实体（`Entity`）；`setup()` 之后才有
var host: Entity = null

## 宿主播放器（`PlantAnimator` / `ZombieAnimator` / 子弹的 `ReanimAnimator`）
var _animator: ReanimAnimator = null
## 状态表：状态名 → {role, loop, speed, fallback, locked, union}
var _states: Dictionary = {}
## 当前状态名；空 = 不在任何状态
var _current: StringName = &""
## 当前状态正在播的完整动画名（判断 `animation_finished` 是不是本状态发出来的）
var _playing_name: StringName = &""
## 当前状态的回退状态（空 = 播完停在末帧）
var _fallback: StringName = &""
## 当前状态是否锁定（倒地这类终态，普通切换打不动）
var _locked := false
## 当前状态要求的可见并集角色（退出时清掉）
var _union_roles: Array[StringName] = []


## 绑定宿主与它的播放器；`Entity._setup_entity()` 在 animator 建好后调
func setup(host_: Entity) -> void:
	host = host_
	var target: ReanimAnimator = host.animator if host != null else null
	if target == null:
		Log.warn("AnimationStateMachine：宿主没有动画宿主，状态机只能空转")
		return
	_animator = target
	if not _animator.animation_finished.is_connected(_on_animation_finished):
		_animator.animation_finished.connect(_on_animation_finished)


#region 登记 / 查询
## 登记一个动画状态
##
## [param state] 状态名（调用方自己定的角色名，如 `&"walk"` / `&"die"`）
## [param role] 角色名或 `Callable`（返回角色名）；播放走 `animator` 的别名表
## [param loop] 是否循环；`false` = 一次性，播完看 [param fallback]
## [param speed] 播放倍率或 `Callable`（返回 float）；1.0 = reanim 原始帧率
## [param fallback] 一次性播完后自动切过去的状态（空 = 停在末帧）
## [param locked] 是否终态（倒地）：普通 `play()` 不许覆盖
## [param union_roles] 可见并集：这些角色亮过的部件一起显示（植物「动作 + 待机」用）
func register(state: StringName, role: Variant, loop: bool = true, speed: Variant = 1.0,
		fallback: StringName = &"", locked: bool = false,
		union_roles: Array = []) -> void:
	if state == &"":
		Log.error("AnimationStateMachine：状态名为空，登记被拒绝")
		return
	_states[state] = {
		"role": role,
		"loop": loop,
		"speed": speed,
		"fallback": fallback,
		"locked": locked,
		"union": union_roles.duplicate(),
	}


func has_state(state: StringName) -> bool:
	return _states.has(state)


func get_current_state() -> StringName:
	return _current


## 当前状态正在播的完整动画名（`&"Zombie_walk"`）；不在状态 / 没播起来时是空
func get_current_animation() -> StringName:
	return _playing_name


func is_in_state(state: StringName) -> bool:
	return _current == state


func is_locked() -> bool:
	return _locked


func is_playing() -> bool:
	return _animator != null and _animator.is_playing()
#endregion


#region 播放
## 切到某个状态并播放；返回是否播起来了（没登记 / 没动画 / 被锁都会拒）
##
## [param force] 越过 `locked` 锁
## [param restart] 状态名相同也重播（冰冻开始 / 结束这类倍率变化走它）
## [param speed] >= 0 时覆盖登记倍率（植物开火由组件按 `shoot_fps` 现算）
## [param blend_seconds] > 0 时从当前画面姿势混过去（原版 `theBlendTime`；僵尸倒地要混 20 帧）
func play(state: StringName, force: bool = false, restart: bool = false,
		speed: float = NO_SPEED, blend_seconds: float = 0.0) -> bool:
	if state == &"":
		return false
	var raw: Variant = _states.get(state)
	if raw == null:
		Log.warn("AnimationStateMachine：没有登记状态 %s" % String(state))
		return false
	if _animator == null:
		Log.warn("AnimationStateMachine：没有播放器，状态 %s 播不了" % String(state))
		return false
	if _locked and state != _current and not force:
		return false
	var entry: Dictionary = raw
	var role := _to_role(_resolve(entry.get("role", &"")))
	if role == &"":
		Log.warn("AnimationStateMachine：状态 %s 没有角色" % String(state))
		return false
	var anim_name := _animator.resolve_role_name(role)
	if anim_name == &"":
		Log.warn("AnimationStateMachine：状态 %s 的角色 %s 没有动画"
			% [String(state), String(role)])
		return false
	var loop := bool(entry.get("loop", true))
	var rate := speed if speed >= 0.0 else float(_resolve(entry.get("speed", 1.0)))
	## 同状态同动画且还在播：不必打断（外部直连播了别的动画时 `_playing_name` 对不上，会重播）
	if _current == state and not restart and _playing_name == anim_name \
			and _animator.is_playing():
		return true
	var previous := _current
	_leave_state()
	if not _animator.play_role(role, loop, rate, blend_seconds):
		_current = &""
		_playing_name = &""
		_fallback = &""
		_locked = false
		return false
	_current = state
	_playing_name = anim_name
	_fallback = StringName(entry.get("fallback", &""))
	_locked = bool(entry.get("locked", false))
	_enter_state(entry)
	if previous != state:
		state_changed.emit(previous, state)
	return true


## 重播当前状态（倍率按登记值现算）：需要从第 0 帧重来的时候用
func replay(speed: float = NO_SPEED) -> bool:
	if _current == &"":
		return false
	return play(_current, false, true, speed)


## 倍率变了但动作不变（冰冻开始 / 结束、速度变化）：只写播放器倍率，**不重播**
##
## 原版 `Zombie::ApplyAnimRate()` 改的是 `mAnimRate`，`mAnimTime` 原地继续；
## 走 `replay()` 会把走 / 吃拉回第 0 帧，看着就是「减速那一下动画跳了一下」。
func refresh_speed() -> bool:
	if _current == &"" or _animator == null:
		return false
	var raw: Variant = _states.get(_current)
	if raw == null:
		return false
	var entry: Dictionary = raw
	_animator.set_play_rate(float(_resolve(entry.get("speed", 1.0))))
	return true


## 外部直接播了别的动画（`Entity.play_animation()`）：状态机不再认自己记的那一段
##
## 不清 `locked`：倒地后有人手播别的动画，也不该把终态解开。
func mark_external() -> void:
	_current = &""
	_playing_name = &""
	_fallback = &""
	_clear_union()


## 显式停：回「不在任何状态」，并解锁
func reset() -> void:
	_current = &""
	_playing_name = &""
	_fallback = &""
	_locked = false
	_clear_union()


## 锁 / 解锁终态（宿主死亡流程用；`play(..., force)` 也能越过）
func lock() -> void:
	_locked = true


func unlock() -> void:
	_locked = false
#endregion


#region 内部
## 退出当前状态：清可见并集（`AnimationPlayer` 每帧写 `visible`，并集必须在它之后撤掉）
func _leave_state() -> void:
	_clear_union()


## 进入状态：登记了可见并集的，按角色解析成完整动画名再交给播放器
func _enter_state(entry: Dictionary) -> void:
	var roles: Array = entry.get("union", [])
	if roles.is_empty():
		return
	_union_roles.clear()
	var names: Array[StringName] = []
	for item: Variant in roles:
		var role := _to_role(item)
		if role == &"":
			continue
		var anim_name := _animator.resolve_role_name(role)
		if anim_name == &"":
			continue
		names.append(anim_name)
		_union_roles.append(role)
	if not names.is_empty():
		_animator.set_visible_union(names)


func _clear_union() -> void:
	if _union_roles.is_empty():
		return
	_union_roles.clear()
	if _animator != null:
		_animator.clear_visible_union()


## 一次性状态播完：先发 `state_finished` 给宿主，再自动回退
func _on_animation_finished(anim_name: StringName) -> void:
	if _current == &"" or anim_name != _playing_name:
		return
	var finished_state := _current
	_playing_name = &""
	state_finished.emit(finished_state)
	## 宿主可能在 `state_finished` 里直接切了状态 / 锁了终态，这里以它为准
	if finished_state != _current or _fallback == &"":
		return
	play(_fallback)


func _resolve(value: Variant) -> Variant:
	if value is Callable:
		return (value as Callable).call()
	return value


func _to_role(value: Variant) -> StringName:
	if value is StringName:
		return value as StringName
	if value is String:
		return StringName(value as String)
	return &""
#endregion
