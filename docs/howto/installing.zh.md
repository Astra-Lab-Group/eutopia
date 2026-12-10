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

**Linux 是本版本唯一可安装的平台。** macOS 与 Windows 尚无约束后端，逐平台矩阵见[设计理由](../explanation/design-rationale.zh.md)。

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

最小的可运行实例：

```scheme
(eutopia
  (instance (name "local") (role executor))
  (components
    (component (id subprocess)
               (name eutopia-subprocess)
               (version "0.1.0"))
    (component (id sandbox)
               (name eutopia-sandbox)
               (version "0.1.0"))
    (component (id terminal)
               (name eutopia-tool-terminal)
               (version "0.1.0")
               (inject sandbox subprocess))
    (component (id llm)
               (name eutopia-llm)
               (version "0.1.0")
               (config ((format chat-completion)
                        (auth api-key)
                        (endpoint "https://api.deepseek.com/v1")
                        (model "deepseek-chat")
                        (credential "deepseek/api-key")
                        (window 128000))))))
```

**提供者是 `config` 的一个条目，不是组件。** `format` 是请求与回复；`auth` 是凭证从哪里来。
两者各是什么、各自覆盖哪些厂商，见[模型](../reference/model.zh.md)。

结构见[实例](../reference/instance.zh.md)。**`role` 必须写。** 缺角色时装载失败，不存在默认角色。

## 运行

```sh
eutopia --instance ./local.scm "列出当前目录下的文件"
```

一次任务、一次执行、一份输出。0.1.0 没有常驻模式。

## 验证

三道检查，缺一不可：

| 检查 | 期望 |
|:--|:--|
| 版本 | `eutopia --version` 输出版本号 |
| 沙箱 | 一个试图写入工作目录之外的任务被拒绝 |
| 会话 | 第二个任务能看到第一个任务的记录 |

**沙箱检查不是可选的。** 一个沙箱未生效的安装看起来完全正常，直到它需要阻止什么。

## 常见故障

| 症状 | 原因 | 处理 |
|:--|:--|:--|
| `guix pull` 后 `eutopia` 不存在 | channel 未被读取 | `guix describe` 确认 channel 出现 |
| 装载失败，提示缺少 `role` | 实例文档缺角色字段 | 补上 `(role …)`，不要期待默认值 |
| 工具调用全部被拒绝 | 沙箱策略过窄 | 检查实例文档中的策略声明 |
| 会话无法恢复 | 记录最后一条不完整 | 丢弃该条；这是写入中断的正常结果 |
