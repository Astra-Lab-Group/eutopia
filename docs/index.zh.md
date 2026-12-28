# eutopia（中文）

## 范围

本仓库装了什么、读者从哪里开始。它固定首页的形状并指明入口；它不陈述任何组件的契约——每个
组件的契约是[参考](reference/assembly.md)下它自己的文档——也不描述一个部署，那是
[分发](explanation/distribution.md)。

Eutopia 本身：其余部分赖以装配的内核，以及跑一个会话的组件——一个 agent 与驱动它的循环、
给它的提示、它调用的模型，以及每一轮都写进去的记录。

**从体系结构开始。** [体系结构](explanation/architecture.md) 说清有哪些组件、每个负责什么、
在哪里停下；本仓库里没有一样东西不是照着它写的。

- [参考](reference/assembly.md) —— 一个组件的契约：它保证什么，又拒绝什么。
  读者通常从 [程序](reference/program.md) 与[会话](reference/session.md) 开始。
- [解释](explanation/architecture.md) —— 为什么设计是现在这个样子，从[命名](explanation/naming.md)
  到[分发](explanation/distribution.md)。
- [怎么做](howto/installing.md) —— 安装、开发、运维一个部署。
- [附录](appendix/terminology.md) —— 本项目使用的词，以及它拒绝把它们叫成什么。

**本仓库就是产品。** `eutopia-core` 是它的组件所构建的库，`eutopia-cli` 是运行它的东西；
安装二者的通道见[分发](explanation/distribution.md)。
