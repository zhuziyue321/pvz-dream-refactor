class_name BattleMap
extends Control
## 一张战斗地图：底图 + 每格信息（位置 / 地形 / 水道）+ 昼夜 + 泳池水面 + 雾。
##
## **地图逻辑全在这一个脚本里**，不再有「一图一个管理器」的中间层：
##   · 几何：行数 / 格高 / 屋顶斜坡 / 水道行，参数取 `BattleSceneSetting`；
##   · 每格：`get_cell_info()` 给出左上坐标 / 中心 / 尺寸 / 地形 / 是否水道；
##   · 昼夜 / 雾 / 泳池 / 花盆需求：`is_night()` / `is_fog()` / `is_pool_stage()` …
##   · 场景表现：泳池水面、雾层由 `activate()` 按数据现建，不再写死在 `.tscn` 里。
##
## 场景（`src/battle/maps/*.tscn`，一图一个）只放四层容器 + 底图纹理；
## `BattleManager` 实例化后调 `activate(scene_setting)`，之后只通过本类取几何与地形。
##
## 几何口径照原版 `GameConstants.h` + `Board::GridToPixelX()` / `GridToPixelY()`：
##   x = col * 80 + LAWN_XMIN(40)
##   前院：      y = row * 100 + LAWN_YMIN(80)
##   6 行 / 屋顶：y = row * 85  + LAWN_YMIN(80)（屋顶再 -10）
##   屋顶 col < 5：y += (5 - col) * 20
##
## 四层，从下往上：
##   `Background` 底图 + 首周目草皮（1:1 画在棋盘左沿再往左 [constant BACKGROUND_OFFSET_X]）；
##   `Terrain`    地形表现（泳池水面这类画在实体下面的东西），坐标 = 原版 800x600 棋盘；
##   `Lawn`       战场层（植物 / 僵尸 / 小推车 / 特殊机制），坐标同上；
##   `Effects`    天气 / 演出层（浓雾 / 雨雪 / 一次性特效），盖满整个视口。
## 内部一律用原版 800x600 坐标，不要去量拉伸后的像素。
##
## 视口尺寸变化（改屏幕比例 / 全屏）→ `relayout()` 重算底图居中偏移，
## HUD 侧由宿主监听同一个信号再摆一次（见 `docs/模块/战斗.md`）。

## 装配完成（关卡脚本 / 模组可在这时往 `get_lawn()` 挂自己的机制节点）
signal activated(setting: BattleSceneSetting)

## 原版棋盘尺寸（`GameConstants.h` 的 `BOARD_WIDTH` / `BOARD_HEIGHT`）
const BOARD_SIZE := Vector2(800.0, 600.0)
## 草坪左上角起点（原版 `LAWN_XMIN` / `LAWN_YMIN`）
const LAWN_XMIN := 40.0
const LAWN_YMIN := 80.0
## 底图相对棋盘左沿的偏移（参数仓库里的底图是 1400x600 宽屏图 = 棋盘 800 + 左右各 300 场景）
##
## 原版 `Board::Draw` 把底图 `DrawImageF(aBgImage, -BOARD_OFFSET + WIDESCREEN_OFFSETX, ...)` 画，
## `BOARD_OFFSET = 220`。实测底图 `background1.jpg` 草坪左沿在像素 253、棋盘 `LAWN_XMIN = 40`，
## 差 213 —— 与 220 相差 7px（草叶装饰的边缘），取原版 220。
const BACKGROUND_OFFSET_X := 220.0
## 屋顶斜面：向左每列抬高 20（原版 `GridToPixelY()` 的 `aSlopeOffset`）
const ROOF_SLOPE_STEP := 20.0
## 屋顶整行上移（原版 `theGridY * 85 + aSlopeOffset + LAWN_YMIN - 10`）
const ROOF_Y_OFFSET := -10.0
## 原版 `HIGH_GROUND_HEIGHT`：坡道格（屋顶第 6~9 列）整格上移 30
const HIGH_GROUND_HEIGHT := 30.0
## 原版 `Zombie::GetPosYBasedOnRow()` 在棋盘算出的 y 上再减 30（脚底对齐格子）
const ZOMBIE_Y_OFFSET := 30.0
## 僵尸落 y 的屋顶斜坡口径：`Board::GetPosYBasedOnRow()` 用 mPosX + 40 采样，x < 440 时补坡
const ZOMBIE_SAMPLE_OFFSET_X := 40.0
const ZOMBIE_SLOPE_X := 440.0
const ZOMBIE_SLOPE_FACTOR := 0.25
## 草坪列数（原版 9 列：x = 40 + col * 80，第 9 列右沿 = 760）
const COLUMNS := 9

#region 泳池（原版 `Lawn/System/PoolEffect.cpp` 的 `PoolEffectDraw()`）
## 水面左上 / 尺寸：原版把 `IMAGE_POOL`（720x159）分成 15x5 块铺满，
## 顶点起点 (35, 279)，即 35..755 x 279..438（比第 3、4 行的 250..420 多盖出一条水边）。
const POOL_ORIGIN := Vector2(35.0, 279.0)
const POOL_SIZE := Vector2(720.0, 159.0)
## 白天 / 夜晚两套水面底色（原版 `IMAGE_POOL_BASE` / `IMAGE_POOL_BASE_NIGHT`）。
##
## pak 里是 jpg + 同名 `_` 灰度蒙版两张图（白 = 不透明，黑 = 全透明），运行时不拼；
## 用 `../Dream/tools/merge_alpha.ps1` 把蒙版烘进 alpha 后放 `assets/`，这里直接取 PNG。
## `pool_base_.png` 是底色蒙版（水边留白），`pool_shading_.jpg` 是明暗层蒙版（中央 ~40%）。
const POOL_BASE_DAY := "res://assets/image/background/pool_base.png"
const POOL_BASE_NIGHT := "res://assets/image/background/pool_base_night.png"
## 水面明暗层（原版 `IMAGE_POOL_SHADING` / `_NIGHT`，整张铺在水面上，alpha 已烘好）。
const POOL_SHADING_DAY := "res://assets/image/background/pool_shading.png"
const POOL_SHADING_NIGHT := "res://assets/image/background/pool_shading_night.png"
## 第三层焦散源图（原版 `IMAGE_POOL_CAUSTIC_EFFECT`，256x256 灰度）：shader 里按时滚动采样。
const POOL_CAUSTIC := "res://pak/images/pool_caustic_effect.jpg"
## 三层合成 + 水波 UV 扰动的 shader（原版 `PoolEffectDraw()` / `UpdateWaterEffect()` 的逐像素版）
const POOL_WATER_SHADER := "res://src/battle/maps/shaders/pool_water.gdshader"
## 水面时间轴的原版口径：逻辑帧 100 tick/秒（`SexyAppBase` 的 `mFrameTime = 10`）
const POOL_TICKS_PER_SECOND := 100.0
#endregion

