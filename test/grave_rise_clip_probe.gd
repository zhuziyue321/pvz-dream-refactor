extends Node2D
## 墓碑出土裁剪探针（临时）：建一只普通僵尸从墓碑爬出来，验「地面以下那半截不画」。
##
##   godot --headless --path . res://test/grave_rise_clip_probe.tscn   # 只验裁剪线时序
##   godot --path . res://test/grave_rise_clip_probe.tscn              # 再截屏验像素
##
## 截屏那一路把清屏色设成品红：裁剪线以上要有僵尸像素，以下必须全是品红（= 一点没漏）。

## 出土的这只（普通僵尸，落点固定，方便按坐标截屏）
const ZOMBIE_ID: StringName = &"pvz:normal"
## 落点（世界坐标 = 屏幕坐标，本探针没有相机）
const SPAWN := Vector2(400.0, 300.0)
## 截屏取样的横带 / 上下两块（相对裁剪线）
const SAMPLE_X := 330
const SAMPLE_WIDTH := 220
const ABOVE_HEIGHT := 110
const BELOW_HEIGHT := 90
## 截屏时已经爬了多久（秒）：此时画面里只剩头 + 上半身
const SHOT_TIME := 1.2
## 整段出土 = 1.5 秒，多等 0.2 秒看收尾
const TOTAL_TIME := 1.7

var _zombie: Zombie = null
var _animator: ZombieAnimator = null


func _ready() -> void:
	RenderingServer.set_default_clear_color(Color(1.0, 0.0, 1.0))
	_zombie = ZombieRegistry.create_zombie(ModLoader.registries, ZOMBIE_ID)
	if _zombie == null:
		Log.error("PROBE 僵尸建不起来 %s" % String(ZOMBIE_ID))
		get_tree().quit(1)
		return
	_zombie.set_shadow_night(false)
	_zombie.set_cell(3)
	_zombie.position = SPAWN
	add_child(_zombie)
	await get_tree().process_frame
	_animator = _zombie.animator as ZombieAnimator
	if _animator == null:
		Log.error("PROBE 僵尸没有 ZombieAnimator")
		get_tree().quit(1)
		return
	_zombie.rise_from_grave(SPAWN)
	Log.info("PROBE 起步 state=%d clip=%s shadow=%s" % [_zombie.state,
		str(_animator.has_rise_clip()), str(_zombie.shadow != null and _zombie.shadow.visible)])

	await get_tree().create_timer(SHOT_TIME).timeout
	var line := _animator.get_rise_clip()
	## 原版 `min(mPhaseCounter, 40)`：脚最后才放出来，这里的剩余 tick = 剩余秒数 × 100
	var extra := minf((Zombie.RISE_SECONDS - SHOT_TIME) * Zombie.LOGIC_TICKS_PER_SECOND,
		Zombie.RISE_CLIP_EXTRA)
	var expected := SPAWN.y + Zombie.RISE_CLIP_BOTTOM - extra
	Log.info("PROBE 中途 clip=%s line=%.1f expect≈%.1f" % [
		str(_animator.has_rise_clip()), line, expected])
	Log.info("PROBE 中途 shadow=%s" % str(_zombie.shadow != null and _zombie.shadow.visible))
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		image.save_png("res://test/out/grave_rise_clip.png")
		var above := _count_ink(image, Rect2i(SAMPLE_X, int(line) - ABOVE_HEIGHT,
			SAMPLE_WIDTH, ABOVE_HEIGHT - 2))
		var below := _count_ink(image, Rect2i(SAMPLE_X, int(line) + 2,
			SAMPLE_WIDTH, BELOW_HEIGHT))
		Log.info("PROBE 截屏 above=%d below=%d（below 必须是 0）" % [above, below])

	await get_tree().create_timer(TOTAL_TIME - SHOT_TIME).timeout
	Log.info("PROBE 收尾 state=%d clip=%s shadow=%s" % [_zombie.state,
		str(_animator.has_rise_clip()), str(_zombie.shadow != null and _zombie.shadow.visible)])
	get_tree().quit()


## 这块矩形里有多少像素不是清屏色（品红）
func _count_ink(image: Image, rect: Rect2i) -> int:
	var ink := 0
	for y in range(maxi(rect.position.y, 0), mini(rect.position.y + rect.size.y, image.get_height())):
		for x in range(maxi(rect.position.x, 0), mini(rect.position.x + rect.size.x, image.get_width())):
			var color := image.get_pixel(x, y)
			if color.r < 0.9 or color.g > 0.1 or color.b < 0.9:
				ink += 1
	return ink
