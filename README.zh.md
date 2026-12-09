# Eutopia

[English](README.md) | 中文

> Astra Harness 的一个幻影（eidolon）—— 影子、幽灵、一个用 Guile Scheme 写的乌托邦。
> 但试金石的全部用途，就是让影子接受检验。

Eutopia 是一个用 Guile Scheme 从第一原理写起的实验性智能体 harness。它不是
DeepSeek Harness 的发行版，不是 Astra Harness 的分支，也不是它们的重写：它与二者
共享协议与数据格式，从不共享代码。

名字取自 Thomas More《乌托邦》里 `eu-` 那一半 —— 是承诺，不是借口。
`ou-topos` 说「没有这个地方」；`eu-topos` 说「一个更好的地方，而且它可以被检验」。
在这个项目里，一条没有反证条件的断言不算数。

**范围：POSIX 宿主。** Windows 与 macOS 不在当前交付范围内；理由，以及会重新
开启这个问题的条件，记录在[设计理由](docs/design-rationale.zh.md)。

## 本项目断言什么

三条断言，每条都附带「它在什么情况下是错的」。完整陈述只出现在
[设计理由](docs/design-rationale.zh.md)：

1. 判官在进程边界上不可达，而不是依约定不可达：它不存在于提议者的地址空间、
   文件系统或凭据中。
2. 角色是数据，不是构建：同一个二进制，凭一份策略文件就是编排者、看护者或执行者。
3. 配置就是程序：装载一个实例等于求值它，因此没有「解析 → 校验 → 编译 → 加载」
   这道桥。

第一条是承重的那一条。它若不成立，本项目就没有论证。

## 文档

| 文档 | 类型 | 回答 |
|:--|:--|:--|
| [体系结构](docs/architecture.zh.md) | reference | 系统是什么，以及什么可以跨越每一道边界 |
| [实例](docs/instance.zh.md) | reference | 一份实例文档声明什么，装载时发生什么 |
| [隔离](docs/isolation.zh.md) | reference | harness 启动的进程如何被约束 |
| [协议](docs/protocol.zh.md) | reference | 对外接口：传输、会话、能力 |
| [会话](docs/session.zh.md) | reference | 一个任务如何被记录、投影与压缩 |
| [工具](https://github.com/Astra-Lab-Group/eutopia-tools/blob/master/docs/reference/registry.zh.md) | reference | 一个能力如何被声明、调用与返回 |
| [RSI](docs/rsi.zh.md) | reference | 观察、阈值、请求与台账 |
| [判官](docs/judge.zh.md) | reference | 判官进程、它的接口与它的边界 |
| [委派](docs/delegation.zh.md) | reference | 子智能体、团队与长任务目标 |
| [界面](docs/interface.zh.md) | reference | Web 与桌面客户端及其边界 |
| [分发](docs/distribution.zh.md) | reference | 一个模块如何获得，以及为什么只有一种方式 |
| [安装](docs/installing.zh.md) | how-to | 获得一个可运行实例并验证它 |
| [开发](docs/developing.zh.md) | how-to | 迭代时如何构建、测试、钉住一个模块 |
| [设计理由](docs/design-rationale.zh.md) | explanation | 为什么这样构建，以及什么能证伪它 |
| [命名](docs/naming.zh.md) | explanation | 为什么叫 *Eutopia*，以及这个名字要求什么 |
| [术语](docs/terminology.zh.md) | appendix | 三语对照的词汇表 |

## 如何参与

在设计理由通过评审之前，一切都只是文档：harness 的源码尚不存在，而 `PLAN.md`
规定的是每个里程碑在什么条件下**停止**，而不是继续。

## 许可证

AGPL-3.0-or-later。见 [LICENSE](LICENSE)。
