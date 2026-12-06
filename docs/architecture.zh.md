# 体系结构

[English](architecture.md) | 中文

Eutopia 由哪些部分组成，每一部分负责什么，以及什么可以跨越它们之间的边界。

## 范围

本文固定到「组件与边界」这一层：有哪些组件、它们的职责、它们之间的依赖方向，
以及跨越边界时必须遵守的规则。它不陈述任何组件内部的契约——那是各组件自己的
文档；也不陈述每个版本包含哪些组件——那在[计划](../PLAN.zh.md)里。

## Eutopia 是什么

Eutopia 是一个智能体 harness：它接收任务，驱动一个语言模型，执行工具，维护会话，
并在运行中观察自己。

它由一组组件构成，每个组件是一个独立的可发布单元，通过 `eutopia-cordis` 提供的
组合语义装配。组合语义不在本文重复：上下文是什么、效应如何撤销、依赖如何解析、
组件如何激活与卸载，全部由该组件的契约定义。

## 分层

Eutopia 分四层。每一层是一个分发单元：一层可以增加组件，而上层不变。

| 层 | 包含 | 对应 |
|:--|:--|:--|
| L1 内核 | `eutopia-cordis` | 其他每一层据以装配的组合语义 |
| L2 Harness | 协议、智能体、工具、会话、模型、执行 | 一个能跑一个任务的 harness |
| L3 扩展 | 改进、联邦、记忆、审批、策略 | 在运行中的 harness 之上增加的能力 |
| L4 外壳 | 命令行、ACP 应用、SDK 应用、Web、桌面 | 用户启动的那个进程 |

**依赖方向向下，永不反向**：L4 用 L3，L3 用 L2，L2 用 L1。L2 的组件从不引用 L3 的组件；
若它需要，就声明一个依赖，由实例文档决定那个依赖是否存在。

```mermaid
flowchart TD
    subgraph l4["L4 外壳"]
        CLI["命令行"]
        ACPAPP["ACP 应用"]
        SDKAPP["SDK 应用"]
        WEB["Web / 桌面"]
    end

    subgraph l3["L3 扩展"]
        IMP["改进：rsi、norma"]
        FED["联邦：a2a、constellation"]
        POL["策略：approval、access"]
    end

    subgraph l2["L2 Harness"]
        PROTO["协议"]
        AGENT["智能体"]
        TOOLS["工具"]
        SESSION["会话"]
        MODEL["模型"]
        EXEC["执行"]
    end

    subgraph l1["L1 内核"]
        CORDIS["eutopia-cordis"]
    end

    subgraph out["进程之外"]
        JUDGE["判官进程"]
        OS["宿主内核"]
    end

    CLI --> PROTO
    ACPAPP --> PROTO
    SDKAPP --> PROTO
    WEB --> PROTO
    IMP --> AGENT
    IMP --> SESSION
    FED --> PROTO
    POL --> EXEC
    PROTO --> AGENT
    AGENT --> TOOLS
    AGENT --> SESSION
    AGENT --> MODEL
    TOOLS --> EXEC
    EXEC --> OS
    AGENT -.->|"仅上送观测"| JUDGE
```

## 边界

四条边界，各有一条跨越规则。

### 客户端 ↔ harness

**可以跨越**：协议消息。
**不可以跨越**：任何进程内的调用。

界面与客户端不在 harness 进程内。它们通过协议层通信；协议层是唯一对外暴露的接口。

### harness ↔ 宿主

**可以跨越**：一个按显式策略启动的进程。
**不可以跨越**：一个能触达沙箱之外的链接库。

**隔离活在操作系统里，永远不在语言里。** 一个禁止若干原语的 Scheme 谓词不是边界，
它是由它所约束的那个进程自己编写的过滤器。需要隔离时，harness 在宿主强制的策略下
启动一个进程——它不在自己的镜像里求值不可信代码。

### harness ↔ 判官

**可以跨越**：只上送的观测。
**不可以跨越**：任何形式的读取或写入。

判官是一个独立进程，拥有独立的源与独立的凭据范围。它不在 harness 的地址空间里，
不与它共享文件描述符，不出现在它的进程列表里。这是本项目承重的边界，见
[设计理由](design-rationale.zh.md)第一条。