#region 雾（原版 `Board::StageHasFog()` + `mFogOffset` / `ClearFogAroundPlant()`）
## 雾团贴图：原版 `IMAGE_FOG` 一张横排 8 个 cel（每个 210x190），按格铺、格间大幅重叠
const FOG_TEXTURE := "res://pak/images/fog.jpg"
## 单个雾 cel 的尺寸（原版 `DrawImageCelF(..., aCelCol)` 的框）
const FOG_CEL_SIZE := Vector2(210.0, 190.0)
## 雾团横排 cel 数（`fog.jpg` = 8）
const FOG_LOOK_COUNT := 8
## 原版 `MAX_GRID_SIZE_X + 4` / `MAX_GRID_SIZE_Y + 1`：雾要盖到棋盘右侧 / 下侧的场景
const FOG_COLUMNS := 13
const FOG_ROWS := 7
## 雾格尺寸（原版 `DrawFog()` 写死 80x85，跟 6 行场景的格高一致）
const FOG_CELL_SIZE := Vector2(80.0, 85.0)
## 雾 cel 的绘制偏移（原版 `x*80 + mFogOffset - 15, y*85 + 20`）
const FOG_DRAW_OFFSET := Vector2(-15.0, 20.0)
## 雾不盖卡槽栏：从棋盘上沿（`LAWN_YMIN`）往下裁
const FOG_TOP := 80.0
## 雾浓度回长 / 清扫速度（原版 `UpdateFog()`：每 tick 长 3、清 6，100 tick/s）
const FOG_REGROW_RATE := 300.0
## 三叶草把雾推走后，回程占多少秒（原版 `mFogBlownCountDown` 2000 tick）
const FOG_RETURN_SECONDS := 20.0
## 入场时雾的淡入时长（秒）
const FOG_INTRO_TIME := 0.8
## 草皮闪烁：一轮闪烁的秒数（原版 `GetFlashingColor(.., 75)` = 75 tick）
const SOD_FLASH_SECONDS := 0.75
## 草皮铺满的秒数（原版 `TimeRollSodStart=6000..End=8000`，2 秒）
const DEFAULT_SOD_SECONDS := 2.0
## 铺草卷缺省布局：1-1 的单卷口径
## （原版 `CutScene` 对 1-1 只加一个 `REANIM_SODROLL` + 一份 `PARTICLE_SOD_ROLL` 于 35,348）
const DEFAULT_SOD_ROLLS: Array[Dictionary] = [{
	"offset": Vector2.ZERO,
	"particle": Vector2(35.0, 348.0),
}]
## 底图染色（月夜屋顶）淡入时长（秒）
const TINT_INTRO_TIME := 0.8
#endregion

#region 失败门内景（原版 `Board::DrawHouseDoorBottom()` / `DrawHouseDoorTop()`）
## 判负过场里把「门里」露出来：先在地形之后画门内景，等实体画完再叠门框 ——
## 进门的僵尸于是被门框挡住，看起来就是走进屋里。原版只在 `SCENE_ZOMBIES_WON` 里画。
## 坐标逐张照 `Board.cpp` 的两处 `DrawImage()`，口径是原版 800x600 棋盘。
## 屋顶（5 / 6）只有门框没有门内景，月夜屋顶按原版取 `background6_` 那张。
const HOUSE_DOOR_ART := {
	&"pvz:front_day": {
		"bottom": {"path": "res://pak/images/background1_gameover_interior_overlay.png", "position": Vector2(-126.0, 225.0)},
		"top": {"path": "res://pak/images/background1_gameover_mask.png", "position": Vector2(-130.0, 202.0)},
	},
	&"pvz:front_night": {
		"bottom": {"path": "res://pak/images/background2_gameover_interior_overlay.png", "position": Vector2(-125.0, 196.0)},
		"top": {"path": "res://pak/images/background2_gameover_mask.png", "position": Vector2(-128.0, 207.0)},
	},
	&"pvz:backyard": {
		"bottom": {"path": "res://pak/images/background3_gameover_interior_overlay.png", "position": Vector2(-171.0, 241.0)},
		"top": {"path": "res://pak/images/background3_gameover_mask.png", "position": Vector2(-172.0, 234.0)},
	},
	&"pvz:fog": {
		"bottom": {"path": "res://pak/images/background4_gameover_interior_overlay.png", "position": Vector2(-172.0, 246.0)},
		"top": {"path": "res://pak/images/background4_gameover_mask.png", "position": Vector2(-173.0, 133.0)},
	},
	&"pvz:roof": {
		"top": {"path": "res://pak/images/background5_gameover_mask.png", "position": Vector2(-220.0, 81.0)},
	},
	&"pvz:moon_roof": {
		"top": {"path": "res://pak/images/background6_gameover_mask.png", "position": Vector2(-220.0, 81.0)},
	},
}
#endregion

## 本次装配的场景数据（未激活时为 null）
var setting: BattleSceneSetting = null
## 本关允许种 / 出怪的行；空 = 全部行（1-1 首周目只有中间一行铺草皮）
## 由关卡流程开头的 `set_playable_rows()` 写（见 `BattleLevel.set_playable_rows()`）
var playable_rows: Array[int] = []
## 行数（前院 / 屋顶 5，后院 / 浓雾 6）
var rows: int = 5
## 格子宽（原版固定 80）
var cell_width: float = 80.0
## 格子高（前院 100；6 行场景与屋顶 85）
var cell_height: float = 100.0
## 屋顶是否走斜坡公式
var roof_slope: bool = false
## 水道行号（泳池 / 浓雾是 [2, 3]；其余空）
var pool_rows: Array[int] = []
## 水面材质（没有水面时为 null）：每帧把 `pool_ticks` 写进去
var _pool_material: ShaderMaterial = null
## 水面时间轴已经走到第几逻辑帧（原版 `mPoolCounter`；本节点不在树上时自然停表）
var _pool_ticks := 0.0

@onready var background: TextureRect = $Background
@onready var terrain: Control = $Terrain
@onready var lawn: Control = $Lawn
@onready var effects: Control = $Effects

## 底图独立画布层（原版背景不是 render order 的一员，直接由 `Board::DrawBackdrop()` 先画；
## Dream 对应 `main_game_base.tscn` 的 `CanvasLayerBG`：`layer = -10`、`follow_viewport_enabled`）。
## 放在世界层（0）以下，卡槽栏 `HudLayer`(-1) / 植物 / 僵尸 / 阳光才能按原版顺序盖住它。
const BACKGROUND_LAYER := -10

