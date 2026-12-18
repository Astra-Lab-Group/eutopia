# 协议

[English](protocol.md) | 中文

harness 对外的唯一接口：客户端如何连接、一次会话如何推进、哪些能力可被发现。

## 范围

本文固定到「对外接口面」这一层：传输、消息类别、会话生命周期、能力协商。它不规定
内部如何实现这些消息；也不涉及客户端如何呈现。

认证与授权是部署关切，不是协议。
传输是一份库，不是一个进程：harness 在 stdio 或 socket 上监听，两种方式上是同样的行。

## 接口

```scheme
;; eutopia-protocol-host —— 映射，以及六个操作
(protocol-session (protocol 'acp) (external "…"))      ;; => 内部 session-id | #f
(protocol-ensure-session (protocol 'acp) (external "…") (options ...))
;; => (session id) | (created id)
(protocol-prompt (session id) (content ...))
(protocol-cancel (session id))
(protocol-close (session id))
(protocol-list (protocol 'acp))
(protocol-delete (session id))

;; 线上的一条消息：方法、id，以及一个带类型的载荷
(protocol-message (method "session/prompt") (id "7") (params ...))
```

**宿主对线格式没有意见。** 它把 `(协议, 外部 id)` 映射到一个内部会话，并在这个映射上提供
六个操作。适配器把它自己的协议翻译成这些操作，仅此而已。

**两个协议面，一份映射。** ACP 与 A2A 都触及同一个宿主，所以加第三个协议的成本是一个适配器，
而不是第二条驱动会话的路。

**映射比一个连接活得久。** 一个会话在它的客户端断开后仍然存在；这才让客户端可以续接而不是
重启。

## 传输

**JSON-RPC 2.0，一条消息一行。** UTF-8，以换行结束，走 stdio 或 socket。

| 项 | 值 |
|:--|:--|
| 传输 | 标准输入与标准输出，或一个流式 socket |
| 编码 | JSON-RPC 2.0，一行一条 |
| 方向 | 双向；服务端也可发起请求 |
| 标准错误 | 诊断信息，不属于协议 |

**传输是一份库，不是网关进程。** 客户端经网络 socket 抵达 harness 时，是 harness 自己
在那个 socket 上监听；线上的字节与 stdio 承载的是同样的行。两者之间没有单独的网关进程。

**进入宿主的四条路。** 一个 ACP 客户端、一个 A2A 客户端、一个平台适配器，各自被自己的
适配器翻译成宿主的操作；界面客户端（ui-server、TUI）直接说本协议，不需要适配器。

**每条连接只有一个写者。** 回复与通知写在同一路流上，按产生的顺序写出，于是逐行读取的客户端在
同一个地方、按顺序看到任务运行期间到达的更新，以及结束任务的结论。从两个线程写出的传输会把行拆开
交错，客户端读到的是哪一方都没发过的消息。

**连接在推送的同时照常服务。** 服务端不会为了推送而停止读取。更新在产生时就写出；方法在其工作
完成时得到回答，而这可能晚于若干条更新。于是发过一次提示的客户端不必再问，就会先收到更新、再收到
回复；而在第一次仍在运行时又发了第二次提示的客户端，会按次序得到它的回答。

## 会话

一次会话是一段对话的记录；一个任务只是里面的其中一轮。

| 阶段 | 客户端做什么 | 服务端做什么 |
|:--|:--|:--|
| 建立 | 发 `session/new` | 分配会话标识，返回可用能力，并附着该连接 |
| 推进 | 发 `session/prompt` | 流式返回消息与工具调用 |
| 取消 | 发 `session/cancel` | 停止当前轮，保留已有记录 |
| 关闭 | 发 `session/close` | 释放会话，记录保留在磁盘 |

**一个连接可以承载多个会话。** 会话之间不共享状态；一个会话的取消不影响另一个。

**会话标识在建立时分配，不复用。** 关闭后重新建立得到一个新标识，即使任务是同一个。

**会话记录的标识在记录内唯一，不是整个 harness 唯一。** fork 或 rewind 复制前面的条目时，
它们的标识原样不变。

## 消息类别

| 方向 | 方法 | 用途 |
|:--|:--|:--|
| 客户端 → 服务端 | `session/new` | 建立会话（并附着到它） |
| 客户端 → 服务端 | `session/attach` | 订阅一个已存在会话的流 |
| 客户端 → 服务端 | `session/prompt` | 提交一个任务或追加一条消息（带输入模式） |
| 客户端 → 服务端 | `session/cancel` | 取消当前轮 |
| 客户端 → 服务端 | `session/close` | 关闭会话 |
| 客户端 → 服务端 | `session/history` | 一个会话投影历史的一页 |
| 客户端 → 服务端 | `session/list` | 会话摘要 |
| 客户端 → 服务端 | `session/models` | 该部署提供的模型 |
| 客户端 → 服务端 | `session/select-model` | 为一个会话选择模型 |
| 客户端 → 服务端 | `session/fork` | 在一个已完成的轮处分叉 |
| 客户端 → 服务端 | `session/rewind` | 在一个已完成的轮处分叉，并以该分支为当前会话 |
| 客户端 → 服务端 | `config/describe` | 该部署的配置，作为界面可展示的设置 |
| 客户端 → 服务端 | `config/set` | 改一个组件的一个配置字段 |
| 服务端 → 客户端 | `session/update` | 流式推送：文本增量、工具调用、工具结果、结束 |
| 服务端 → 客户端 | `session/request` | 请求客户端决定一件事（批准、回答问题） |

