# 分发

[English](distribution.md) | 中文

一个模块如何获得，以及为什么只有一种方式。插件的身份定义在
[体系结构](architecture.zh.md)中；本文只回答源码从哪来。

## 范围

本文陈述获取规则，以及在该规则内可行的开发循环。它不涉及插件模型、协议接口面
或验证协议。

## 唯一的分发路径：Guix channel

模块经由**一个 channel**、在一个钉住的 commit 上到达运行中的实例：

```scheme
(channel
  (name 'eutopia)
  (url "<forge>/Astra-Lab-Group/eutopia-channel.git")
  (commit "<sha>"))
```

channel 就是那把锁。它为每个模块指定恰好一个 commit，而对它的修改是一次
可评审、带签名、有版本约束的行为。实例运行 channel 所说的东西，别的都不运行。

**没有第二条路。** 没有加载器会去扫描更新副本的目录，没有解压在仓库旁边的
tarball，没有私有注册表。每一样都是同一个模块的第二个来源，而两个来源正是
「一支机队以为自己跑的是 A、实际跑的是 B」的成因。

这不是对 Guix 这个工具的偏好。Guile 生态里没有第二个包管理器可选：唯一一个
专门为 Guile 写的实现从未走出零发布，而那个生成包定义的工具是脚手架，不是
管理器。Guix 是唯一活下来的答案，所以这个决定是廉价，而不是勇敢。

## 开发循环不是分发路径

迭代一个模块不应该需要改 channel。Guix 为此提供了覆盖机制，而它是运行本地
工作树的唯一被许可方式：

```sh
# 针对一份 checkout 开发
guix shell -D -f guix.scm -- guile -L src ...

# 在不动 channel 的前提下，用另一个 commit 测试单个模块
guix build --with-commit=eutopia-kernel=<sha> -f guix.scm
```

这两条命令都不产生第二个事实源：它们都是对同一份定义、替换一个输入之后求值，
都不触碰 channel。

## channel 必须包含什么

每个模块是本仓库中的一个包定义；channel 指向本仓库。定义写明源码 commit 与
哈希，因此同一份 channel 文件在两台机器上求值得到同一个 store path。

| 层 | 所有者 | 格式 |
|:--|:--|:--|
| 模块源码 | 模块自己的仓库 | 任意 |
| 包定义 | 本仓库 | Guile Scheme |
| channel 成员与钉版本 | channel 仓库 | Guile Scheme |

## 规则

1. **模块的版本就是 channel 钉住的 commit。** 不需要另一个版本号与之保持同步。
2. **改进靠移动钉版本传播。** 通过评审的改动经由一次 channel 提交到达其他实例，
   从不靠拷贝文件。
3. **本地覆盖是一次求值，不是一次修改。** 需要保留的改动要提交，并移动钉版本。
4. **不要为了让开发更快而增加第二种获取机制。** 覆盖机制就是为此存在的；
   一旦存在第二条路，关于「实例运行哪些模块」的任何陈述都无法核对。

## 平台

channel 描述的是 POSIX 构建。Windows 上没有可用的原生 Guile，因此它在这里没有
可消费之物——平台问题及其重新开启条件陈述在[设计理由](design-rationale.zh.md)中，不用第二条
分发路径去解决。
