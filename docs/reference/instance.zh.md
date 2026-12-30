# 实例

[English](instance.md) | 中文

一份实例文档的结构：它声明哪些东西，每个字段的语义，以及装载时发生什么。

## 范围

本文固定到「实例文档的语法与语义」这一层。它不规定组件内部的配置形状——那是各组
件自己的事；也不规定装载器的实现。

任何组件的 `config` 形状在它自己的文档中。
解析器如何把 `name` 与 `version` 变成源码，在[分发](../explanation/distribution.zh.md)中。
阈值与判定公式在[RSI 契约](rsi.zh.md)中。

## 实例文档是什么

一份实例文档是一段 Scheme 程序，描述一个运行中的 harness 实例：它的角色、它装配
哪些组件、每个组件拿到什么配置、它的策略阈值是多少。

装载它等于求值它。因此文档里的每一个构造子都是普通的 Scheme 表达式，没有第二套
求值规则。

```scheme
(ipsitas
  (name "sl00-executor")
  (role executor)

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

## 一个部署决定的三个问题

**一份实例文档回答三个问题，而它们可以分开：装配了什么、这个部署是谁、以及它与标准装配
有何不同。**

| 层 | 它住在哪里 | 可复用 |
|:--|:--|:--|
| 组件 | `components` 里的一行 | 是 |
| 组合包（bundle） | 一组可复用的行 | 是 |
| 配置（profile） | 一张可复用的子句表单 | 是 |
| **ipsitas（自身性）** | 文档本身 | **否** |
| 覆盖（patch） | 本文档里的 `(patch ...)` | **否** |

**一个组合包是一组属于彼此的行**：一个共享核心、一个入口面、一个发行版自己的增量。组合包是
一个文件，而一个配置是一个文件：它点名所层叠的组合包，并补上让自身成为一种形态的东西——
更多的组件，或它拉起的服务端。（配置也是一个模块；它的表单写法见 assembly.md §bundle 与
profile 是模块。）

```scheme
;; eutopia/profile/acp.scm —— 可复用
(define profile
  '((bundle eutopia)     ;; 这张表单叠加的 bundle
    (serve acp)))        ;; 它拉起的常驻服务端
```

```scheme
;; eunomia.scm — 一份部署
(ipsitas
  (name "eunomia")
  (role orchestrator)
  (persona "...")
  (profile acp)
  (patch
    (component system-prompt
      (config (personaPrefix "...")))))
