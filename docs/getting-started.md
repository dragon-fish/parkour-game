# 上手指南

← 返回 [README](../README.md)

## 跑起来

需要 **Godot 4.7**。4.x 各个版本之间常有不兼容的改动，请不要随手用别的版本。

用编辑器打开项目，按 `F5` 进主菜单，再选「选择章节 → DF 测试场」。命令行也可以直接进场景：

```sh
godot --path . res://scenes/generated/df_arena.tscn   # DF 测试场：各种动作的训练区
godot --path . res://scenes/main.tscn                 # 灰盒训练场
```

- 克隆时用普通的 `git clone`。子模块是私有仓库，里面是不能公开分发的关卡、模型和付费动画。没有它，「新游戏」和其余章节点了不会有反应。
- 第一次导入资源如果中途崩溃，再打开一次即可。
- 建议把引擎放进 `.engine/`（不入库）。测试工具会自己去那里找，也能避免用错版本。

## 键位

除标了「固定」的以外，都能在设置里改。

| 按键 | 作用 |
| --- | --- |
| `W` `A` `S` `D`、鼠标 | 移动、转视角 |
| `空格` | 跳跃，以及一切向上的动作 |
| `Shift` | 蹲下、滑铲，以及一切向下的动作 |
| `Ctrl` | 按住慢走 |
| `Q` | 转身 180 度 |
| 鼠标左键 | 踢 |
| `V` | 切换第一、第三人称 |
| 滚轮、鼠标中键 | 第三人称下调远近；按住中键拖动调构图，单击换肩 |
| `R`（固定） | 轻按回检查点，长按从头开始这一关 |
| `空格`（固定，过场中） | 跳过过场 |
| `Esc`（固定） | 暂停菜单 |

## 两套动作模式

在设置里选，进关之后不能换。第一、第三人称共用同一套动作和动画，只有镜头不同。

- **DF 特调**（默认）：继续打磨中的手感。设计见 [DF 玩家规格](superpowers/specs/2026-12-22-df-player-design.md)。
- **ME**：照原版逻辑移植，留作参照。依据见[原版逻辑反编译](mirrors-edge-deep-research/15-原版逻辑反编译.md)。

代码注释里的 `[ME:CONFIRMED]` 等标签表示一条关于原版的说法有多可靠，定义见[可信度分级](mirrors-edge-deep-research/01-方法论与可信度分级.md)。

## 跑测试

测试通过 [Bun](https://bun.sh) 启动：

```sh
bun tools/run_tests.ts                 # 全部
bun tools/run_tests.ts slide crouch    # 只跑文件名匹配的
```

不要直接调用 GUT。这个脚本会先刷新 Godot 的全局类缓存，否则新加的 `class_name` 找不到，测试会全部失败；它还会加上 `--fixed-fps 60`，把几分钟缩短到几十秒。

## 角色与动画

仓库里**没有角色模型**。没有模型也能玩，测试也能跑，只是看不到身体。

想挂上自己的模型，新建一个 `BodyProfile` 资源（[`scripts/player/body_profile.gd`](../scripts/player/body_profile.gd)），指向模型和动画库，再在 `scenes/player/local/profiles/local.cfg` 里写上它的路径：

```ini
[body]
profile="res://scenes/player/local/profiles/my_character.tres"
```

`local/` 文件夹不入库。

仓库自带 Quaternius Universal Animation Library 的免费版（CC0）。完整版是付费的，不在这里分发，购买和放置方法见 [FULL-LIBRARY.md](../assets/animations/FULL-LIBRARY.md)。缺少的动画会自动换成别的，不会报错。

## 参与开发

- 仓库结构和约定：[CLAUDE.md](../CLAUDE.md)
- 踩坑换来的经验：[`.claude/skills/`](../.claude/skills/)，写给 AI 看，人读也一样有用
- 提交代码前请看 [CONTRIBUTING.md](../CONTRIBUTING.md)。许可的完整说明在 [LICENSE](../LICENSE) 和 [COMMERCIAL-LICENSING.md](../COMMERCIAL-LICENSING.md)