**`session/update` 是单向的。** 服务端推送，客户端不回应。一条任务期间会收到多条，
以最后一条携带的结束标记为终止。

**`session/request` 是双向阻塞的。** 服务端发出后等待客户端答复；期间该会话不推进。
一个不答复的客户端会阻塞它自己的会话，不影响其他会话。

## 更新

**每条 `session/update` 是一个具名对象，不是位置数组**，并携带 `seq`——一个在会话内递增的
数字。客户端用 `seq` 排序、去重，以及确定 `attach` 的边界。

| 种类 | 字段 |
|:--|:--|
| `message` | `role`、`text`、`messageId`、`delta`、`seq` |
| `tool-call` | `id`、`name`、`arguments`、`seq` |
| `result` | `id`、`status`（ok、error、refused）、`content`、`seq` |
| `done` | `state`（concluded、failed、cancelled）、`seq` |

**消息是增量。** `delta: true` 标记一条消息的一段；同一条消息的各段共享 `messageId`，
这一轮最后一条更新携带终止的 `done`。

**没有 `question` 这种更新种类。** 服务端需要的决定是一条 `session/request`——它是往返，
从不是单向更新。

## 请求

**`session/request` 携带一个 `kind`（`approval` 或 `question`）和一个载荷对象。** 载荷是嵌套的
对象，不是被转义的字符串。

**批准点出操作、后果和选项。**

```scheme
(approval-request
  (operation 'run-command)
  (consequence "Delete 412 files under /workspace/project/build")
  (options '(allow-once allow-always refuse)))
```

**一个问题可以一次带多个问题，逐个回答。** 问题给出它的选项，并在最后一行给出用户自行输入的
答案；界面把「答不了」和「拒绝」按钮放在选项下方。

| 结果 | 谁的 | 含义 |
|:--|:--|:--|
| 没人回答 | 系统 | 超时或没有回答者——没有人行动；不是任何人的决定 |
| `cannot-answer` | 用户 | 「我判断不了」——问题该改（补上下文、拆小、给选项） |
| `refuse` | 用户 | 「不该问 / 不能这么推进」——模型停止发问 |

**`cannot-answer` 是问题上的标准选项。** 批准不需要它：没有批准就是拒绝（`eutopia-approval`
的规则）。

## 附着与历史

**`session/attach { session, cursor?, limit? }` 把一个连接订阅到一个会话的流**，并回答一页
它投影后的历史。

```
session/attach { session, cursor?, limit? }
  → { items, cursor, has_more, seq }
```

| 字段 | 含义 |
|:--|:--|
| `items` | 投影后的消息，每条带 `seq` 与 `kind` |
| `cursor` | 这一页最旧条目的起点；没有更早时为 `null` |
| `has_more` | 更早是否还有条目 |
| `seq` | 边界：这个连接之后收到的每条 `session/update` 的 `seq` 都更大 |

**`session/new` 也会附着。** 建立会话的同时订阅了打开它的那个连接。

**`cursor` 不透明，且绑定会话与顺序。** `limit` 默认 100、上限 500；`order` 是 `latest`
（先往旧，默认）或 `oldest`。

**`session/attach` 与 `session/history` 是分开的。** attach 的效应包含订阅；history 只读一页。
`session/history { session, cursor, limit?, order? }` 接受同样的形状、回答同样的页字段。

**陈旧的 cursor 回答 `reset`。** 当压缩或 rewind 改变了 cursor 所依据的历史时，回复携带
`reset: true`，客户端从头重载。

**用户看到的页从 `last_seen` 开始。** 界面保存 `last_seen`（用户上次读到哪），把对应的 cursor
传给 `attach`，于是可见的页止于那里，用户向下滚入未读的部分。`last_seen` 是界面的状态，
从不是协议字段。

**只取最近的一页。** 长会话是分页的：更早的条目由用户滚动时用 `session/history` 请求。
大载荷以既有的引用（spill、attachment）传递，从不内联。

## 会话列表

**`session/list` 返回摘要，每个会话一条。**

```
session/list { limit?, cursor? }  →  { items, cursor, has_more }
```

| 字段 | 来源 | 含义 |
|:--|:--|:--|
| `id` | 映射 | 会话标识 |
| `state` | 会话 | `blank`（还没有内容）、`running` 或 `idle`；被收起的为 `archived` |
| `lastActivity` | 记录 | 最近一条条目的时间 |
| `title` | 派生或设置 | 列表用的标题 |