### 组件 ↔ 组件

**可以跨越**：经上下文传递的声明依赖。
**不可以跨越**：直接引用另一个组件的模块。

一个组件只能看见它在上下文中声明过的东西，而它声明了什么，可以在装载之前被检查。

## 组件

### 内核与装配

| 组件 | 职责 |
|:--|:--|
| `eutopia-cordis` | 组合语义：上下文、效应、依赖、生命周期 |
| `eutopia-loader` | 把一份实例文档读成一组已装载的组件 |
| `eutopia-plugin-manager` | 运行期查询与替换组件 |
| `eutopia-hmr` | 在不重启实例的前提下重新装载已改动的组件 |
| `eutopia-config-editor` | 在运行中读写实例文档 |

**实例文档是程序。** 装载它等于求值它。因此不存在「配置校验失败」与「装载失败」
两种错误——只有构造失败一种，而它发生在任何组件启动之前。

### 智能体层

| 组件 | 职责 |
|:--|:--|
| `eutopia-agent` | 智能体注册表：把创建与恢复当作事务，以及谁拥有什么 |
| `eutopia-agent-loop` | 注册创建智能体的 factory，并驱动它：提示 → 模型 → 工具 → 再提示 |
| `eutopia-system-prompt` | 由有序小节、工具 schema 与变量组装出提示 |
| `eutopia-agent-instructions` | 在项目文件中找到工作约定，加入上下文 |

**一个实例可以有一个以上的智能体。** `eutopia-agent` 拥有它们共同的生命周期——把 `create`
与 `resume` 当作事务、发起者作用域、销毁时回收——但它不知道如何运行一个智能体。
`eutopia-agent-loop` 提供这一点：它注册一个 factory，而在没有注册 factory 时创建智能体是
一个错误，而不是得到一个空的智能体。

**贡献文本的组件贡献的是输入，不是组装。** `eutopia-agent-instructions` 不构造提示；它找到
约定并放进上下文，由组装器从那里读取。`eutopia-norma` 同理。

**主循环不决定何时停止。** 停止条件是模型不再请求工具，或者任务被取消。

### 模型层

| 组件 | 职责 |
|:--|:--|
| `eutopia-llm` | 模型抽象：一次对话、流式返回、用量统计 |

**提供者是 `config` 的一个值，不是组件。** 哪个提供者、哪个模型、哪个账号：组件读取它们并
作出适配。第三方在自己的仓库里写自己的提供者模块、依赖 `eutopia-llm`——那是一次分发，
不是组件，不新增任何一行。

**模型层不知道工具的存在。** 它接收一组消息，返回一段消息。工具调用的语义由智能体层
解释，不由模型层解释——这样换一个提供者不需要改工具。

### 会话层

| 组件 | 职责 |
|:--|:--|
| `eutopia-session` | 会话与消息的记录 |
| `eutopia-session-persistence` | 记录的持久化 |
| `eutopia-session-projection` | 从记录还原出当前状态 |
| `eutopia-compaction` | 上下文超限时的压缩 |
| `eutopia-token-meter` | 度量上下文的开销、判断是否必须压缩 |
| `eutopia-session-query` | 按内容与时间查询多个会话 |
| `eutopia-goal` | 跨多轮推进的目标，记录在会话里 |

**记录是追加的，状态是投影出来的。** 会话不保存「当前状态」，只保存发生过的事；
任何一个时刻的状态都由记录投影得到。这样压缩、恢复与回溯是同一个操作。

### 工具层

| 组件 | 职责 |
|:--|:--|
| `eutopia-tools` | 工具注册表与调用协议 |
| `eutopia-tool-terminal` | 执行终端命令 |
| `eutopia-tool-fs` | 读写文件 |
| `eutopia-tool-search` | 搜索文件内容 |
| `eutopia-tool-web` | 抓取与搜索网页 |
| `eutopia-skill` | 技能的加载与按需注入 |
| `eutopia-tool-ask-user` | 在任务进行中向用户提问 |
| `eutopia-tool-todo` | 在一个任务内追踪待办清单 |