## 底图左上角在视口里的位置（800x600 底图在 1066x600 视口里是 (133, 0)）
var _origin := Vector2.ZERO
## 每格的静态信息：`Vector2i(col, row)` → Dictionary（坐标 / 尺寸 / 地形 / 是否水道）
var _cells: Dictionary = {}
## 雾：逐格雾团（只有 `setting.is_fog` 时存在）
## 裁剪容器：从棋盘上沿往下盖满视口（不遮卡槽栏）
var _fog_field: Control = null
## 每格一个 `Sprite2D`（13x7，行优先；region 取 `fog.jpg` 的一个 cel）
var _fog_sprites: Array[Sprite2D] = []
## 每格浓度 0~255（原版 `mFogGrid`，255 = 全浓）
var _fog_alpha: Array[PackedByteArray] = []
## 每格用哪个 cel（原版 `mGridCelLook`）
var _fog_looks: Array[PackedInt32Array] = []
## 入场淡入倍率 0~1
var _fog_fade := 0.0
## 当前雾偏移（原版 `mFogOffset`，px）：0 = 停在左侧，越大雾越往右被推走
var _fog_offset := 0.0
## 三叶草吹雾剩余秒数；<= 0 = 正常
var _fog_blow_left := 0.0
## 本关雾从第几列开始（原版 `LeftFogColumn()`：4-1 = 6、4-2~4-6 = 5、4-7 起 = 4）
var _fog_left_column := 5
## 本关冒险关号（31 = 4-1 … 40 = 4-10；由 `BattleManager` 在 `activate()` 前写）
var _fog_stage_level := 0
## 冰道（冰车铺出来的那条；只有冰车走过的行才有内容，节点本身常驻）
var _ice_trail: IceTrail = null
## 暴雨夜（4-10 专用；平时为 null）
var _storm: StormWeather = null

## 失败过场门内景两层（`Terrain` 之后 / `Lawn` 之后各一层；平时为 null）
var _door_bottom: Control = null
var _door_top: Control = null
## 草皮的父画布：和底图同在 `BackgroundLayer`(-10)，压在底图之上、卡槽栏(-1)之下。
##
## 草皮是**底图的一部分**（原版 `Board::DrawBackdrop()` 里和背景一起画），不能挂在
## `Terrain`(0) 上：1-4 的揭示层是整张 `background1.jpg` 的 600 高竖切，挂在世界层会把
## 顶部 0~87 的卡槽整条盖掉（而且铺完后一直盖着）。放进背景层后与 HUD 的先后关系才对。
var _sod_root: Control = null
## 首周目草皮的全部层节点（固定层 + 揭示层，重开 / 换关时一起清）
var _sod_layer_nodes: Array[Control] = []
## 其中要「从左往右铺开」的层（`reveal = true`）与铺满后的宽度，一一对应
var _sod_reveal_clips: Array[Control] = []
var _sod_reveal_widths := PackedFloat32Array()
## 铺草过程中的草皮卷 + 泥土粒子 + digger 循环音（原版 REANIM_SODROLL 三件套）
var _sod_roll_specs: Array[Dictionary] = []
var _sod_roll_effects: Array[SodRollEffect] = []
## 草皮是否已经起播（流程只会起一次；重复调用直接返回）
var _sod_played := false
## 揭示补间（中途重开地图时掐掉）
var _sod_tween: Tween = null
## 教程是否正让草皮闪（原版 `TUTORIAL_LEVEL_1_PLANT_PEASHOOTER` 状态下
## `Board::DrawBackdrop()` 会把 IMAGE_SOD1ROW 再画一遍、颜色 = `GetFlashingColor()`）
var _sod_flash := false
## 闪烁相位（秒，从打开闪烁那一刻起算）
var _sod_flash_seconds := 0.0


func _ready() -> void:
	_isolate_background_layer()
	relayout()
	get_viewport().size_changed.connect(relayout)
	## 只有教程让草皮闪的那几秒才需要每帧刷灰度
	set_process(false)


## 把 `Background` 挪进独立 `CanvasLayer(-10)`：底图仍然跟着相机（`follow_viewport_enabled`），
## 但绘制顺序掉到世界层以下，于是「卡槽栏(-1) < 植物/僵尸(0) < 阳光(4002)」这套原版顺序成立。
##
## 本节点（`BattleMap`）必须在视口原点：`relayout()` 写的 `background.position` 仍是 800x600 口径，
## 跨到 CanvasLayer 后按世界坐标解释（`follow_viewport_enabled` 的层变换恒等于相机变换）。
func _isolate_background_layer() -> void:
	if background != null and not background.get_parent() is CanvasLayer:
		var layer := CanvasLayer.new()
		layer.name = "BackgroundLayer"
		layer.layer = BACKGROUND_LAYER
		layer.follow_viewport_enabled = true
		add_child(layer)
		background.reparent(layer)
	_ensure_sod_root()


## 草皮的父画布（`BackgroundLayer` 里、底图之后的一块 800x600 空画布）
##
## 底图已经在 -10，草皮必须与它同层且排在它后面：否则 1-4 的整高揭示图会盖住卡槽栏。
func _ensure_sod_root() -> Control:
	if _sod_root != null and is_instance_valid(_sod_root):
		return _sod_root
	if background == null:
		return null
	var layer := background.get_parent() as CanvasLayer
	if layer == null:
		return null
	_sod_root = Control.new()
	_sod_root.name = "SodLayer"
	_sod_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sod_root.size = BOARD_SIZE
	layer.add_child(_sod_root)
	## 紧跟在底图后面（同一 CanvasLayer 内按树序画）
	layer.move_child(_sod_root, mini(background.get_index() + 1, layer.get_child_count() - 1))
	return _sod_root


#region 装配
## 套上本关场景数据：几何 + 每格信息 + 泳池水面 / 雾层 + 底图染色，再播入场
##
## 由 `BattleManager` 在进关时调（此时本节点已在树里）。重复调用等于重开一张，
## 旧的泳池 / 雾节点会先被清掉。
func activate(scene_setting: BattleSceneSetting) -> bool:
	if scene_setting == null:
		Log.error("BattleMap：场景数据为空，地图没有装配")
		return false
	setting = scene_setting
	rows = setting.get_rows()
	cell_height = setting.get_cell_height()
	roof_slope = setting.is_roof_stage()
	pool_rows = setting.get_pool_rows()
	_apply_background()
	_build_cells()
	_build_pool_water()
	_build_fog()
	_build_ice()
	_teardown_storm()
	relayout()
	_play_intro()
	activated.emit(setting)
	return true


## 本关只开放哪几行（空 = 全部行）；关卡流程开头 `set_playable_rows()` 写
##
## 种植校验 / 出怪选行 / 小推车都只读这一份（`can_use_row()` / `get_playable_rows()`）。
func set_playable_rows(rows: Array) -> void:
	playable_rows.clear()
	for row in rows:
		playable_rows.append(int(row))


## 本关能种 / 能出怪的行（空 = 全部行）；小推车也按它建
func get_playable_rows() -> Array[int]:
	return playable_rows.duplicate()