**标题先是派生的，可被生成，用户设置后固定。** 默认取第一个任务的开头几个词；标题生成模型
可以替换它；用户设置的标题从此固定，不被替换。

**`needs-input` 不是协议状态。** 是否有挂着的请求，是界面从流里读到的事实；侧栏画的状态圆点
是界面的派生。

## 模型

**`session/models` 返回该部署提供的模型。** 列表中的模型携带自己的说明（provider、window、
reasoning efforts、label）；部署的文档命名它。

**`session/select-model { session, provider, model, reasoning? }` 设置一个会话的模型。**
`reasoning` 可选；省略时用部署的默认。

**默认模型是部署的**（它的 ipsitas 文档），界面经配置去更新它，而不是经一个协议调用。
会话级的选择对该会话覆盖它。

**provider 可以被要求给出模型列表。** 向 provider 列模型是一个可选能力，由适配器实现；
在文档里命名了模型的部署是权威，发现是一种帮助，从不是必需。

## 配置

**`config/describe` 回答该部署的配置，一个组件一条。** 每条给出一个组件 id，以及该组件正运行在
其下的配置。

```
config/describe  →  { components: [ { id, config } ] }
```

**`config/set { component, field, value }` 改一个组件的配置里的一个字段，并回答它的新值。**
写入是原子的、整份的：写下的是一份完整的文档；部署拒绝的值是被拒绝，而不是写了一半。

**字段指的是该组件配置里的一项**，从不是整份文档：设置界面编辑的是一个组件被配置成什么，
而不是实例文档的形状。

**秘密是被描述的，从不是被披露的。** 一个命名凭据的字段回答「凭据已设置」，而不是它的值。

**改动是写下，不是当场生效。** 谁来重载、何时重载是部署的事；协议说的是配置现在读出的是什么。

## 分叉与回退

**分叉把一份会话历史复制到一个新会话，并在那里继续。** 不重写任何条目：分叉是一份新记录，
源记录原样保留供审计。

```
session/fork   { session, at }          → { session: <new id> }
session/rewind { session, at, text }    → { session: <new id> }
```

**`at` 是被操作的那条用户输入的条目 id**（一条 `task` 条目）。新记录保留它之前的每一条；
rewind 随后追加新的用户输入（`text`），fork 不追加。

**只能对已完成的轮分叉或回退。** 生成中一半的分叉或回退被拒绝；回退刚发出的消息，意味着从
上一轮结束的地方重新开始。

**rewind 是一个分叉，其分支成为当前会话。** 界面保持同一个标签和同一个可见位置；只有标签
背后的会话标识改变。fork 是一个新会话，界面把它作为新标签打开。

**旧会话被收起，不被删除。** 它仍可读、可再被找到；列表默认隐藏它。两份记录都携带两者之间的
链接（`rewound-from`、`rewound-to`）。

## 能力协商

`session/new` 的响应携带服务端支持的能力集合：

| 能力 | 含义 |
|:--|:--|
| `streaming` | 支持流式文本增量 |
| `tool-calls` | 会发起工具调用并在流中报告 |
| `approval` | 会发出批准请求 |
| `questions` | 会向用户提问 |
| `cancel` | 支持取消 |

**客户端不需要声明自己的能力。** 一个不能呈现工具调用的客户端仍然会收到它们——
它应当忽略不认识的更新，而不是让会话失败。

**服务端不因客户端能力而改变行为。** 能力集合是告知，不是协商。

## 一次任务的推进

```mermaid
sequenceDiagram
    participant C as 客户端
    participant S as 服务端

    C->>S: session/new
    S-->>C: sessionId + 能力集合
    C->>S: session/prompt (task)
    loop 直到任务结束
        S-->>C: session/update (文本增量)
        S-->>C: session/update (工具调用)
        opt 需要用户决定
            S->>C: session/request (approval)
            C-->>S: 答复
        end
        S-->>C: session/update (工具结果)
    end
    S-->>C: session/update (结束)
    C->>S: session/close
```

**每一步都在服务端进入会话记录之后才推送。** 客户端看到的顺序与记录的顺序一致；
一个断开的客户端重新连接后看到的记录，与它断开前看到的内容是同一份。

## 错误

| 类别 | 何时 |
|:--|:--|
| 协议错误 | 消息不是合法 JSON-RPC，或方法不存在 |
| 会话错误 | 会话标识不存在，或已关闭 |
| 任务错误 | 一次任务因模型、工具或取消而失败 |
| 归属错误 | `session-not-owned`：另一个连接持有这一轮 |

**任务错误不是协议错误。** 一个失败的任务仍然是一次成功的协议交互：会话保持可用，
客户端可以继续追加消息。

**归属错误点出谁持有这一轮、从何时起。** 客户端对它分支，而不是解析一句话，并告诉它的用户
另一个窗口正持有这个会话。

## 版本

协议不带版本号。兼容性由方法集合保证：新增方法不破坏旧客户端；**已有方法的语义
改变则是一次不兼容变更**，需要一个新的方法名，而不是修改原方法的含义。