```

**ipsitas 与覆盖住在实例文档里，不在别处，因为它们是关于这个部署的事实，而不是关于组件如何被
装配的事实。**

**为什么叫 `ipsitas`。** `identity` 已经有了确定的含义：判断两样东西是否相同——一个会话 id、一个
路由键、「这还是同一个智能体吗」的检查。而这一层回答的是「这个部署是谁」，它并不提出那个问题，
所以取一个不携带那个含义的词。`ipsitas` 是拉丁语，意为「自身性」——命名事物本身，而不是它与任
何他物的相同。 一个名为 `acp` 的配置被每一个提供 ACP 的部署使用；而名字 `eunomia` 属于一个。

**覆盖是对装配后的行所做的定点改动**：一个组件的配置、一行被启用或禁用、一行被新增。它不是
一个部署所指向的第二份文档；它是这个部署本身的一部分。

## 顶层结构

| 形式 | 必需 | 含义 |
|:--|:--|:--|
| `ipsitas` | 是 | 根：这个部署本身 |
| `name` | 是 | 实例名 |
| `role` | 是 | `orchestrator` / `guardian` / `executor` |
| `persona` | 否 | 陈述这个部署是谁的那段文本，供其提示使用 |
| `components` | 是，或 `profile` | 装配哪些组件；至少一项 |
| `profile` | 是，或 `components` | 这个部署所起始的可复用装配 |
| `patch` | 否 | 这个部署与其配置的差异 |
| `policy` | 否 | 阈值与其他可调参数 |
| `judge` | 否 | 判官进程的地址与凭据范围；缺省表示不启用改进 |

**一份文件就是一个 ipsitas。** 根形式是 `(ipsitas ...)`，一个部署所决定的一切——它是谁、
它从哪个配置起始、它覆盖了什么、它的策略——都是这个形式的字段。不存在 `instance` 子形式：
`name`、`role` 与 `persona` 就是 ipsitas 自己的字段。

**根是 `eutopia`、或嵌着 `instance` 子形式的文档会被拒绝。** 装载器会说清它找到的根以及
应当写成什么，而不是去猜。按旧形式写的部署文档只需一次编辑：把根改名为 `ipsitas`，并把
`instance` 里的字段提到与配置、覆盖并列的位置。

**`components` 与 `profile` 是二选一。** 直接写出自己那些行的部署不声明配置；从某个配置起始的
部署在其上写一份覆盖。两者都写是一个构造错误：它们描述同一件事，而一份把同一件事说两遍的
文档会与自己产生分歧。

**缺少 `name`、`role` 或 `components` 是构造错误。** 装载器不做语法预检；必需字段缺席时，
构造子会失败。

## `name`、`role` 与 `persona`

| 字段 | 必需 | 含义 |
|:--|:--|:--|
| `name` | 是 | 实例名。用于观测记录、会话归属与日志 |
| `role` | 是 | `orchestrator` / `guardian` / `executor` |
| `persona` | 否 | 陈述这个部署是谁的那段文本，供其提示使用 |

**`role` 缺失时装载失败。** 不存在默认角色。

**`persona` 会到达提示。** 它是 `system-prompt` 组件最先装配的那一节；一个不写它的部署
就没有这一节，而组件自己的 `personaPrefix` 字段（若配置了）与它并列放置。

`name` 在一个部署内应当唯一；装载器不强制，但同一个 `name` 的两个实例写同一个观测
目录会产生互不兼容的分段。

## `components`

每一项是一个组件行。字段：

| 字段 | 必需 | 含义 |
|:--|:--|:--|
| `id` | 是 | 实例内唯一。同 `id` 的第二行覆盖第一行 |
| `name` | 是 | 要解析的组件，按提供它的模块所陈述的方式书写 |
| `version` | 否 | 模块必须报告的版本；不匹配是构造失败 |
| `commit` | 否 | 直接锁定一个提交；开发期使用 |
| `tag` | 否 | 要求一个发布 tag：commit 的可读名字 |
| `inject` | 否 | 该组件依赖的组件 id |
| `config` | 否 | 传给该组件的配置，形状由组件自己定义 |

**`version`、`tag`、`commit` 至少写一个。** 只写其中任意一个都是合法的一行；写多个时以最强的
为准——`commit` 优先于 `tag`，`tag` 优先于 `version`——并在装载时记录一条警告，写明覆盖了哪一个。
三者是同一个断言的三种强度：版本是模块自己的声明，tag 把这个声明绑到某个 commit，而 commit 就是内容本身。

**默认写 `tag`。** 它读起来是个名字，解析到一个 commit，因此既有 commit 的准确又不必让人记住一串
哈希；只写版本说明想要哪次发布却没说内容，只写 commit 说明了内容却没说是哪次发布。

**`name` 是被解析的，不是被推导的。** 组件的名字描述它做什么；提供它的模块陈述自己
提供哪些组件，解析时核对这个名字出现在那份陈述里。`eutopia-sandbox` 来自
`(eutopia confinement)`，所以一条从其一推另一的规则对这样一个有文档的例子就是错的。
解析规则见[装配](assembly.zh.md)。

**`version` 与模块核对，不只是被记录。** 一个模块报告它自己是哪个版本；一行命名了不同的
版本是一次构造失败。另一种做法——写了却从不被读取的字段——会让文档陈述一件没有人核实的事。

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
不是绕过解析器的入口。见[分发](../explanation/distribution.zh.md)。
