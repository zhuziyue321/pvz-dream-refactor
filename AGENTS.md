<!-- AGENT-DOC: index -->
# AGENTS.md —— AI Agent 入口

> 读到这里就够了：§2 是红线，其余按需去 `docs/`。

## 1. 项目速览

| 项 | 值 |
| -- | -- |
| 项目 | 从 `../Dream` 移植的 Godot 版《植物大战僵尸》同人基座 |
| 引擎 / 语言 | Godot 4.7 / GDScript（版本口径以 `project.godot` 的 `config/features` 为准） |
| 参照仓库 | 原版参照 `../stabledecompile-master`（表现基准）；Godot 实现参照 `../Dream`；`../PVZ-Godot-Dream_20261005_v1.3.0` 只用来取可能的 16:9 资源 |
| 主要变更 | 模组机制改为**类 Minecraft Forge** 架构（事件总线 / 生命周期钩子 / 带命名空间的注册表 / 依赖排序均已落地） |
| 已移植 | 加载界面（标题画面 + 草皮加载条 + 资源预热 + 模组安装阶段）、主菜单（选关屏界面层：入场动画 / 模式木牌 / 提示弹窗）、用户系统（多用户 / 切换 / 新建 / 改名 / 删除 / 基础档）、战斗地基（场景表 / 流程表 / 冒险存档）、植物注册表 + 全植物动画（R2GA 转换，见 `docs/模块/植物.md`）、僵尸注册表 + 全僵尸动画（含部件遮罩，见 `docs/模块/僵尸.md`）、战斗实体基类（`Entity` + 血量组件 + 阵营，`Plant` / `Zombie` / `Bullet` 继承，见 `docs/模块/实体.md`）、子弹 14 种（`Bullet` 完整外观 + 原版弹道 + 命中，`bullet` 表，见 `docs/模块/子弹.md`）、出战卡槽（卡片表 / 卡槽栏 / 阳光 / 冷却 / 戴夫推销扩充，见 `docs/模块/卡槽.md`）、选卡界面（SeedChooser 面板 / 卡组写回，见 `docs/模块/选卡界面.md`）、出怪系统（本关允许表 / 点数 / 权重 / 旗帜波 / 行限制，见 `docs/模块/出怪.md`）、白天 8 株植物行为（射击 / 产阳光 / 炸弹 / 地雷 / 吞食 + 子弹碰撞层，见 `docs/模块/植物.md` §5）、关卡结束战利品（掉落 → 拾取特效 → 淡出/推车换钱 → 颁奖屏，见 `docs/模块/战利品.md`）、钱币系统（`Coin` 金/银/钻：扇开 / 僵尸掉钱落地 → 飞钱袋 → 左下钱库 → 钱包落账，见 `docs/模块/金币.md`）、迷你游戏·坚果保龄球（挑战表 16 / 20 波 / 传送带 / 保龄坚果 / 通关记录，见 `docs/模块/坚果保龄球.md`）、迷你游戏·打僵尸（挑战表 29 / 12 波 / 墓碑放怪 / 锤击 / 固定 3 卡，见 `docs/模块/打僵尸.md`）、冒险 1-5~1-9（1-5 戴夫对话 + 铲子教学 + 坚果保龄球，1-6~1-9 常规关；见 `docs/模块/关卡1-5~1-9.md`）、冒险 1-10（迷你 boss：传送带 7 卡权重 / 出怪 ×3 / 首波 1 秒；见 `docs/模块/关卡1-10.md`）、冒险 2-1~2-9（夜晚：开场墓碑 / 特殊墓碑 / 最后一波墓碑爬僵尸 / 咬咬碑；2-5 是唯一无墓碑关，见 `docs/模块/关卡2-1~2-4.md`、`docs/模块/关卡2-5.md`、`docs/模块/关卡2-6~2-9.md`）、冒险 2-10（夜晚迷你 boss：13 座墓碑 / 传送带 7 卡权重 / 出怪 ×3 / 首波 1 秒；见 `docs/模块/关卡2-10.md`）、冒险 3-1~3-4（后院泳池：6 行水道 / 莲叶种植 / 进水鸭子圈 / 潜水僵尸泳姿，3-1 戴夫开场，见 `docs/模块/关卡3-1~3-4.md`）、冒险 3-6~3-9（冰道 / 冰车碾植物 / 雪橇车滑冰脱轨 / 海豚骑士跳水跃植物，见 `docs/模块/关卡3-6~3-9.md`）、冒险 3-10（泳池迷你 boss：传送带 8 卡权重 / 出怪 ×3 / 首波 1 秒 / 海蘑菇奖励，见 `docs/模块/关卡3-10.md`）、冒险 4-5（夜前院砸罐子：三批 15/20/25 罐 / 提示罐 0/2/3 / 无波次 / 0 阳光 1 卡 / 分裂豌豆奖励，见 `docs/模块/关卡4-5.md`）、迷雾僵尸 4-x（小丑炸匣 / 气球飞行与落地 / 矿工钻地出土 / 跳跳高跷 / 雪人逃跑掉钻，见 `docs/模块/迷雾僵尸.md`） |
| autoload | `Log` `GlobalUtils` `SoundManager` `DisplaySettings` `KeyBindings` `UserManager` `ModLoader` `SettingsPanel` |
| 顶层排布 | `src/`（代码 + 场景）、`pak/`（原版素材）、`assets/`（自制素材）、`test/`（门禁）、`docs/` |
| 主场景 | `res://src/menus/title_screen/title_screen.tscn` → `res://src/menus/start_menu/start_menu.tscn` |

