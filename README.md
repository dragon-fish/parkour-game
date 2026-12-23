<div align="center">

<img src="docs/images/cover.jpg" alt="project.pkg">

# project.pkg

🏃‍♀️ 用 Godot 重新跑一遍《镜之边缘》

**project.pkg** 是由机智的小鱼君开发的第一人称跑酷游戏。跑、跳、滑铲、翻越、蹬墙跑、爬墙、抓边、荡单杠、滑索、走平衡木、落地翻滚，一口气全都有，空中还能来个急转身。

<sub>封面为离线渲染，请以实机画面为准。游戏宣传片嘛，谁不加点料呢？</sub>

</div>

## 有多厉害？

- 🔬 **不靠回忆，靠解剖。** 我们把 2008 年的原版拆开读了一遍，写成 [15 章研究手册](docs/mirrors-edge-deep-research/README.md)。代码里有 500 多处标注写着「确证」，都是从原版里读出来或者量出来的；哪些是猜的，也老实写着是猜的。
- 👟 **一个游戏，两种脚感。** 「ME」照着原版的动作逻辑移植，连它的怪脾气一起搬；「DF 特调」是我们自己磨出来的手感，更跟手，默认就是它。
- 🎬 **能看懂原版的关卡脚本。** 我们写了一个 [Kismet 解释器](docs/kismet-runtime.md)，门、电梯、火车和过场都按关卡设计师当年连的那张图来演。
- 🎵 **副歌会等你。** 主菜单的音乐[不硬切](docs/music-transitions.md)，它踩着拍子进铺垫，让副歌自己砸下来。
- 🧪 **1500 多个测试盯着她跑。** 摔跤可以，穿墙不行。
- 👁️ **第一人称、第三人称随便切。** 按一下 `V`，欣赏一下自己刚才有多帅。

## 快速上手 / Quick Start

用 **Godot 4.7** 打开项目，按 `F5` 进菜单，在「选择章节」里挑「DF 测试场」，开跑。

> 仓库里只有代码和我们自己的场景。原版关卡、角色模型都**不在**这里，所以「新游戏」暂时点不动，也看不到主角的身体。

键位、测试、换上自己的角色模型，都在 [上手指南](docs/getting-started.md) 里。

## 更多文档

| 文档 | 内容 |
| --- | --- |
| [上手指南](docs/getting-started.md) | 怎么跑起来、键位、测试、角色与动画 |
| [原版研究手册](docs/mirrors-edge-deep-research/README.md) | 速度、墙面动作、镜头、状态机……拆到底 |
| [手感备忘录](docs/feel-backlog.md) | 哪些量过，哪些故意不一样，哪些还没做对 |
| [关卡模板](docs/level-templates.md) | 想自己搭一关，从这里开始 |

---

🏃‍♀️ A first-person parkour game built with Godot, inspired by *Mirror's Edge* (2008).

> [AGPL-3.0-only](LICENSE)，也可以谈[商业授权](COMMERCIAL-LICENSING.md)。第三方组件与素材遵循[各自的许可](NOTICE.md)。
>
> project.pkg Copyright © 2026-present dragon-fish
>
> 本项目是爱好者作品，与 EA、DICE 没有任何关系。*Mirror's Edge* 是其权利人的商标。

See more: [GitHub](https://github.com/dragon-fish/parkour-game) | [Contributing](CONTRIBUTING.md) | [File Issues](https://github.com/dragon-fish/parkour-game/issues)
