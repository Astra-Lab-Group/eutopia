# 协议

[English](protocol.md) | 中文

harness 对外的唯一接口：客户端如何连接、一次会话如何推进、哪些能力可被发现。

## 范围

本文固定到「对外接口面」这一层：传输、消息类别、会话生命周期、能力协商。它不规定
内部如何实现这些消息；也不涉及客户端如何呈现。

认证与授权是部署关切，不是协议。
网关如何把 stdio 桥接到网络，属于网关组件。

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

**stdio 上的 JSON-RPC 2.0。** 一条消息一行 JSON，UTF-8，以换行结束。

| 项 | 值 |
|:--|:--|
| 传输 | 标准输入与标准输出 |
| 编码 | JSON-RPC 2.0，一行一条 |
| 方向 | 双向；服务端也可发起请求 |
| 标准错误 | 诊断信息，不属于协议 |

**不提供其他传输。** 需要网络访问时，由一个独立的网关把 stdio 桥接到网络——协议本身
不知道网络存在。

## 会话

一次会话是一个任务的生命周期。

| 阶段 | 客户端做什么 | 服务端做什么 |
|:--|:--|:--|
| 建立 | 发 `session/new` | 分配会话标识，返回可用能力 |
| 推进 | 发 `session/prompt` | 流式返回消息与工具调用 |
| 取消 | 发 `session/cancel` | 停止当前任务，保留已有记录 |
| 关闭 | 发 `session/close` | 释放会话，记录保留在磁盘 |

**一个连接可以承载多个会话。** 会话之间不共享状态；一个会话的取消不影响另一个。

**会话标识在建立时分配，不复用。** 关闭后重新建立得到一个新标识，即使任务是同一个。

## 消息类别

| 方向 | 方法 | 用途 |
|:--|:--|:--|
| 客户端 → 服务端 | `session/new` | 建立会话 |
| 客户端 → 服务端 | `session/prompt` | 提交一个任务或追加一条消息 |
| 客户端 → 服务端 | `session/cancel` | 取消当前任务 |
| 客户端 → 服务端 | `session/close` | 关闭会话 |
| 服务端 → 客户端 | `session/update` | 流式推送：文本增量、工具调用、工具结果 |
| 服务端 → 客户端 | `session/request` | 请求客户端决定一件事（批准、回答问题） |

**`session/update` 是单向的。** 服务端推送，客户端不回应。一条任务期间会收到多条，
以最后一条携带的结束标记为终止。

**`session/request` 是双向阻塞的。** 服务端发出后等待客户端答复；期间该会话不推进。
一个不答复的客户端会阻塞它自己的会话，不影响其他会话。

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

**任务错误不是协议错误。** 一个失败的任务仍然是一次成功的协议交互：会话保持可用，
客户端可以继续追加消息。

## 版本

协议不带版本号。兼容性由方法集合保证：新增方法不破坏旧客户端；**已有方法的语义
改变则是一次不兼容变更**，需要一个新的方法名，而不是修改原方法的含义。
