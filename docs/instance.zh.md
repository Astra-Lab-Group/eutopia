# 实例

[English](instance.md) | 中文

一份实例文档的结构：它声明哪些东西，每个字段的语义，以及装载时发生什么。

## 范围

本文固定到「实例文档的语法与语义」这一层。它不规定组件内部的配置形状——那是各组
件自己的事；也不规定装载器的实现。

## 实例文档是什么

一份实例文档是一段 Scheme 程序，描述一个运行中的 harness 实例：它的角色、它装配
哪些组件、每个组件拿到什么配置、它的策略阈值是多少。

装载它等于求值它。因此文档里的每一个构造子都是普通的 Scheme 表达式，没有第二套
求值规则。

```scheme
(eutopia
  (instance
    (name "sl00-executor")
    (role executor))

  (components
    (component
      (id llm)
      (name eutopia-llm-deepseek)
      (version "0.1.0")
      (config ((endpoint "https://api.example.com") (model "chat-1"))))
    (component
      (id terminal)
      (name eutopia-tool-terminal)
      (version "0.1.0")
      (inject sandbox subprocess)))

  (policy
    (thresholds
      (min-count 5)
      (min-growth 3)
      (cooldown-hours 48)
      (window-hours 168))))
```

## 顶层结构

| 形式 | 必需 | 含义 |
|:--|:--|:--|
| `instance` | 是 | 实例的身份与角色 |
| `components` | 是 | 装配哪些组件；至少一项 |
| `policy` | 否 | 阈值与其他可调参数 |
| `judge` | 否 | 判官进程的地址与凭据范围；缺省表示不启用改进 |

**缺少 `instance` 或 `components` 是构造错误。** 装载器在求值前不做语法检查，但
构造子会在缺少必需字段时失败。

## `instance`

| 字段 | 必需 | 含义 |
|:--|:--|:--|
| `name` | 是 | 实例名。用于观测记录、会话归属与日志 |
| `role` | 是 | `orchestrator` / `guardian` / `executor` |

**`role` 缺失时装载失败。** 不存在默认角色。

`name` 在一个部署内应当唯一；装载器不强制，但同一个 `name` 的两个实例写同一个观测
目录会产生互不兼容的分段。

## `components`

每一项是一个组件行。字段：

| 字段 | 必需 | 含义 |
|:--|:--|:--|
| `id` | 是 | 实例内唯一。同 `id` 的第二行覆盖第一行 |
| `name` | 是 | 解析键，解析为可装载的源码 |
| `version` | 否 | 语义化版本，解析为一个 tag |
| `commit` | 否 | 直接锁定一个提交；开发期使用 |
| `inject` | 否 | 依赖的服务名列表 |
| `config` | 否 | 传给该组件的配置，形状由组件自己定义 |

**`version` 与 `commit` 至少写一个。** 两者都不写是构造错误；两者都写时 `commit`
优先，并在装载时记录一条警告。

**`id` 决定替换关系。** 一个实例的组件集合由 `id` 唯一化；后出现的同 `id` 行替换
前面的行，而不是叠加。

## `policy`

| 字段 | 含义 |
|:--|:--|
| `thresholds` | 触发改进请求的三道闸与观察窗口 |
| 其他 | 由启用它的组件定义 |

阈值字段的语义见 [RSI 契约](rsi.zh.md)。本文只规定它在实例文档中的位置：它是
`policy` 下的一节，而不是某个组件的 `config`。

**这个位置是刻意的。** 阈值是实例的属性而非组件的属性：同一份组件集合、不同的阈值，
是两个不同的实例。

## `judge`

| 字段 | 必需 | 含义 |
|:--|:--|:--|
| `command` | 是 | 启动判官进程的命令行 |
| `scope` | 是 | 判官可见的路径集合；harness 对这些路径只读 |

**缺省表示不启用改进层。** 一个没有 `judge` 节的实例不能提出改进请求，`eutopia-rsi`
若同时被装配则装载失败——两个声明互相矛盾时，矛盾在装载时暴露，而不是在第一次改进
时暴露。

## 装载时发生什么

```mermaid
sequenceDiagram
    participant L as 装载器
    participant D as 实例文档
    participant C as eutopia-cordis
    participant P as 组件

    L->>D: 读取并求值
    D-->>L: 一份实例记录
    L->>L: 检查必需字段
    L->>C: 建立根上下文
    loop 每一个组件行，按依赖可满足的顺序
        L->>C: 提供一个上下文
        C->>P: 装载并执行效应体
        P-->>C: 该组件提供的服务
    end
    C-->>L: 全部组件活动或等待
```

**求值发生在装载之前。** 文档中任何构造失败（缺字段、类型不符、端点不是合法 URL）
都在第一个组件装载之前发生。

**顺序不由书写顺序决定。** 组件的装载顺序由依赖满足关系决定；一个组件在它声明的
依赖出现时自动激活。书写顺序只影响同名 `id` 的覆盖关系。

## 开发期与生产期

| 场景 | 怎么写 |
|:--|:--|
| 锁定发布版本 | `(version "0.1.0")` |
| 针对本地工作树开发 | `(commit "abc1234")` |
| 两份实例只差阈值 | 相同的 `components`，不同的 `policy` |

**开发期的覆盖不产生第二个获取方式。** `(commit ...)` 是同一个解析器的另一种输入，
不是绕过解析器的入口。见[分发](distribution.zh.md)。

## 本文不决定什么

- 每个组件的 `config` 形状：在组件自己的文档。
- 解析器如何把 `name` 与 `version` 变成源码：在[分发](distribution.zh.md)。
- 阈值的数值与判定公式：在 [RSI 契约](rsi.zh.md)。