## 2. 代码红线（违反即打回）

1. 资源一律 `res://` 绝对路径。
2. 日志一律 `Log.*`，禁止裸 `print()` / `printerr()`（`logger.gd` 内部除外）。
3. 代码取资源走 `AssetRegistry`，不写裸 `load()`；`.tscn` 的 `ext_resource` 不受限。
4. 场景切换走 `GlobalUtils.change_scene()`，不直接 `change_scene_to_file()`。
5. 模组能力走 `ModLoader`，业务代码不扫模组目录。
6. 数据驱动 + 组件化：角色 = base 场景 + 组件，状态在组件、宿主只转发不复制。
7. 一关专属机制留在关卡脚本，复用 ≥2~3 关才上浮。
8. 交付前跑编译门禁：`powershell -ExecutionPolicy Bypass -File test/check_scripts.ps1`，`result=PASS` 即算过。
9. 表现以 `../stabledecompile-master` 为准，差异写进注释或对应 `docs/模块/<名>.md`（跨模块才用 `备忘.md` 一行）。
10. `pak/` **只读**：不手改 / 不增删 / 不改名里面任何一个文件（Godot 自动生成的 `.import` 不去手改）。要换贴图、音频就放 `assets/`，由代码或 `AssetRegistry` 指向 `assets/` 的那份。
11. 原版素材的 id **查表不猜名**：图片 / 字体 / 音效查 `pak/properties/resources.xml`，粒子效果查 `../stabledecompile-master/Sexy.TodLib/TodParticle.cpp`（枚举名 ≠ xml 文件名，`pak/particles/` 里有死文件）。见 `docs/架构.md` §5.1。

> 完整表述、例外与落位见 `docs/规范.md`；这里不重复。

## 3. 文档

- `docs/README.md` —— 索引，先看它
- `docs/规范.md` —— 红线、落位、命名、移植、协作
- `docs/验证.md` —— 交付前判要不要开游戏
- `docs/架构.md` —— 分层、启动链路、模组、资源管线
- `docs/模块/<名>.md` —— 某个模块的机制与回归清单
- `docs/备忘.md` —— 待办 + 一句话决策 / 裁剪 / 踩坑（≤60 字，机制细节在 `docs/模块/`；历史在 `docs/备忘/`）

## 4. 改代码四步

1. **读规则**：`docs/规范.md`；涉及模组 / 加载流程先看 `docs/架构.md`。
2. **写代码**：需要原版机制细节时对照 `../Dream` 与 `../stabledecompile-master`；新资源走 `AssetRegistry`。
3. **门禁**：`test/check_scripts.ps1` → `result=PASS`。
4. **记录**：机制 / 差异 / 裁剪写进 `docs/模块/<名>.md`；`docs/备忘.md` 只加一句 ≤60 字的结论或待办（不写也不打回）。

> 一个逻辑单元一笔提交，别 `git add -A`。仓库未初始化 git 时跳过提交，已初始化则按 §5 提交 / 推送。

## 5. Agent 约定

1. 不使用 subagent（不派生子代理）。
2. 在带 git 的目录里，工作完成后提交；代理在线（可联网）则推送。
3. 目录里有 AGENTS.md 就先读它（本文件），再按 §3 去 `docs/`。

## 6. 一句话

> 门禁过就交付；开游戏证明「能玩」是加分，不是义务。
