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
  (name 'astra-guix)
  (url "<forge>/Astra-Lab-Group/astra-guix.git")
  (commit "<sha>"))
```

channel 就是那把锁。它为每个模块指定恰好一个 commit，而对它的修改是一次
可评审、带签名、有版本约束的行为。实例运行 channel 所说的东西，别的都不运行。

**没有第二条路。** 没有加载器会去扫描更新副本的目录，没有解压在仓库旁边的
tarball，没有私有注册表。同一个模块的第二个来源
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

channel 仓库定义官方集合中的每一个包。一个文件，还是每个包一个模块——由 channel 自己决定——
但必须是**一处**命名这次发布包含什么：想知道这一版交付了什么的人，读一个仓库而不是七个。

```scheme
;; 在 channel 仓库里
(define-public eutopia-context
  (package
    (name "eutopia-context")
    (version "0.1.0")
    (source (origin (method git-fetch)
                    (uri (git-reference (url "<forge>/Astra-Lab-Group/eutopia-context.git")
                                        (commit "<sha>")))
                    (sha256 (base32 "<hash>"))))
    (build-system guile-build-system)
    (inputs (list guile-3.0))
    (synopsis "Context management for the Eutopia harness")
    (home-page "...")))
```

**组件仓库自带的 `guix.scm` 是开发环境，不是包。** 它的存在是为了在检出上能跑
`guix shell -D -f guix.scm -- make check`，它不安装任何程序。部署安装的包是 channel 的定义，
按 channel 钉住的 commit 构建。

**插件的包跟着插件走。** 官方集合在这里定义，因为项目拥有它；别人写的组件自带包定义，channel
增加一行引用它。规则是**发布命名它交付的东西**，而不是每个定义都必须在一个文件里。

| 层 | 所有者 | 格式 |
|:--|:--|:--|
| 模块源码 | 模块自己的仓库 | 任意 |
| 包定义 | channel 仓库 | Guile Scheme |
| channel 成员与钉版本 | channel 仓库 | Guile Scheme |

## 包

channel 定义八个包。七个有源码，钉在某次提交上；一个没有源码，因为它是**集合**而非其中一件。

| 包 | 装什么 |
|:--|:--|
| `eutopia` | 产品：下面所有包，一起安装 |
| `eutopia-core` | 组件所构建于的核心库 |
| `eutopia-cordis` | 其它各层赖以组装的组合语义 |
| `eutopia-context` | 上下文压力、压缩与投影 |
| `eutopia-execution` | 子进程、沙箱与许可 |
| `eutopia-tools` | 工具注册表与一个完整智能体所拥有的工具 |
| `eutopia-security` | 委派与 harness 自己持有的凭据 |
| `eutopia-cli` | 外壳，以及 `eutopia` 可执行文件 |

**这些名字指的不是一回事。** `eutopia` 是用户安装的东西，`eutopia-cli` 是运行的东西；核心库叫
`eutopia-core`，因为产品已经占住了它的 README 开头那个名字。

## 发布交付什么

channel 的包是部署用来组合的**库**。想运行一个智能体的用户需要下一层，而它属于这次发布：

| 层 | 用户得到什么 | 消费 |
|:--|:--|:--|
| 产品 | `eutopia`，一个装齐整个 harness 的包 | 包层 |
| 包 | 每个组件一个包——`eutopia-core`、`eutopia-tools` 等——可单独安装与替换 | channel |
| 程序 | `eutopia`，一个加载实例文档并运行一个任务的可执行文件 | 包层 |
| 实例 | 用户自己的实例文档 | 不消费任何东西——它是部署决定 |

**产品是一个没有自己源码的包。** `eutopia` 命名这次发布：安装它，就是安装外壳、工具面、执行层、
凭据与上下文机制，各自钉在本 channel 所钉的那次提交上。它不携带源码，因为它是**集合**而非其中一
件，而组件的包才是某一件所在之处。这个名字属于产品，所以核心库叫 `eutopia-core`。

**程序就是 `boot`：一个文档路径变成一个可运行的 harness。** 它作为可执行文件随 `eutopia-cli` 包
发布，与各组件并列而非作为其中之一：它正是加载文档的那一方，因此没有文档命名它。
[程序](../reference/program.zh.md)陈述它做什么、以及它不是什么。

```sh
eutopia --instance ./local.scm "列出这里的文件"
```

**实例文档从不被分发。** 它作为代码治理，因为它能达到它所启动进程的信任级别，但发布不携带任何
实例：使用指南里的那份是示例，不是默认值。

**自包含产物是同一组钉版本，不是第二条路。** `guix pack` 从这些定义产出一个 tarball 或镜像，
用户解开并运行，无需安装 Guix。交付格式可以变，钉版本的集合不变。

**这次发布没有按平台或按前端拆分的产物。** 只有一个 POSIX 构建和一个程序。按平台或按前端排列
是后续发布的事，现在写下来就是承诺一个并不存在的形状。

**组件在 channel 钉住的位置打 tag。** 名字是推导出来的——去掉组件名的 `eutopia-` 前缀，
追加 `-v` 与版本号，于是 0.2.0 的 `eutopia-llm` 就是 `llm-v0.2.0`——这正是让 tag 成为默认钉法
的原因：它读起来是个名字，解析到一个 commit。构建会把这个 commit 以及指向它的 tag 记进包里，
于是这一行可以被核对，而不必相信一个没人验证过的说法。

## 规则

1. **组件的版本是它自己的，channel 钉住的是承载它的 commit。** 两者是被核对的，不是被假定
   相等的：一行要的是版本、tag 或 commit，而回答它的是构建时随包记录的证据。
2. **改进靠移动钉版本传播。** 通过评审的改动经由一次 channel 提交到达其他实例，
   从不靠拷贝文件。
3. **本地覆盖是一次求值，不是一次修改。** 需要保留的改动要提交，并移动钉版本。
4. **不要为了让开发更快而增加第二种获取机制。** 覆盖机制就是为此存在的；
   一旦存在第二条路，关于「实例运行哪些模块」的任何陈述都无法核对。

## 平台

channel 描述的是 POSIX 构建。Windows 经由 MSYS2 而非 Guix 获得 Guile，因此它在
这里没有可消费之物——平台问题及其重新开启条件陈述在[设计理由](design-rationale.zh.md)中，不用第二条
分发路径去解决。