## 这一行能不能种 / 能不能出怪（空表 = 全部行）
func can_use_row(row: int) -> bool:
	return playable_rows.is_empty() or playable_rows.has(row)


## 换成本关的底图（原版首周目前四关共用 `IMAGE_BACKGROUND1UNSODDED`）
##
## 贴着 `Activate()` 之后调（关卡流程开头），底图尺寸变了要重算居中偏移。
func set_unsodded_background(path: String) -> void:
	if background == null or path.is_empty():
		return
	var texture := AssetRegistry.get_texture(path)
	if texture == null:
		Log.warn("BattleMap：未铺草皮底图取不到（%s）" % path)
		return
	background.texture = texture
	background.size = texture.get_size()
	relayout()


## 建草皮层（原版 `Board::Draw()` 逐关不同：1-1 铺一行、1-2 铺三行、1-3 三行已铺、1-4 铺满）
##
## 固定层进关就是满宽；揭示层宽 0，只搭不起播，起播交给 `play_sod_reveal()`
## （原版 `TimeRollSodStart` 排在「预览 → 镜头归位」之后）。重复调用先清掉旧草皮层。
##
## 铺满时长固定 [constant DEFAULT_SOD_SECONDS]，关卡不再各自配。
func set_sod_layers(layers: Array, rolls: Array = []) -> void:
	_clear_sod_reveal()
	var parent := _ensure_sod_root()
	if parent == null:
		## 没有独立背景层时退回地形层（生成 / 探针等异常路径，正常游戏不会走）
		parent = terrain
		Log.warn("BattleMap：草皮没有背景层可挂，退回 Terrain")
	if parent == null:
		return
	_sod_roll_specs = _resolve_sod_rolls(rolls)
	for layer: Dictionary in layers:
		var path := String(layer.get("texture", ""))
		var texture := AssetRegistry.get_texture(path)
		if texture == null:
			Log.warn("BattleMap：草皮图取不到（%s）" % path)
			continue
		var reveal := bool(layer.get("reveal", false))
		var full_width := float(layer.get("width", texture.get_width()))
		var source := _make_sod_source(texture, layer, full_width)
		var clip := Control.new()
		clip.name = "SodLayer%d" % _sod_layer_nodes.size()
		clip.clip_contents = true
		clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		clip.position = layer.get("position", Vector2.ZERO)
		clip.size = Vector2(0.0 if reveal else full_width, texture.get_height())
		parent.add_child(clip)
		var rect := TextureRect.new()
		rect.texture = source
		rect.stretch_mode = TextureRect.STRETCH_KEEP
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		clip.add_child(rect)
		_sod_layer_nodes.append(clip)
		if reveal:
			_sod_reveal_clips.append(clip)
			_sod_reveal_widths.append(full_width)
	_sod_played = false


## 揭示层的贴图源：`src_x > 0` 时裁源图那一段（1-4 用正常底图揭开最后两行）
func _make_sod_source(texture: Texture2D, layer: Dictionary, full_width: float) -> Texture2D:
	var src_x := float(layer.get("src_x", 0.0))
	if src_x <= 0.0:
		return texture
	var atlas := AtlasTexture.new()
	atlas.atlas = texture
	atlas.region = Rect2(src_x, 0.0, full_width, texture.get_height())
	return atlas


## 铺草卷布局：关卡给了就用它，空表退回 1-1 的单卷口径
func _resolve_sod_rolls(specs: Array) -> Array[Dictionary]:
	var rolls: Array[Dictionary] = []
	for spec: Dictionary in specs:
		rolls.append(spec)
	if rolls.is_empty():
		for spec: Dictionary in DEFAULT_SOD_ROLLS:
			rolls.append(spec)
	return rolls


## 草皮从左往右铺开（原版 `CutScene::Update()` 的 `TimeRollSodStart..End`，6000~8000ms）
##
## 起卷的同一刻撒泥 + 响 digger（`SodRollEffect`），铺满即返回；没有揭示层的关直接返回。
## 铺满时长固定 [constant DEFAULT_SOD_SECONDS]（2 秒）。
func play_sod_reveal() -> void:
	if _sod_played or _sod_reveal_clips.is_empty():
		return
	_sod_played = true
	_sod_tween = create_tween()
	_sod_tween.set_parallel(true)
	for i in _sod_reveal_clips.size():
		_sod_tween.tween_property(_sod_reveal_clips[i], "size:x", _sod_reveal_widths[i],
			DEFAULT_SOD_SECONDS)
	## 原版同一时刻起卷 / 撒泥 / 响 digger（CutScene.cpp 的 TimeRollSodStart）：
	## 1-1 单卷、1-2 / 1-4 各两卷，偏移与粒子落点由关卡参数给。
	## 草皮卷也放背景层：1-4 顶上一卷正好从卡槽下沿滚过，挂在世界层会盖住卡片。
	var roll_parent: Node = _sod_root if _sod_root != null and is_instance_valid(_sod_root) \
		else terrain
	for spec: Dictionary in _sod_roll_specs:
		var offset: Vector2 = spec.get("offset", Vector2.ZERO)
		var particle: Vector2 = spec.get("particle", SodRollEffect.PARTICLE_ORIGIN)
		_sod_roll_effects.append(
			SodRollEffect.spawn(roll_parent, DEFAULT_SOD_SECONDS, offset, particle))
	await _sod_tween.finished
	_sod_tween = null


#region 教程：草皮闪烁（原版 `Board::DrawBackdrop()` 的 TUTORIAL_LEVEL_1_PLANT_PEASHOOTER 分支）
## 开 / 关草皮闪烁：打开后每帧把所有草皮层刷成 `GetFlashingColor(mMainCounter, 75)`
##
## 原版做法是在草皮上再画一遍 `IMAGE_SOD1ROW`、颜色 = 那个灰度（`SetColorizeImages(true)`），
## 盖住底下一模一样的那张 → 视觉等价于把草皮本身按灰度染色，所以这里直接写 `modulate`。
## 原版只有 1-1 的「点草地种下种子」这一步会进这个状态（1-2 的教程是向日葵，不进）。
func set_sod_flash(active: bool) -> void:
	if _sod_flash == active:
		return
	_sod_flash = active
	_sod_flash_seconds = 0.0
	set_process(active or _fog_field != null or _pool_material != null)
	_apply_sod_flash(active)


## 每帧推进：草皮闪烁相位 + 水面时间轴 + 雾的淡入 / 吹散 / 回长
func _process(delta: float) -> void:
	if _sod_flash:
		_sod_flash_seconds += delta
		_apply_sod_flash(true)
	_advance_pool(delta)
	_advance_fog(delta)


