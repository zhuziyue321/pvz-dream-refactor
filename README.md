<!-- AGENT-DOC: human -->
# PVZ-Dream-Refactor

用 Godot 4.7 + GDScript 重写的《植物大战僵尸》同人基座：表现对齐原版 C++ 实现，模组机制走类 Minecraft Forge 方向。

## 现状

已移植加载界面（标题画面、草皮加载条、资源预热、模组安装阶段）与主菜单占位；角色、关卡、卡片、用户系统尚未移植。

## 怎么跑

需要 Godot 4.7（`test/find_godot.ps1` 会按 `-Godot` 参数 → `$env:GODOT` → `tools/godot/` → 同级目录 → PATH 顺序查找）。

```powershell
# 打开游戏
godot --path .

# 编译 + 启动冒烟（交付门禁）
powershell -ExecutionPolicy Bypass -File test/check_scripts.ps1
```

## 目录

| 位置 | 内容 |
| ---- | ---- |
| `src/` | 代码与场景（`core/` 框架、`menus/` 界面） |
| `pak/` | 原版解包素材（图片 / 音效 / reanim） |
| `assets/` | `pak/` 之外的自制素材 |
| `test/` | 门禁与引擎定位脚本 |
| `docs/` | 规范、验证、架构、模块说明、备忘 |

## 文档

- AI Agent 入口：[`AGENTS.md`](AGENTS.md)
- 文档索引：[`docs/README.md`](docs/README.md)
