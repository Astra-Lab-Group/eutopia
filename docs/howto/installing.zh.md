# 安装

[English](installing.md) | 中文

如何获得一个可运行的 Eutopia 实例，以及如何验证它确实在工作。

## 范围

这是一篇 how-to：它假设读者有一台 POSIX 主机与一个可用的 Guix。它不解释为什么
只有一种获取方式——那在[分发](../explanation/distribution.zh.md)。

部署到多台机器是运维关切，不是本文。安装与放置判官见[判官](../reference/judge.zh.md)。
安装界面是另一个客户端。

## 前提

| 项 | 要求 |
|:--|:--|
| 宿主 | POSIX，Linux 为验证平台 |
| Guix | 一个可用的安装，能执行 `guix pull` |
| Guile | 3.0 或更新，由 Guix 提供 |

**Linux 是本版本唯一可安装的平台。** macOS 与 Windows 已有生成其档案的约束后端，但本版本
未验证这两个系统是否强制执行它，逐平台矩阵见[设计理由](../explanation/design-rationale.zh.md)。

## 加入 channel

把 Eutopia 的 channel 加入 `~/.config/guix/channels.scm`，与默认项并列：

```scheme
(cons (channel
        (name 'astra-guix)
        (url "https://github.com/Astra-Lab-Group/astra-guix.git")
        (branch "master"))
      %default-channels)
```

拉取一次：

```sh
guix pull
guix describe          # astra-guix 必须带着一个 commit 出现
```

`guix describe` 是检查，不是 `pull`：一个写进了文件却在输出中缺席的 channel 并未被
读取。

## 写一份实例文档

能回答一个任务的最小实例。它命名五个组件：记录、注册表、循环、模型、外壳。

```scheme
(eutopia
  (instance (name "local") (role executor))
  (components
    (component (id session) (name eutopia-session)    (version "0.1.0"))
    (component (id agent)   (name eutopia-agent)      (version "0.1.0"))
    (component (id loop)    (name eutopia-agent-loop) (version "0.1.0"))
    (component (id cli)     (name eutopia-cli)        (version "0.1.0"))
    (component (id llm)     (name eutopia-llm)        (version "0.1.0")
               (config ((format chat-completion)
                        (endpoint "https://api.deepseek.com/v1")
                        (model "deepseek-chat")
                        (credential "deepseek/api-key")
                        (window 128000))))))
```

**提供者是 `config` 的一个条目，不是组件。** `format` 是请求与回复；凭证是本层解析的一个引用。
两者各是什么、各自覆盖哪些厂商，见[模型](../reference/model.zh.md)。

**文档命名的组件来自 channel。** `eutopia-session` 是 `eutopia` 包中的一个组件，不是它自己的包：
包层是替换边界，而文档命名组件，不命名包。

结构见[实例](../reference/instance.zh.md)。**`role` 必须写。** 缺角色时装载失败，不存在默认角色。

**用工具的任务也要有工具。** 上面这五个在一次模型调用里作答；用工具的任务还要命名
`eutopia-tool-terminal`，以及它背后的 `eutopia-sandbox` 与 `eutopia-subprocess`，
如[隔离](../reference/isolation.zh.md)所述。

## 运行

```sh
eutopia --instance ./local.scm "列出当前目录下的文件"
```

一次任务、一次执行、一份输出。0.1.0 没有常驻模式，外壳也不在多次运行之间持有状态：第二次调用
是一个读同一份文档的新进程，不是一次续跑。

## 验证

两项检查，都是本版本真实存在的：

| 检查 | 期望 |
|:--|:--|
| channel 被读到 | `guix describe` 列出 `astra-guix` 及其 commit |
| harness 能跑 | 命令回答任务并以零退出 |

**命名了没有任何包提供的组件的文档，在启动前就失败。** 这是新部署值得做的那项检查：改动文档里
一个组件名，确认运行报告缺失的名字，而不是产出一个答案。

**沙箱检查需要一个去试探它的任务。** 一个约束未生效的安装看起来完全正常，直到它需要阻止什么；
这项检查是一个试图写入工作目录之外、并被拒绝的任务。它是部署的属性，所以在部署上验证，而不是
由安装者验证。

## 本版本**没有**验证的东西

这个区分比清单本身更重要：按契约检查形状，和对着真实端点检查形状，是两种不同的断言。

| 断言 | 依据 |
|:--|:--|
| `chat-completion` 能回答任务 | 真实端点，一轮文本 |
| `responses`、`anthropic`、`google` | **仅模拟**——请求构造与回复读取按文档形状检查，对着一个桩端点。没有调用任何真实厂商端点 |
| 端到端的工具调用 | 循环与线上映射有离线断言；没有真实端点跑过用工具的任务 |
| `auto` 检测 | 一个只说一种格式、拒绝其余的桩端点——没有探测任何厂商 |

**keyring 的文件 store 不加密。** 它的边界是操作系统账户：`0600` 的文件，放在 `0700` 的目录里。
需要把秘密挡在 root 账户之外、或挡在磁盘之外的部署，需要本版本不附带的后端。

## 常见故障

| 症状 | 原因 | 处理 |
|:--|:--|:--|
| `guix pull` 后 `eutopia` 不存在 | channel 未被读取 | `guix describe` 确认 channel 出现 |
| 装载失败，提示缺少 `role` | 实例文档缺角色字段 | 补上 `(role …)`，不要期待默认值 |
| 工具调用全部被拒绝 | 沙箱策略过窄 | 检查实例文档中的策略声明 |
| 会话无法恢复 | 记录最后一条不完整 | 丢弃该条；这是写入中断的正常结果 |