## 水面时间轴：照原版 `mPoolCounter` 按 100 tick/秒累加，再写进 shader。
##
## 不用 shader 的 `TIME`：原版这个计数器是**逻辑帧**，暂停 / 判负过场（原版那几处条件）
## 会停表；这里本节点一进 `get_tree().paused` 就不 `_process`，同样停下来。
func _advance_pool(delta: float) -> void:
	if _pool_material == null or delta <= 0.0:
		return
	_pool_ticks += delta * POOL_TICKS_PER_SECOND
	_pool_material.set_shader_parameter("pool_ticks", _pool_ticks)


## 把灰度写到每一层草皮；关掉时恢复原色
func _apply_sod_flash(active: bool) -> void:
	var tint := GlobalUtils.flashing_color_at(_sod_flash_seconds, SOD_FLASH_SECONDS) if active \
		else Color.WHITE
	for node: Control in _sod_layer_nodes:
		if is_instance_valid(node):
			node.modulate = tint
#endregion


func _clear_sod_reveal() -> void:
	if _sod_tween != null and _sod_tween.is_valid():
		_sod_tween.kill()
	_sod_tween = null
	set_sod_flash(false)
	_sod_played = false
	_sod_reveal_clips.clear()
	_sod_reveal_widths = PackedFloat32Array()
	_sod_roll_specs.clear()
	for node: Control in _sod_layer_nodes:
		if is_instance_valid(node):
			node.queue_free()
	_sod_layer_nodes.clear()
	for effect: SodRollEffect in _sod_roll_effects:
		if is_instance_valid(effect):
			effect.queue_free()
	_sod_roll_effects.clear()


## 是否已经套过场景数据
func is_activated() -> bool:
	return setting != null


## 本次装配的场景数据（未激活时为 null）
func get_setting() -> BattleSceneSetting:
	return setting


## 底图染色立即套上（入场淡入由 `_play_intro()` 做）
func _apply_background() -> void:
	if background == null:
		return
	background.modulate = Color.WHITE
	var texture := background.texture
	if texture != null:
		background.size = texture.get_size()


## 入场：雾从透明淡入、月夜屋顶从原色压到场景染色
func _play_intro() -> void:
	_fog_fade = 0.0
	if setting != null and setting.color_tint != Color.WHITE and background != null:
		var tint_tween := create_tween()
		tint_tween.tween_property(background, "modulate", setting.color_tint, TINT_INTRO_TIME)
#endregion


#region 每格信息
## 重建每格信息表（`Vector2i(col, row)` → 坐标 / 尺寸 / 地形 / 是否水道）
func _build_cells() -> void:
	_cells.clear()
	for row in rows:
		for col in COLUMNS:
			var rect := get_cell_rect(col, row)
			var cell_terrain := get_cell_terrain(col, row)
			_cells[Vector2i(col, row)] = {
				"col": col,
				"row": row,
				"position": rect.position,
				"center": rect.position + rect.size * 0.5,
				"size": rect.size,
				"terrain": cell_terrain,
				"is_pool": cell_terrain == BattleSceneSetting.Terrain.POOL,
			}


## 一格的信息（`position` 左上 / `center` 中心 / `size` / `terrain` / `is_pool`）；
## 越界返回空字典
func get_cell_info(col: int, row: int) -> Dictionary:
	return _cells.get(Vector2i(col, row), {})


## 这一格的地形（原版 `mGridSquareType[x][y]`）：水道行 → POOL，其余按行地形
func get_cell_terrain(col: int, row: int) -> BattleSceneSetting.Terrain:
	if col < 0 or col >= COLUMNS or row < 0 or row >= rows:
		return BattleSceneSetting.Terrain.LAND
	if is_pool_row(row):
		return BattleSceneSetting.Terrain.POOL
	return setting.get_terrain(row) if setting != null else BattleSceneSetting.Terrain.LAND


## 这一格是不是水面（原版 `Board::IsPoolSquare()`）
func is_pool_cell(col: int, row: int) -> bool:
	return get_cell_terrain(col, row) == BattleSceneSetting.Terrain.POOL


## 这一行是不是水道（原版 `Plant::IsAquatic()` 的落位判据）
func is_pool_row(row: int) -> bool:
	return pool_rows.has(row)


## 是否夜晚（原版 `Board::StageIsNight()`：夜晚前院、浓雾、月夜屋顶…）
func is_night() -> bool:
	return setting != null and setting.is_night()


func is_fog() -> bool:
	return setting != null and setting.is_fog


func is_pool_stage() -> bool:
	return setting != null and setting.is_pool_stage()


func is_roof_stage() -> bool:
	return setting != null and setting.is_roof_stage()


## 种植是否必须垫花盆（原版 `StageHasRoof()`）
func needs_flower_pot() -> bool:
	return setting != null and setting.needs_flower_pot()
#endregion


#region 泳池 / 雾
## 建泳池水面：原版水面矩形 = (35, 279) 起、720x159（`IMAGE_POOL` 的 15x5 网格铺满），
## 只在泳池场地（后院 / 浓雾）出现；夜晚（浓雾）换 night 版贴图。
##
## 三层（底色 / 明暗 / 焦散）+ 水波 UV 扰动全在一张 shader 里合成，
## 节点就一个 `PoolWater`（原版也是一次 `PoolEffectDraw()` 画完三层）；
## 白天再补一层常驻波光 `PoolSparkly`（原版 `PARTICLE_POOL_SPARKLY`）。
func _build_pool_water() -> void:
	if terrain == null:
		return
	## 顺带摘掉旧版的两层节点：老存档 / 探针重建时不会留下半套水面
	_remove_child_named(terrain, "PoolBase")
	_remove_child_named(terrain, "PoolShading")
	_remove_child_named(terrain, "PoolWater")
	_remove_child_named(terrain, "PoolSparkly")
	_pool_material = null
	_pool_ticks = 0.0
	if not is_pool_stage():
		return
	var water := _add_terrain_texture("PoolWater",
		POOL_BASE_NIGHT if is_night() else POOL_BASE_DAY, POOL_ORIGIN, POOL_SIZE)
	if water == null:
		return
	water.material = _make_pool_material()
	_pool_material = water.material as ShaderMaterial
	if _pool_material != null:
		_pool_material.set_shader_parameter("pool_ticks", 0.0)
		set_process(true)
	## 波光只有白天泳池有（原版 `mBackground == BACKGROUND_3_POOL` 才加）
	if not is_night():
		_add_pool_sparkly()


## 白天泳池的常驻波光：压在植物下面（`Terrain` 层、水面之后）
func _add_pool_sparkly() -> void:
	var sparkly := PoolSparkly.attach(terrain)
	if sparkly == null:
		Log.warn("BattleMap：泳池波光没建起来（缺贴图）")