**工具不实现能力，工具编排能力。** 一个终端工具不重新实现 `rg`；它启动 `rg`。

### 执行层

| 组件 | 职责 |
|:--|:--|
| `eutopia-subprocess` | 以程序与其参数启动，并拥有它的生命周期 |
| `eutopia-sandbox` | 建立一个进程运行于其下的约束 |
| `eutopia-sandbox-policy` | 解析这个会话、在这个工作区里被允许触达什么 |
| `eutopia-permission` | 在一个操作开始之前判定它是否被允许 |
| `eutopia-credentials` | 把一个凭证引用解析成一个值 |
| `eutopia-approval` | 在有后果的操作之前询问人 |
| `eutopia-jobs` | 后台工作：提交、查询、取消、收取结果 |

**权限判定发生在启动之前。** 一个被拒绝的操作不产生进程；它不是「启动之后才发现
不允许」。

**`subprocess` 启动一个程序；它不解释一条命令。** shell 语法、参数默认值、超时、协议分帧
与终端就绪，属于提出这个进程请求的那一方。

**策略在一处解析，在多处执行。** 文件工具、终端和程序化工具执行器各自以自己的方言执行文件
系统、网络与资源约束；三者读到的是同一个已解析的答案，因此它们不可能对「工作区之外」的
含义产生分歧。

**`subprocess` 与 `sandbox` 分开，是因为一个程序可以在不被约束的情况下启动。** 完全信任
模型的部署仍然要启动进程；不信任的部署需要那些约束。

### 改进层

| 组件 | 职责 |
|:--|:--|
| `eutopia-rsi` | 观察、阈值、请求、台账，以及判官可执行文件 |
| `eutopia-norma` | 工作原则的分层交付 |

**`eutopia-rsi` 交付两个可执行文件**：智能体侧组件与判官。它们同属一个仓库，因为它们
共享台账的数据形状；它们不共享地址空间，因为判官必须从提出改动的那个进程不可达。
判官的边界见[判官](judge.zh.md)。

**改进层不修改任何组件。** 它产生一份候选与一份证据，交给判官；改动通过一个提交和一个
channel pin 到达运行中的系统，从不由改进层写入它不拥有的工作树。

### 协议

| 组件 | 职责 |
|:--|:--|
| `eutopia-protocol-host` | 把外部标识映射到一个会话，以及控制该会话的六个操作 |
| `eutopia-protocol-acp` | ACP 表面：走 stdio，也走套接字 |
| `eutopia-protocol-a2a` | A2A 表面：供别的智能体调用的服务端，以及向外的桥 |

**每一个协议都是主机之上的一层薄适配器。** 主机持有持久的 `(protocol, externalId) → session`
映射与会话控制面；一个协议组件只把自己的线格式翻译成那些操作，不做别的。增加一个协议
就是增加一个适配器，永远不是增加第二种驱动会话的方式。

### 委托

| 组件 | 职责 |
|:--|:--|
| `eutopia-subagent` | 创建、控制并回收一个下级智能体；`provider` 选择子智能体如何被启动 |
| `eutopia-constellation` | 实例及其角色的登记表 |

**提供者是 `config` 的一个值，不是组件。** `spawn` 启动一个没有父上下文的孩子；`fork` 用父
已完成的轮次为它播种；`acp` 交给一个外部进程。三者实现同一个接口，并按一个名字登记。

**共享的任务状态属于 `eutopia-subagent`。** 一个任务的依赖与它的归属，记录在子智能体树被
记录的地方。

**下级智能体由卸载其父组件的效应级联回收**，不由父组件调用一个关闭方法。如果回收需要
一次显式调用，那么组合模型在进程边界上就不成立。

### 存储

| 组件 | 职责 |
|:--|:--|
| `eutopia-storage` | 具名存储域以及服务于它们的后端 |
| `eutopia-spill` | 把过大的值溢出上下文之外并保留一个句柄 |
| `eutopia-attachment` | 存储一个附件并能把它取回 |
| `eutopia-workspace` | 会话所绑定的具名工作区 |

### 能力