## 水面 shader 材质：底色走节点自己的贴图，明暗层 / 焦散 / 昼夜当 uniform 传
func _make_pool_material() -> ShaderMaterial:
	var shader := AssetRegistry.get_resource(POOL_WATER_SHADER) as Shader
	if shader == null:
		Log.error("BattleMap：取不到水面 shader %s" % POOL_WATER_SHADER)
		return null
	var shading := AssetRegistry.get_texture(
		POOL_SHADING_NIGHT if is_night() else POOL_SHADING_DAY)
	var caustic := AssetRegistry.get_texture(POOL_CAUSTIC)
	if shading == null or caustic == null:
		return null
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("shading_tex", shading)
	material.set_shader_parameter("caustic_tex", caustic)
	material.set_shader_parameter("is_night", 1.0 if is_night() else 0.0)
	return material


## 往地形层放一张按原版尺寸画的贴图（`res://` 路径走 `AssetRegistry`）；取不到贴图返回 null
func _add_terrain_texture(node_name: String, texture_path: String,
		at: Vector2, texture_size: Vector2) -> TextureRect:
	var texture := AssetRegistry.get_texture(texture_path)
	if texture == null:
		Log.error("BattleMap：取不到水面贴图 %s" % texture_path)
		return null
	var rect := TextureRect.new()
	rect.name = node_name
	rect.texture = texture
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	## 先放开最小尺寸限制再设 size，否则会被贴图原始尺寸（721x162）夹回
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	rect.position = at
	rect.size = texture_size
	terrain.add_child(rect)
	return rect


## 先摘再排队释放：同名节点当帧重建时不会撞名
func _remove_child_named(parent: Node, child_name: String) -> void:
	var old := parent.get_node_or_null(NodePath(child_name))
	if old == null:
		return
	parent.remove_child(old)
	old.queue_free()


## 建雾：照原版 `Board::DrawFog()` 逐格铺 `fog.jpg` 的雾 cel
##
## 原版按 `mFogOffset` 把整片雾往右推、每格独立算浓度（路灯花清洞、三叶草吹走、按 tick 回长）。
## 这里同样是 13x7 个 `Sprite2D`，每帧只改 `position` / `modulate.a`。
## 容器从棋盘上沿往下裁：雾在「世界层」里、比卡槽栏画得晚，不裁就会盖住种子卡。
func _build_fog() -> void:
	_teardown_fog()
	if effects == null or not is_fog():
		return
	_remove_child_named(effects, "FogOverlay")
	var field := Control.new()
	field.name = &"FogField"
	field.mouse_filter = Control.MOUSE_FILTER_IGNORE
	field.clip_contents = true
	effects.add_child(field)
	_fog_field = field
	var texture := AssetRegistry.get_texture(FOG_TEXTURE)
	if texture == null:
		Log.error("BattleMap：取不到雾贴图 %s" % FOG_TEXTURE)
		return
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	_fog_alpha.clear()
	_fog_looks.clear()
	_fog_sprites.clear()
	for row in FOG_ROWS:
		var alphas := PackedByteArray()
		alphas.resize(FOG_COLUMNS)
		alphas.fill(255)
		_fog_alpha.append(alphas)
		var looks := PackedInt32Array()
		looks.resize(FOG_COLUMNS)
		for col in FOG_COLUMNS:
			looks[col] = rng.randi_range(0, FOG_LOOK_COUNT - 1)
		_fog_looks.append(looks)
	for row in FOG_ROWS:
		for col in FOG_COLUMNS:
			var sprite := Sprite2D.new()
			sprite.name = &"Fog_%d_%d" % [col, row]
			sprite.texture = texture
			sprite.centered = false
			sprite.region_enabled = true
			sprite.region_rect = Rect2(_fog_looks[row][col] * FOG_CEL_SIZE.x, 0.0,
				FOG_CEL_SIZE.x, FOG_CEL_SIZE.y)
			sprite.visible = col >= _fog_left_column
			_fog_field.add_child(sprite)
			_fog_sprites.append(sprite)
	_fog_offset = 0.0
	_fog_blow_left = 0.0
	_fog_fade = 0.0
	_place_fog_field()
	_apply_fog()
	set_process(true)


## 拆掉整套雾节点（重开 / 换关时）
func _teardown_fog() -> void:
	if _fog_field != null and is_instance_valid(_fog_field):
		if _fog_field.get_parent() != null:
			_fog_field.get_parent().remove_child(_fog_field)
		_fog_field.queue_free()
	_fog_field = null
	_fog_sprites.clear()
	_fog_alpha.clear()
	_fog_looks.clear()
	set_process(_sod_flash or _pool_material != null)


## 由 `BattleManager` 在进关前写（左沿列由关卡数据 `BattleLevel.fog_left_column()` 给，地图不再认关号）
func set_fog_stage_level(level: int, left_column: int = 0) -> void:
	_fog_stage_level = level
	if left_column > 0:
		_fog_left_column = left_column


## 当前雾浓度（0~1）；没有雾返回 0
func get_fog_alpha() -> float:
	return _fog_fade if _fog_field != null else 0.0


## 设置整体雾浓度（0 = 无雾，1 = 全浓）；没有雾层时忽略
func set_fog_alpha(alpha: float) -> void:
	if _fog_field != null:
		_fog_fade = clampf(alpha, 0.0, 1.0)


## 路灯花 / 火炬树桩清雾（原版 `Board::ClearFogAroundPlant()`）
##
## [param cols] / [param rows] 是半宽：路灯花 (3, 1)（列 ±3、行 ±1），火炬树桩 (0, 0)（只清自己）。
## 雾被三叶草推走时格子会横向错位，原版用 `(mFogOffset + 50) / 100` 折算，这里照抄。
func clear_fog_area(col: int, row: int, cols: int, rows: int) -> void:
	if _fog_field == null:
		return
	var offset_x := int((_fog_offset + 50.0) / 100.0)
	for r in range(maxi(row - rows, 0), mini(row + rows + 1, FOG_ROWS)):
		var alphas := _fog_alpha[r]
		for c in range(maxi(_fog_left_column, col - cols), mini(col + cols + 1, FOG_COLUMNS)):
			if absi(c + offset_x - col) > cols:
				continue
			alphas[c] = 0
		## `PackedByteArray` 是值类型：改完必须写回，否则动的是副本
		_fog_alpha[r] = alphas


## 三叶草吹雾（原版 `mFogBlownCountDown = 4000`）：雾被推到棋盘右侧，前 20 秒全透、后 20 秒滑回来
func blow_fog(seconds: float) -> void:
	if _fog_field == null:
		return
	_fog_blow_left = maxf(seconds, 0.0)


## 每帧推进雾：入场淡入 → 偏移缓动 → 逐格回长 → 写回每个雾 cel
func _advance_fog(delta: float) -> void:
	if _fog_field == null:
		return
	if _fog_fade < 1.0:
		_fog_fade = minf(_fog_fade + delta / FOG_INTRO_TIME, 1.0)
	var target_offset := 0.0
	if _fog_blow_left > 0.0:
		_fog_blow_left = maxf(_fog_blow_left - delta, 0.0)
		if _fog_blow_left > FOG_RETURN_SECONDS:
			target_offset = _fog_max_offset()
		else:
			target_offset = _fog_max_offset() * (_fog_blow_left / FOG_RETURN_SECONDS)
	_fog_offset = move_toward(_fog_offset, target_offset, delta * 1800.0)
	var regrow := int(FOG_REGROW_RATE * delta)
	if regrow > 0:
		for row in FOG_ROWS:
			var alphas := _fog_alpha[row]
			var changed := false
			for col in FOG_COLUMNS:
				if alphas[col] < 255:
					alphas[col] = mini(255, alphas[col] + regrow)
					changed = true
			if changed:
				_fog_alpha[row] = alphas
	_apply_fog()


## 雾被完全推走时的偏移：让最左一列雾团也滑出棋盘右沿（原版 `1065 - LeftFogColumn()*80`）
func _fog_max_offset() -> float:
	return 1065.0 - float(_fog_left_column) * FOG_CELL_SIZE.x


## 把每格浓度 / 偏移写到对应的雾 cel 上
func _apply_fog() -> void:
	if _fog_field == null or _fog_sprites.is_empty():
		return
	var index := 0
	for row in FOG_ROWS:
		for col in FOG_COLUMNS:
			var sprite := _fog_sprites[index]
			index += 1
			var alpha := float(_fog_alpha[row][col]) * _fog_fade / 255.0
			var visible := alpha > 0.004 and col >= _fog_left_column
			sprite.visible = visible
			if not visible:
				continue
			sprite.modulate = Color(1.0, 1.0, 1.0, alpha)
			sprite.position = _fog_sprite_position(col, row)


## 单个雾 cel 的位置（局部坐标；容器锚在 `origin.y + FOG_TOP`，所以 y 再减掉这段裁剪）
func _fog_sprite_position(col: int, row: int) -> Vector2:
	return Vector2(
		_origin.x + col * FOG_CELL_SIZE.x + _fog_offset + FOG_DRAW_OFFSET.x,
		row * FOG_CELL_SIZE.y + FOG_DRAW_OFFSET.y - FOG_TOP)


## 雾容器：从棋盘上沿往下、盖满视口（左右两侧的场景也罩住）
func _place_fog_field() -> void:
	if _fog_field == null:
		return
	var view := size
	if view.x <= 0.0 or view.y <= 0.0:
		view = get_viewport_rect().size
	_fog_field.position = Vector2(0.0, _origin.y + FOG_TOP)
	_fog_field.size = Vector2(view.x, maxf(view.y - _origin.y - FOG_TOP, 0.0))
#endregion


#region 冰道（原版 `Board::mIceMinX` / `DrawIce()`）
## 建冰道层：挂在 `Terrain` 里、泳池水面之后（冰只落在陆地行，不会盖到水面上）
##
## 冰车走过才往里写内容，空场时它只是一张透明画布；重开 / 换关时先拆旧的。
func _build_ice() -> void:
	if terrain == null:
		return
	_remove_child_named(terrain, "IceTrail")
	_ice_trail = null
	var trail := IceTrail.new()
	trail.name = &"IceTrail"
	terrain.add_child(trail)
	trail.setup(self)
	_ice_trail = trail


## 冰车在这一行铺冰：最左端推到 `min_x`，计时器顶回 30 秒（原版 `UpdateZamboni()`）
func lay_ice(row: int, min_x: float) -> void:
	if _ice_trail != null:
		_ice_trail.lay(row, min_x)


## 这一行最左端有冰的 x（800 = 没冰）；雪橇车用它判「还在不在冰道上」
func get_ice_min_x(row: int) -> float:
	return _ice_trail.get_min_x(row) if _ice_trail != null else IceTrail.NO_ICE_X


## 某个 x 在不在冰上
func has_ice_at(row: int, x: float) -> bool:
	return _ice_trail.has_ice(row, x) if _ice_trail != null else false


## 火爆辣椒：把这一行的冰道压到 20 tick 化完（原版 `mIceTimer[row] = min(..., 20)`）
func melt_ice_row(row: int) -> void:
	if _ice_trail != null:
		_ice_trail.melt(row)
#endregion


#region 暴雨夜（原版 `Challenge::UpdateStormyNight()`；只有 4-10 起）
## 起暴雨夜：雨 + 黑幕/闪电（状态机与画法都在 `StormWeather`）
##
## 由关卡流程 `start_storm_weather()` 在进关第一步调（原版 `Challenge::StartLevel()` 里
## `PlayFoley(FOLEY_RAIN)` + `mChallengeState = FLASH_1 / counter = 400`）。
## 挂在 `Effects` 上 = 压在雾与实体之上，盖满整个视口。
##
## [param holes_provider] 可选：返回 `Array[Rect2]`（视口坐标）的 Callable，
## 黑幕在这些矩形上挖空，让 `HudLayer`(-1) 里的卡槽条 / 铲子 / 菜单露出来。
func start_storm_weather(holes_provider := Callable()) -> void:
	_teardown_storm()
	if effects == null:
		Log.warn("BattleMap：没有 Effects 层，暴雨夜起不来")
		return
	var storm := StormWeather.new()
	storm.name = &"StormWeather"
	effects.add_child(storm)
	_storm = storm
	storm.setup(self, holes_provider)
	_place_storm()


## 本关是不是暴雨夜（雨 / 黑幕正挂着）
func is_stormy() -> bool:
	return _storm != null


## 拆掉暴雨夜（重开 / 换关时；雨声在节点 `_exit_tree()` 里停）
func _teardown_storm() -> void:
	if _storm != null and is_instance_valid(_storm):
		if _storm.get_parent() != null:
			_storm.get_parent().remove_child(_storm)
		_storm.queue_free()
	_storm = null


## 暴雨夜容器：盖满整个视口（左右两侧的场景、屋顶都要一起压黑）
func _place_storm() -> void:
	if _storm == null:
		return
	var view := size
	if view.x <= 0.0 or view.y <= 0.0:
		view = get_viewport_rect().size
	_storm.position = Vector2.ZERO
	_storm.size = view
#endregion


#region 布局
## 失败过场开关：`true` 叠「门内景 + 门框」，`false` 拆掉两层
##
## 原版 `Board::DrawHouseDoorBottom()` 在地形之后画门内景、`DrawHouseDoorTop()` 在实体之后
## 画门框，都只在 `SCENE_ZOMBIES_WON` 里。这里照同一套层级插进本节点的孩子里：
## 下层插在 `Lawn` 之前，上层插在 `Effects` 之前。
func set_house_door_open(open: bool) -> void:
	if not open:
		for layer: Control in [_door_bottom, _door_top]:
			if layer != null and is_instance_valid(layer):
				layer.queue_free()
		_door_bottom = null
		_door_top = null
		return
	if _door_bottom != null or _door_top != null:
		return
	var art: Dictionary = HOUSE_DOOR_ART.get(setting.id if setting != null else &"", {})
	if art.is_empty():
		## 模组自建场景没有这套老美术：静默跳过，过场其余部分照走
		Log.info("BattleMap：该场景没有失败门内景，跳过")
		return
	_door_bottom = _make_door_layer("HouseDoorBottom", art.get("bottom", {}))
	if _door_bottom != null:
		add_child(_door_bottom)
		move_child(_door_bottom, lawn.get_index())
	_door_top = _make_door_layer("HouseDoorTop", art.get("top", {}))
	if _door_top != null:
		add_child(_door_top)
		move_child(_door_top, effects.get_index())
	relayout()