**这一层是必要的，不是可选的。** 它的组件是一个完整智能体所拥有的能力；省略它们的部署是
不完整的，而不是最小化的。

**真正可选的东西根本不在这里。** 生态所提供的扩展以插件的形式到来，由写它的人发布、由想要
它的人安装——从不随 harness 一同发布。一个把这些称作「可选层」的设计，等于在说程序化工具
执行器与一个社区集成是同一种东西；而它们分属两类：一类是 harness 必须拥有的，一类是 harness
必须能够接受的。

| 组件 | 职责 |
|:--|:--|
| `eutopia-ptc` | 程序化工具调用：从代码中调用工具 |
| `eutopia-workflow` | 任务可运行的多步工作流 |
| `eutopia-mcp` | MCP 客户端、服务端与资源 |
| `eutopia-command` | 会话可调用的具名命令 |
| `eutopia-telemetry` | 运行中实例的追踪与度量 |
| `eutopia-lsp` | 把一个语言服务器作为工具提供给模型 |
| `eutopia-schedule` | 在某个时刻而不是按请求开始的工作 |

**访问策略是一个组件，不是叠加在另一个 harness 规则之上的补丁。** 参考实现用插件调整了
已有的权限系统；Eutopia 定义它需要的策略，并只实现一次。

### 安全

| 组件 | 职责 |
|:--|:--|
| `eutopia-access` | 决定哪个对端可以调用哪个方法，以及以什么身份 |
| `eutopia-authorization` | 取得一个任何配置都提供不了的凭证，因为取得它需要与人的一次对话 |

**同一个问题的两个方向。** access 管辖谁能到达这个实例；一条 authorization 流程管辖这个
实例在别处以什么身份出现。两者都是信任边界，也都不是关于智能体可以做什么的策略——那属于
执行层的 permission 与 approval。

**这个仓库是设计上刻意留白的那一处。** 一个参考实现对对端隐藏方法，再在其门前加装一个插件
以按本地性和持有凭证来放行调用者；那个插件读取请求自称的来源，而它的一个版本曾经放行了
每一个发送回环 `Host` 头的远端调用者。这条边界是在这里设计的东西，不是在别人的门前打补丁
的东西。

**填进去什么尚未确定**：对端如何被识别、一项方法授权包含什么、一个远端客户端如何认证，
以及进站与出站两个方向共用一份策略还是各有一份。上面两个组件给出了边界的名字；它们的契约在
建造本仓库时书写，而那不早于 `0.3.0`。

## L4 —— 外壳

| 组件 | 职责 |
|:--|:--|
| `eutopia-cli` | 一个任务、一次运行、一份输出 |
| `eutopia-acp-app` | 一个 ACP 客户端启动的进程；它承载 `eutopia-protocol-acp` |
| `eutopia-web` | 服务端渲染加实时通道 |
| `eutopia-desktop` | 承载 Web 客户端的窗口 |

**外壳不含 harness 逻辑。** 它翻译、转发与呈现；一个需要 harness 内部状态的功能，说明
协议缺一项能力。

## 组件与仓库

一个组件就是组件表里的一行。一个仓库承载一个或多个一起改、一起发、一起废弃的组件。

| 计数 | 值 |
|:--|--:|
| 组件 | 56 |
| 仓库 | 14 |

**每一个仓库，以及它承载的组件。** 一个仓库为其中每个组件导出一个包，因此组件各自被安装、
各自有版本、各自被替换；仓库只是它的源码所在。

| 仓库 | 组件 |
|:--|:--|
| `eutopia` | loader、plugin-manager、hmr、config-editor、agent、agent-loop、system-prompt、agent-instructions、session、session-persistence、session-projection、session-query、goal、llm、norma、jobs |
| `eutopia-cordis` | cordis |
| `eutopia-tools` | tools、tool-terminal、tool-fs、tool-search、tool-web、tool-todo、tool-ask-user、skill |
| `eutopia-execution` | subprocess、sandbox、sandbox-policy、permission、credentials、approval |
| `eutopia-context` | compaction、token-meter |
| `eutopia-delegation` | subagent、constellation |
| `eutopia-storage` | storage、spill、attachment、workspace |
| `eutopia-protocol` | protocol-host、protocol-acp、protocol-a2a、acp-app |
| `eutopia-extensions` | ptc、workflow、mcp、lsp、schedule、command、telemetry |
| `eutopia-security` | access、authorization |
| `eutopia-rsi` | rsi |
| `eutopia-cli` | cli |
| `eutopia-web` | web |
| `eutopia-desktop` | desktop |