## 一层门内景：一个 800x600 的画布 + 原版那张 1:1 贴图
func _make_door_layer(node_name: String, spec: Dictionary) -> Control:
	if spec.is_empty():
		return null
	var path := String(spec.get("path", ""))
	var texture := AssetRegistry.get_texture(path)
	if texture == null:
		Log.warn("BattleMap：失败门内景贴图取不到（%s）" % path)
		return null
	var layer := Control.new()
	layer.name = node_name
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var art := TextureRect.new()
	art.name = "Art"
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.texture = texture
	art.position = spec.get("position", Vector2.ZERO)
	art.size = texture.get_size()
	layer.add_child(art)
	_place_layer(layer)
	return layer


## 重算棋盘原点：800x600 在视口里居中（4:3 = (0,0)，16:9 的 1066x600 = (133,0)），
## 底图按 1:1 画在棋盘左沿再往左 [constant BACKGROUND_OFFSET_X]
func relayout() -> void:
	var view := size
	if view.x <= 0.0 or view.y <= 0.0:
		view = get_viewport_rect().size
	_origin = Vector2((view.x - BOARD_SIZE.x) * 0.5, (view.y - BOARD_SIZE.y) * 0.5)
	if background != null:
		background.position = _origin - Vector2(BACKGROUND_OFFSET_X, 0.0)
		var texture := background.texture
		if texture != null:
			background.size = texture.get_size()
	_place_layer(terrain)
	_place_layer(lawn)
	## 门内景跟着棋盘走（下层在草坪下、上层在实体上）
	_place_layer(_door_bottom)
	_place_layer(_door_top)
	## 草皮画布跟着棋盘走（它在 BackgroundLayer 里，坐标仍是原版 800x600）
	_place_layer(_sod_root)
	## 天气层盖满整个视口（浓雾要罩住两侧的场景，不只棋盘）
	if effects != null:
		effects.position = Vector2.ZERO
		effects.size = view
	_place_fog_field()
	_apply_fog()
	_place_storm()


## 把草坪层摆到原版棋盘的位置上（内部坐标 = 原版 800x600）
func _place_layer(layer: Control) -> void:
	if layer == null:
		return
	layer.position = _origin
	layer.size = BOARD_SIZE


## 底图左上角在视口里的位置（HUD 与后续战场层按它对齐）
func get_battle_origin() -> Vector2:
	return _origin


## 原版棋盘矩形（视口坐标）
func get_board_rect() -> Rect2:
	return Rect2(_origin, BOARD_SIZE)


## 草坪层（植物 / 僵尸 / 机制节点都挂这里）
func get_lawn() -> Control:
	return lawn


## 地形层（泳池水面这类画在实体下面的东西）
func get_terrain() -> Control:
	return terrain


## 天气 / 演出层（浓雾、一次性特效），盖满视口
func get_effects() -> Control:
	return effects
#endregion


#region 几何（原版 `GridToPixelX()` / `GridToPixelY()`）
## 格子左上角（`Lawn` 内坐标，与底图同一套 800x600 坐标）
func grid_to_pixel(grid_col: int, grid_row: int) -> Vector2:
	var x := float(grid_col) * cell_width + LAWN_XMIN
	var y := float(grid_row) * cell_height + LAWN_YMIN
	if roof_slope:
		y += ROOF_Y_OFFSET
		if grid_col < 5:
			y += float(5 - grid_col) * ROOF_SLOPE_STEP
	return Vector2(x, y)


## 僵尸脚底 y（原版 `Zombie::GetPosYBasedOnRow()` = `Board::GetPosYBasedOnRow(mPosX + 40, row) - 30`）
##
## 非屋顶 = 行顶 - 30；屋顶用末列 y（已含 -10），并按 `mPosX + 40 < 440` 补斜坡。
## 僵尸往左走时 y 要跟着变，出生点算一次后别写死。
func get_zombie_y(pos_x: float, row: int) -> float:
	var y := grid_to_pixel(COLUMNS - 1, row).y - ZOMBIE_Y_OFFSET
	if roof_slope:
		var sample_x := pos_x + ZOMBIE_SAMPLE_OFFSET_X
		if sample_x < ZOMBIE_SLOPE_X:
			y += (ZOMBIE_SLOPE_X - sample_x) * ZOMBIE_SLOPE_FACTOR
	return y


## 整格矩形（种植 / 命中判定用）
func get_cell_rect(grid_col: int, grid_row: int) -> Rect2:
	return Rect2(grid_to_pixel(grid_col, grid_row), Vector2(cell_width, cell_height))


## 这一格的「格子中心」（只需要几何中心的地方用；僵尸落行用 `get_zombie_y()`）
func get_cell_center(grid_col: int, grid_row: int) -> Vector2:
	var cell := get_cell_rect(grid_col, grid_row)
	return cell.position + cell.size * 0.5


## 植物的渲染锚点 = 格子左上（原版 `Plant::PlantInitialize()` 的 `mX/mY`
## 直接等于 `GridToPixelX/Y()`；R2GA 转出来的场景原点就是 reanim 原点，各部件自带偏移）。
##
## 种下的植物与「目标格子幽灵」（`PlantPlacementPreview`）都用这个点，
## 别换成格子中心：那会把整株推到格子右下，跨到下一行去。
## 原版还有一档 `PlantDrawHeightOffset()`（花盆 / 睡莲 / 水面浮动 …）暂未移植，一律按 0。
func get_plant_anchor(grid_col: int, grid_row: int) -> Vector2:
	return grid_to_pixel(grid_col, grid_row)


## 鼠标点（视口 / 画布坐标）落在哪一格：返回 (列, 行)，点不在草坪上返回 (-1, -1)
##
## 逐格判矩形而不是套公式反推：屋顶斜面每列的高度不同，反推要分情况；
## 9×6 格最多 54 次判矩形，点在草坪之外的点击本来就该走这条慢路径。
func get_cell_at(point: Vector2) -> Vector2i:
	var local := point - get_battle_origin()
	for row in rows:
		for col in COLUMNS:
			if get_cell_rect(col, row).has_point(local):
				return Vector2i(col, row)
	return Vector2i(-1, -1)
#endregion