**核心仓库是做什么的。** `eutopia` 承载那些连接并驱动其余组件的组件：装配、把它们组合成
一个任务的循环、它们写入的会话记录、以及它们所调用的模型接口。它的文档在这一层陈述这些
组件的契约。其余每一个组件都是经由核心所定义的边界到达核心的一项能力，它自己的契约属于
交付它的那个仓库。

**一个组件就是一个包。** 同仓的两个包各有自己的版本和自己的源码提交，因此共用一个仓库
从不会让两个组件共用一次发布。

**只在某一个组件内部才有意义的选择，是该组件 `config` 的一个字段，不是组件。** 一个工具的
两种构建变体、一个组件所施加的策略、一个组件所读取的字段、一个已存在组件的工具面：只有当
它能被单独安装时，它才是一行。不能时，它就从表里消失，由拥有它的组件说明。

**一个仓库也不总是一个组件。** 一起改、一起发的组件共用一个仓库，因为改动其中一个就是
改动整组的发布：装载器与插件管理、热重载同仓；会话记录与它的持久化、投影、查询同仓；
一个存储域与向它清空的溢出策略同仓。

**判据是生命周期，不是主题。** 同一层的两个组件不会因为相邻而共用一个仓库，一个自带程序
的组件也不会因为体量小而与别人合并：`eutopia-norma` 交付一个可执行文件并按自己的节奏
废弃，因此与它旁边的 `eutopia-rsi` 分开。

## 组件身份

一个组件在实例文档中是一行：

```scheme
(component
  (id sandbox)
  (name eutopia-sandbox)
  (inject terminal subprocess)
  (version "0.1.0"))
```

| 字段 | 含义 |
|:--|:--|
| `id` | 稳定身份，在实例内唯一。另一行同 `id` 覆盖这一行 |
| `name` | 一个解析键，不是路径 |
| `inject` | 依赖的服务。激活等待它们；失去其一即失活 |
| `version` | 解析为 tag；开发期可写 commit |
| `config` | 组件自己的设置。只在某一个组件内部才有意义的选择，是这里的一个字段，永远不是自己的一行 |

**换掉一个组件，就是写一行同 `id` 的配置。** 它不是「安装一个东西」。

**组件不是包。** 它的源码来自哪里由解析器决定，对本节以上的任何内容无影响。
本项目支持的唯一获取方式见[分发](distribution.zh.md)。

## 角色

实例的角色是其策略文件中的一个字段，内核把它当数据读：

| 角色 | 观察 | 改进 | 上报给 |
|:--|:--|:--|:--|
| 编排者 | 是 | 是，先询问 | 用户 |
| 看护者 | 是 | 否 | 用户（当编排者不可达时） |
| 执行者 | 是，廉价地 | 否 | 编排者 |

**内核必须在缺少角色时拒绝启动。** 默认角色是一个穿着数据文件外衣的编译期分支。

## 一个任务的生命周期

```mermaid
sequenceDiagram
    participant C as 客户端
    participant P as 协议层
    participant A as 智能体层
    participant M as 模型层
    participant T as 工具层
    participant S as 会话层

    C->>P: 任务
    P->>A: 会话开始
    A->>S: 记录任务
    loop 直到不再请求工具
        A->>M: 消息集
        M-->>A: 回复（可能含工具调用）
        A->>S: 记录回复
        A->>T: 调用工具
        T-->>A: 结果
        A->>S: 记录结果
    end
    A->>S: 记录结论
    A-->>P: 最终答复
    P-->>C: 流式输出
```

每一步都先进会话记录，再进入下一步。记录不是事后的日志，而是推进的依据：从记录
投影出的状态就是智能体看到的上下文。
