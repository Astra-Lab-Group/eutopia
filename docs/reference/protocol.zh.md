# 协议

[English](protocol.md) | 中文

harness 对外的唯一接口：客户端如何连接、一次会话如何推进、哪些能力可被发现。

## 范围

本文固定到「对外接口面」这一层：传输、消息类别、握手、会话生命周期。它不规定
内部如何实现这些消息；也不涉及客户端如何呈现。

认证与授权是部署关切，不是协议。
传输是一份库，不是一个进程：harness 在 stdio 或 socket 上监听，两种方式上是同样的文档。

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

;; 线上的一条消息：用方法命名的元素，id 是它的属性
(protocol-message (session-prompt (id "7") (session "s1") (text "…")))
```

**宿主对线格式没有意见。** 它把 `(协议, 外部 id)` 映射到一个内部会话，并在这个映射上提供
六个操作。适配器把它自己的协议翻译成这些操作，仅此而已。

**两个协议面，一份映射。** ACP 与 A2A 都触及同一个宿主，所以加第三个协议的成本是一个适配器，
而不是第二条驱动会话的路。

**映射比一个连接活得久。** 一个会话在它的客户端断开后仍然存在；这才让客户端可以续接而不是
重启。

## 传输

**一条消息是一份 XML 文档。** 它的元素就是本协议的方法名：`session-prompt`、`config-set`、
`session-update`。文档有唯一一个根元素，而一份完整的文档就是一条消息。

**词汇表只有一个命名空间**：`https://eutopia.harness/ui-protocol/v0.0.1`（在根元素上声明；
它是一个名字，不是一个要去取的地址）。

| 项 | 值 |
|:--|:--|
| 传输 | 标准流、Unix 流式套接字或 WebSocket |
| 编码 | XML，一条消息一份完整文档（Scheme 里是 SXML），UTF-8 |
| 方向 | 双向；服务端也可发起请求 |
| 标准错误 | 诊断信息，不属于协议 |

**线路是 UTF-8。** 文档原样携带文本——中文读者的一条消息、一个 emoji、一个带重音的字母——
而 XML 自己的元字符会被转义，而不是撑破文档。环境没有指名 locale 的进程也必须写 UTF-8：
Guile 在端口打开的那一刻从 locale 取编码，而处于 `ANSI_X3.4-1968` 的进程会把每个 U+007F
以上的字符在任何人读回之前变成 `?`。

**属性是信封，元素是内容。** 一条消息携带的唯一属性是 `id`——哪条回复回答哪条请求——
以及根上的命名空间声明。每个参数、每个结果字段都是子元素。本文写作 `message-id` 的字段，
元素就是 `message-id`：名字一律用 kebab-case。

**嵌套的值也是元素。** 对象是按它的键命名的子元素；列表是同一个名字重复出现的元素；
标量是它的文本。

```xml
<session-prompt id="7" xmlns="https://eutopia.harness/ui-protocol/v0.0.1">
  <session>s1</session>
  <text>read this</text>
</session-prompt>
```

**`id` 是唯一的属性**，也是把一条回复配到它的请求上的东西。一条回复带着请求的 `id` 和一个
`<result>`（或 `<error>`）子元素；它不重复方法名。

**一个 `id` 是 `<YYYYMMDD>_<16 hex>`**——请求发出那天（UTC）的日期、一个下划线、十六个十六进制
数字：`20261219_a3f19c2b7c4d8e9f`。它是协议定义的一种格式：日期让它在日志里可读，随机部分让它
唯一，而读到不合形状的 `id` 的对端会拒绝它，而不是猜。一个 `id` 在它所在的连接内唯一——
同一时刻在途的两个请求不会共用一个。日期用 UTC，因为机器的钟就是 UTC；要本地时间的读者在展示时
换算。

**一条消息是一份完整文档**，无论它是走标准输入还是走 WebSocket。走 WebSocket 时，一个 text
帧承载一份文档；帧边界是投递保证，而文档唯一的根在流上是同一个边界。不需要换行结束符，也不会发它。

**传输是一份库，不是网关进程。** 客户端经网络 socket 抵达 harness 时，是 harness 自己
在那个 socket 上监听；两者之间没有单独的网关进程。

**在标准输入上，harness 是管道的那一端。** 启动 harness 的部署通过它的标准流过本协议：
不用挑端口，也不出示凭据，因为只有启动这条管道的那个进程才能写它。

**进入宿主的四条路。** 一个 ACP 客户端、一个 A2A 客户端、一个平台适配器，各自被自己的
适配器翻译成宿主的操作；界面客户端（ui-server、TUI）直接说本协议，不需要适配器。

**本机 GUI 部署为每个标签页建立独立的 Unix 流式套接字连接。** harness 在私有运行目录中监听。
每条连接以 `hello` 开始，沿用标准流的 XML 分帧方式，并有独立的写入者身份。
单个 direct 客户端仍可使用标准流。跨连接的写入权由宿主管理。

GUI 套接字上的 `hello` 只协商协议，不认证账户。操作会话或设置之前，`access-login` 接收
`username` 和 `password`，返回一个**会话令牌**，或 `unauthenticated` 错误。`config-set`
检查账户是否有权修改指定组件的指定字段；返回 `permission-denied` 时不改动文档。

**登录回答的是令牌，后续连接凭令牌续期。** `access-resume` 接收 `token`，返回 `admitted`；
令牌已不再被 harness 认可时返回 `unauthenticated` 错误。认证结果仍然属于连接：未出示令牌的
连接会被要求登录，与从前一致。令牌的意义在于让刷新不成为登出——浏览器标签页刷新就是一条新
连接，没有令牌就只能重新要密码。

**令牌由谁保管是接口的事。** harness 签发它，并回答它意味着什么；浏览器如何跨刷新保留它
（用 cookie，以及该 cookie 的边界在哪里）属于 interface server，而非本文档。令牌是不透明的：
其文本既不指称账户，也不编码权限，它能放行什么，取决于 harness 签发时记录的那个决定。

**请求结算后，所有原接收方都撤下该请求。** `session-request-settled` 携带 `session` 和
`request-id`（该接收方最初收到的线路标识）。它是通知，不是决策，也不进入历史记录。
只有接收方可以回答，且只有第一个有效回答生效。

**每条连接只有一个写者。** 回复与通知写在同一路流上，按产生的顺序写出，于是逐份读取的文档在
同一个地方、按顺序看到任务运行期间到达的更新，以及结束任务的结论。从两个线程写出的传输会把文档拆开
交错，客户端读到的是哪一方都没发过的消息。

**连接在推送的同时照常服务。** 服务端不会为了推送而停止读取。更新在产生时就写出；方法在其工作
完成时得到回答，而这可能晚于若干条更新。于是发过一次提示的客户端不必再问，就会先收到更新、再收到
回复；而在第一次仍在运行时又发了第二次提示的客户端，会按次序得到它的回答。

## 会话

一次会话是一段对话的记录；一个任务只是里面的其中一轮。

| 阶段 | 客户端做什么 | 服务端做什么 |
|:--|:--|:--|
| 建立 | 发 `session-new` | 分配会话标识，并附着该连接 |
| 推进 | 发 `session-prompt` | 流式返回消息与工具调用 |
| 取消 | 发 `session-cancel` | 停止当前轮，保留已有记录 |
| 关闭 | 发 `session-close` | 释放会话，记录保留在磁盘 |

**一个连接可以承载多个会话。** 会话之间不共享状态；一个会话的取消不影响另一个。

**关闭就是把会话收起：被关闭的会话就是被归档的那个。** `session-close` 把记录留在磁盘上，
并在列表里把会话标成 `archived`——这个状态读的是会话的映射行，不是「记录还读得出来」：
记录还在磁盘上就还读得出来，而会话不会因为可读就变回未归档。

**会话标识在建立时分配，不复用。** 关闭后重新建立得到一个新标识，即使任务是同一个。

**会话记录的标识在记录内唯一，不是整个 harness 唯一。** fork 或 rewind 复制前面的条目时，
它们的标识原样不变。

## 消息类别

| 方向 | 方法 | 用途 |
|:--|:--|:--|
| 客户端 → 服务端 | `hello` | 开启一条连接：说版本、种类与能力；可重复以重新协商 |
| 客户端 → 服务端 | `access-login` | 在本连接上认证账户；回答会话令牌 |
| 客户端 → 服务端 | `access-resume` | 凭仍有效的令牌在本连接上续期认证 |
| 服务端 → 客户端 | `capability-refresh` | 服务端的能力变了；以 `hello` 作答 |
| 客户端 → 服务端 | `session-new` | 建立会话（并附着到它） |
| 客户端 → 服务端 | `session-attach` | 订阅一个已存在会话的流 |
| 客户端 → 服务端 | `session-prompt` | 提交一个任务或追加一条消息（带输入模式） |
| 客户端 → 服务端 | `session-cancel` | 取消当前轮 |
| 客户端 → 服务端 | `session-close` | 关闭会话 |
| 客户端 → 服务端 | `session-history` | 一个会话投影历史的一页 |
| 客户端 → 服务端 | `session-trajectory` | 记录自己条目的一页——台账，不是投影 |
| 客户端 → 服务端 | `session-list` | 会话摘要 |
| 客户端 → 服务端 | `project-list` | 该部署持有的项目 |
| 客户端 → 服务端 | `project-create` | 创建一个项目 |
| 客户端 → 服务端 | `project-move` | 把一个会话放进项目，或放进「无」 |
| 客户端 → 服务端 | `session-models` | 该部署提供的模型 |
| 客户端 → 服务端 | `skills-catalogue` | 该部署提供的技能 |
| 客户端 → 服务端 | `mcp-servers` | 该部署声明的 MCP 服务器 |
| 客户端 → 服务端 | `schedule-list` | 该部署声明的定时任务 |
| 客户端 → 服务端 | `approval-preset` | 该部署运行的审批预设 |
| 客户端 → 服务端 | `session-select-model` | 为一个会话选择模型 |
| 客户端 → 服务端 | `session-pressure` | 该会话的下一次请求会携带多少，以及它对照的窗口 |
| 客户端 → 服务端 | `session-usage` | 该会话的调用花了多少，按提供者数出的算 |
| 客户端 → 服务端 | `session-queue` | 该会话的收件箱里什么在等待 |
| 客户端 → 服务端 | `session-jobs` | 该会话拥有的后台任务 |
| 客户端 → 服务端 | `session-fork` | 在一个已完成的轮处分叉 |
| 客户端 → 服务端 | `session-rewind` | 在一个已完成的轮处分叉，并以该分支为当前会话；`text` 可选 |
| 客户端 → 服务端 | `attachment-open` | 开始一次上传：媒体类型与总大小；回答 upload-id 与片大小 |
| 客户端 → 服务端 | `attachment-chunk` | 一个上传的一片（index、base64 数据）；可重发、乱序、并发 |
| 客户端 → 服务端 | `attachment-commit` | 结束一次上传：准入在这里跑，并回答一个引用（[附件](#附件)） |
| 客户端 → 服务端 | `attachment-status` | 一个上传的哪些分片已收到（续传） |
| 客户端 → 服务端 | `attachment-abort` | 丢掉一次废弃的上传 |
| 客户端 → 服务端 | `attachment-get` | 读一个引用的字节，可选一段偏移与长度（范围读） |
| 客户端 → 服务端 | `config-describe` | 该部署的配置，作为界面可展示的设置 —— [配置](configuration.zh.md) |
| 客户端 → 服务端 | `config-set` | 改一个组件的一个配置字段 —— [配置](configuration.zh.md) |
| 服务端 → 客户端 | `session-update` | 流式推送：文本增量、工具调用、工具结果、结束 |
| 服务端 → 客户端 | `session-request` | 请求客户端决定一件事（批准、回答问题） |

**两个 `config-*` 元素走本线路，它们的语义属于[配置](configuration.zh.md)。** 它们出现在
这里，是因为一份消息类别表列出了一条连接能承载的每个方法；配置改动意味着什么的规则，在
那份文档里。

**`session-update` 是单向的。** 服务端推送，客户端不回应。一条任务期间会收到多条，
以最后一条携带的结束标记为终止。

**`session-request` 是双向阻塞的。** 服务端发出后等待客户端答复；期间该会话不推进。
一个不答复的客户端会阻塞它自己的会话，不影响其他会话。

## 更新

**每条 `session-update` 是一个具名对象，不是位置数组**，并携带 `seq`——一个在会话内递增的
数字。客户端用 `seq` 排序、去重，以及确定 `attach` 的边界。

| 种类 | 字段 |
|:--|:--|
| `message` | `role`、`text`、`message-id`、`delta`、`seq` |
| `tool-call` | `id`、`name`、`arguments`、`seq` |
| `result` | `id`、`status`（ok、error、refused）、`content`、`seq` |
| `todo` | `items`、`seq` |
| `done` | `state`（concluded、failed、cancelled）、`seq` |

**消息是增量。** `delta: true` 标记一条消息的一段；同一条消息的各段共享 `message-id`，
这一轮最后一条更新携带终止的 `done`。

**`todo` 更新携带整份清单，而不是对它的改动。** 记录保留快照、后写者胜，所以没有可发的
增、删、重排。一项就是模型写下的东西：写了 `status` 的项连它一起显示，没写的不显示状态，
**界面不自行补一个状态**。

**没有 `question` 这种更新种类。** 服务端需要的决定是一条 `session-request`——它是往返，
从不是单向更新。

## 请求

**`session-request` 携带一个 `kind`（`approval` 或 `question`）和一个载荷对象。** 载荷是嵌套的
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

**`session-attach { session, cursor?, limit? }` 把一个连接订阅到一个会话的流**，并回答一页
它投影后的历史。

```
session-attach { session, cursor?, limit? }
  → { items, cursor, has_more, seq }
```

| 字段 | 含义 |
|:--|:--|
| `items` | 投影后的消息，每条带 `seq` 与 `kind` |
| `cursor` | 这一页最旧条目的起点；没有更早时为 `null` |
| `has_more` | 更早是否还有条目 |
| `seq` | 边界：这个连接之后收到的每条 `session-update` 的 `seq` 都更大 |

**`session-new` 也会附着。** 建立会话的同时订阅了打开它的那个连接。

**`cursor` 不透明，且绑定会话与顺序。** `limit` 默认 100、上限 500；`order` 是 `latest`
（先往旧，默认）或 `oldest`。

**`session-attach` 与 `session-history` 是分开的。** attach 的效应包含订阅；history 只读一页。
`session-history { session, cursor, limit?, order? }` 接受同样的形状、回答同样的页字段。

**陈旧的 cursor 回答 `reset`。** 当压缩或 rewind 改变了 cursor 所依据的历史时，回复携带
`reset: true`，客户端从头重载。

**用户看到的页从 `last_seen` 开始。** 界面保存 `last_seen`（用户上次读到哪），把对应的 cursor
传给 `attach`，于是可见的页止于那里，用户向下滚入未读的部分。`last_seen` 是界面的状态，
从不是协议字段。

**只取最近的一页。** 长会话是分页的：更早的条目由用户滚动时用 `session-history` 请求。
大载荷以既有的引用（spill、attachment）传递，从不内联。

## 轨迹

**`session-trajectory { session, cursor?, limit?, order? }` 回答记录自己的条目——台账，不是投影。**
`session-history` 回答对话显示什么（投影后的消息：message / tool-call / result / done，已应用压缩）。
轨迹回答记录持有什么：该会话写下的每一个条目，按写入顺序，带着记录携带的字段。

```
session-trajectory { session, cursor?, limit?, order? }
  → { items: [ { id, time, kind, producer, content? } ], cursor, has_more }
```

| 字段 | 含义 |
|:--|:--|
| `id` | 条目的标识，与记录保存的一致 |
| `time` | 条目写入的时间（epoch 秒） |
| `kind` | 条目的种类：`task`、`input`、`reply`、`tool-call`、`tool-result`、`usage`、`todo`、`compact`、`conclusion`、`plugin:…` |
| `producer` | 谁写的：`user`、`model`、`tool`、`provider`、`system` |
| `content` | 条目自己的内容，与记录保存的一致 |

**轨迹是记录，投影是它的一种视图。** 压缩替换的是表面，不是历史：一个 `compact` 条目让更早的
条目不再进入投影，而它们仍留在轨迹里（session.md §压缩）。想显示被压缩掉的东西、或审计会话做了
什么的界面，读轨迹——因为投影已经把它丢掉了。

**顺序是记录的顺序，默认最旧在前。** `order` 是 `latest`（最新的一页，默认）或 `oldest`；
`cursor` 不透明、绑定会话与顺序，`limit` 默认 100、上限 500。过期的 cursor 回答 `reset: true`。

**每个条目都回答，包括投影略过的那些。** `usage` 条目、`todo` 快照、`plugin:` 条目都是记录自己
的事实；轨迹就是它们被读回的地方。只显示某些种类的界面，自己过滤它拿到的东西。

**轨迹不是一条流。** 它像 `session-history` 一样按需读取；仍在运行的会话回答记录目前持有的东西。

## 会话列表

**`session-list` 返回摘要，每个会话一条。**

```
session-list { limit?, cursor? }  →  { items, cursor, has_more }
```

| 字段 | 来源 | 含义 |
|:--|:--|:--|
| `id` | 映射 | 会话标识 |
| `state` | 会话 | `blank`（还没有内容）、`running` 或 `idle`；被收起的为 `archived` |
| `lastActivity` | 记录 | 最近一条条目的时间 |
| `title` | 派生或设置 | 列表用的标题 |
| `project` | 归属关系 | 该会话所属的项目；不属于任何项目时缺席 |
| `model` | 该会话的选择 | 该会话正在用的模型：`{ provider, model, reasoning? }`；该会话没有作选择、部署默认生效时缺席 |

**列表里的模型是该会话生效的那个，不是部署的。** 会话级的选择对该会话覆盖部署默认（见「模型」），
列表把它带出来，界面因此能显示一个会话在用哪个模型而不必猜；没有作过选择的会话不带这一项，
界面回落到部署默认，而不是声称一个没有任何东西命名的模型。

**标题先是派生的，可被生成，用户设置后固定。** 默认取第一个任务的开头几个词；标题生成模型
可以替换它；用户设置的标题从此固定，不被替换。

**`needs-input` 不是协议状态。** 是否有挂着的请求，是界面从流里读到的事实；侧栏画的状态圆点
是界面的派生。

## 项目

**项目是一个独立实体，会话靠一种关系归属于它，而不是靠一个名字字段。** 另一种做法——会话记录上
加 `project` 字段——会让归属变成「打开它的人当时写了什么」，装不下那个字符串以外的任何东西，
而且项目被归档后会话没有可解析的东西。项目有自己的标识，会话用那个标识说出自己所属的项目。

```
project-list                          → { items: [ { id, name, description? } ] }
project-create { name, description? }  → { id, name, description? }
project-move  { session, project? }   → ok
```

| 方法 | 含义 |
|:--|:--|
| `project-list` | 该部署持有的项目，按创建顺序 |
| `project-create` | 创建一个项目并回答它。名字已被占用是拒绝，不是覆盖 |
| `project-move` | 把一个会话放进项目；不带 `project` 就是不属于任何项目 |

一个项目行是 `{ id, name, description? }`——一个标识、一个给人读的名字、以及一句可选的说明（这个
归属是为了什么）。**项目不是工作目录**：会话的工作在哪发生是会话自己的事（isolation.md），把路径
折进项目会把两个概念塞进一个字段。

**一个会话至多属于一个项目，默认不属于任何项目。** 「不属于」是一个真实的归属——会话在列表里，
只是没被分组——而不是一个要界面去猜的缺值。`session-new` 可以带 `project`，用来打开一个已经属于
某项目的会话；不带它打开的会话在有什么东西移动它之前不属于任何项目。

**移动是调用方的动作，不是会话的。** 界面通过点名会话以及它该属于哪个项目来移动它；会话记录本身
没有任何改动，因为归属不在记录里。项目被归档后，会话仍然解析到那个项目：归档项目是关于项目的事实，
不是把关系抹掉。

**点名一个不存在的项目会被拒绝。** 指向空的关系是调用方犯的错，接受它会让一个会话待在一个列不出来
的分组里。

## 模型

**`session-models` 返回该部署提供的模型。** 列表中的模型携带自己的说明（provider、window、
reasoning efforts、label）；部署的文档命名它。

**`session-select-model { session, provider, model, reasoning? }` 设置一个会话的模型。**
`reasoning` 可选；省略时用部署的默认。这个选择属于该会话自己：它随会话的映射一起记下，作用于
该会话之后的轮次，并且就是该会话的 `session-list` 条目里的 `model`。

**默认模型是部署的**（它的 ipsitas 文档），界面经配置去更新它，而不是经一个协议调用。
会话级的选择对该会话覆盖它。

**provider 可以被要求给出模型列表。** 向 provider 列模型是一个可选能力，由适配器实现；
在文档里命名了模型的部署是权威，发现是一种帮助，从不是必需。

## 技能

**`skills-catalogue` 返回该部署提供的技能。** 列表中的技能携带它的名字与摘要——模型在决定
是否加载它之前读到的东西（[技能](https://github.com/Astra-Lab-Group/eutopia-tools/blob/master/docs/reference/skills.zh.md)）。
正文不在目录里：正文是加载后的技能要花上下文去读的，而目录是界面列出的东西。

```
skills-catalogue
  → { items: [ { name, summary } ] }
```

| 字段 | 含义 |
|:--|:--|
| `items` | 该部署的提供者提供的技能，每个技能一条 |
| `name` | 模型怎么向它要 |
| `summary` | 模型在决定前读到的 |

**目录是部署的，不是某个会话的。** 有哪些技能是部署的事实，所以这个方法不带会话，每个会话得到
的回答相同。没有注册任何提供者的部署回答空列表而不是报错：没有技能是一个事实，不是故障。

**一个名字只出现一次。** 解析会合并提供者，重复的名字是错误而不是后者胜（skills.md §技能是一个
名字与一段正文），所以界面列出的目录，就是模型解析时面对的目录。

## MCP 服务器

**`mcp-servers` 返回该部署声明的 MCP 服务器。** 列表中的服务器携带它工具命名空间所用的名字、
传输方式、它在哪、以及它提供什么（[mcp](https://github.com/Astra-Lab-Group/eutopia-extensions/blob/master/docs/reference/mcp.zh.md)）。

```
mcp-servers
  → { items: [ { name, transport, url?, tools?, resources?, connected } ] }
```

| 字段 | 含义 |
|:--|:--|
| `name` | 服务器的名字——它的工具注册在其下的命名空间 |
| `transport` | 怎么连到它：`stdio` 或 `http` |
| `url` | 传输方式指明了位置时它在哪 |
| `tools` | 它提供的工具，用它自己的名字 |
| `resources` | 它提供的资源 URI |
| `connected` | 它此刻是否已注册到 registry 上 |

**「声明了」和「已连上」是两个不同的事实。** 部署点名了却还没 connect 的服务器，是这个部署还
没够到的服务器，不是它没有的服务器；展示名册的界面说清哪是哪个，而不是把它们并成一件事。这个
方法回答部署声明了什么，并用 `connected` 说其中哪些是活的。

**名册是部署的，不是某个会话的。** 有哪些服务器是部署的事实，所以这个方法不带会话。一个服务器
都没点名的部署回答空列表而不是报错，这里没有任何东西替它编一份。

## 定时任务

**`schedule-list` 返回该部署声明的定时任务。** 列表中的定时任务携带它何时到期，以及它启动的
工作——按那件工作被赋予的名字（[schedule](https://github.com/Astra-Lab-Group/eutopia-extensions/blob/master/docs/reference/schedule.zh.md)）。

```
schedule-list
  → { items: [ { kind, when, work } ] }
```

| 字段 | 含义 |
|:--|:--|
| `kind` | 何时到期：`at`（某个时刻）、`after`（距它上次运行过去的间隔）、`when`（另一件事完成） |
| `when` | 该 kind 指名的时刻、间隔或事件 |
| `work` | 它启动的工作的名字——定时任务就是按这个名字认识那件工作的 |

**定时任务知道何时，不知道什么。** 它携带工作的名字而不携带过程：定时任务不执行那件工作，也不
持有执行它的任何权限（schedule.md §定时任务启动工作，它不执行工作）。因此名册显示的是部署声明了
什么，而不是已经运行了什么。

**名册是部署的，不是某个会话的。** 定时任务是组合里的一个值，无论有没有会话开着它都存在，所以
这个方法不带会话。一个定时任务都没声明的部署回答空列表而不是报错，这里没有任何东西替它编一份。

**不是定时任务的东西不会被带上。** 部署的配置里存的某一条不是 schedule 值时，会被略过，而不是
显示成一行带窟窿的条目。

## 上下文压力

**`session-pressure { session }` 回答该会话的下一次请求会携带多少，以及模型能接受多少。**

```
session-pressure { session }
  → { surface-tokens, window, fraction, next-request-estimate }
```

| 字段 | 含义 |
|:--|:--|
| `surface-tokens` | 该会话被投影的表面大小，以 token 计 |
| `window` | 这次读数所对照的模型上下文窗口 |
| `fraction` | `surface-tokens ÷ window`，每次读取都重算 |
| `next-request-estimate` | 下一次请求估计携带的量，由已上报的用量校正 |

**读数是算出来的，从不存储。** 它是记录与窗口的函数：同一个会话、同一个窗口，问多少次都
给同一组数字。任何地方保存的比值都会在两侧之一变化的瞬间过期，所以一个也不保存。

**读数总要对一个窗口取，没有窗口就没有读数。** 没有声明窗口、或窗口不是正整数的部署，
回答的是「没有读数」，而不是对着一个并不存在的上限量出来的分数。

**读数说的是数字，不是紧迫程度。** 0.71 是否该压缩是策略问题，而策略是部署的：读数陈述
现状，对「该做什么」一言不发。

**界面只显示它拿到的读数，不自行编造。** 回答「没有读数」的部署，界面就不显示上下文数字——
一个没有来源的百分比是对部署的断言，而没有人做过这个断言。这个读数只关于窗口本身：会话携带的
量对照模型接受的量。输出速度与审批模式**不属于**它——每一项都需要各自的来源，在来源出现之前
不显示。会话已经花了多少是另一个问题，有另一个回答，它有自己的方法，见下。

## 用量

**`session-usage { session }` 回答该会话的调用花了多少、按提供者数出的算，以及它跑得多快。**

```
session-usage { session }
  → { prompt, completion, cache-read?, compactions, output-speed? }
```

| 字段 | 含义 |
|:--|:--|
| `prompt` | 记录里每一次调用的提示 token 之和 |
| `completion` | 记录里每一次调用的补全 token 之和 |
| `cache-read` | 提供者从它们的提示缓存里供给的提示 token，当其中有人报告过时 |
| `compactions` | 该记录被压缩过多少次 |
| `output-speed` | 输出 token 每秒，对记录里持有的各次调用取平均 |

**总数是对记录里 `usage` 条目的求和**（session.md §记录条目）：每次调用贡献了它的提供者数出的
量，回答就是这些贡献相加。记录是唯一的来源——这里没有估计，也没有从对话长度推断出来的东西。

**`compactions` 数的是记录里的 `compact` 条目。** 一次压缩被记为一个条目（session.md §记录条目），
所以数它们就是数记录说发生了什么——不是表面自己保管的计数器，也不是某个组件报出来的数字。

**`output-speed` 从记录自己的时间戳量出来。** 每个条目都带时间（session.md §记录条目），每个
`usage` 条目都带它那次调用产出的 token，于是一次调用的速率就是该次调用的输出 token 除以它的条目
所跨的时间。回答是记录持有的各次调用的均值，取整到整数 token 每秒：一次调用是一个样本，而没有
完成过调用的会话回答的是「没有」，而不是一个看起来像测量结果的零。

**`cache-read` 只在有提供者报告过时才有。** 提供者从不提提示缓存的部署，回答的是 `prompt` 与
`completion`、以及完全没有 `cache-read`，而不是一个零：零会声称提供者数出了零个缓存 token，
而这是与「提供者没数」不同的事实。想要命中率的表面把它拿到的两个数相除，只拿到一个时什么都不显示。

**没有调用的会话回答零。** 空记录没有可求和的 `usage` 条目，而零是「什么都没有」的诚实总数——
这与缺失的 `cache-read` 不同，后者说的是提供者保持了沉默。从未被压缩过的记录 `compactions` 是零；
没有完成过调用的记录 `output-speed` 缺席，理由与 `cache-read` 缺席相同：没有可量的东西，而不是
量出了「没有」。

## 队列

**`session-queue { session }` 回答该会话的收件箱里什么在等待。**

```
session-queue { session }
  → { items: [ { mode, text } ] }
```

| 字段 | 含义 |
|:--|:--|
| `items` | 等待中的消息，最旧在前，每条带着它提交时的模式 |

**队列是循环的状态，按当前所是读取。** 一条消息在循环取走它的那一刻就离开收件箱，所以
回答的是此刻在等什么——不是曾经提交过什么。显示计数的表面显示的是这份列表的长度，而什么
也没装的收件箱回答空列表，不是 null。

**模式随文本一起 travels。** 等待的模式是 `queue` 与 `steer` 两种；`interrupt` 永不进入
收件箱，因为它停止轮而不是加入等待。线上的模式是这两个之一，读到一条项的调用者学到的不只是
什么在等，还有它被取走时会发生什么。

**队列按会话归属，没有运行的会话回答空。** 收件箱属于该会话开的那一轮运行；从未跑过一轮的
会话没有可读的收件箱，回答是空列表而不是错误——没有东西在等，因为没有东西被提交过。

**队列不是记录。** 收件箱里的消息还没有到达模型、也还没有被写下来（input-modes.md §表面显示
什么）；它只在循环取走它时才以 `input` 条目出现在记录里。因此读队列说的是记录说不了的事：
接下来要发生什么。

## 任务

**`session-jobs { session }` 回答该会话拥有的后台任务。**

```
session-jobs { session }
  → { items: [ { id, label, state, outcome? } ] }
```

| 字段 | 含义 |
|:--|:--|
| `items` | 该会话拥有的任务，新的在前 |
| `id` | 任务的标识，与 `jobs-submit` 返回的一致 |
| `label` | 人读的标签；它命名工作，不命名调用者 |
| `state` | `running` 或 `finished` |
| `outcome` | 完成后：`returned`、`raised` 或 `cancelled`；运行中缺席 |

**这些任务是任务组件的任务，按现状读**（jobs.md §列举）。会话拥有它们——归属者是注册表上的
标签，不是记录里的条目（jobs.md §列举）——所以这不是记录的投影，也不出现在
`session-history` 里。从未启动过任务的会话回答空列表而不是空值：没有东西在跑，因为没有东西
被提交过。

**只有该会话自己的任务出现。** 没有归属者的任务谁都不列（jobs.md §列举），这条线路上也没有
跨会话名册：显示一个会话任务的界面，显示的是该会话启动的东西，别无其他。

**已完成的任务在注册表持有它期间留在清单里。** `state` 与 `outcome` 是界面区分它们的方式；
过滤到正在运行的工作是界面自己的选择，不是第二次读数。

**这个读数不是记录，也不写下来任何东西。** 任务的完成在它发生时通过会话的流宣布；事后读清单
说的是注册表仍然持有的东西。

## 审批

**`approval-preset` 回答该部署运行的审批预设。**

```
approval-preset { }
  → { preset? }
```

| 字段 | 含义 |
|:--|:--|
| `preset` | 生效的预设：`manual`、`strict`、`smart-rules`、`smart-llm`、`smart-jev` 或 `yolo`。部署没有指名时缺席 |

**它是部署的属性，不是会话的，也不是请求的**（approval.md §Presets：预设由配置选定，请求本身
不携带模式）。它不取 `session`，因为这里没有会话形状的东西：该部署下的每个会话都跑在同一个预设
之下，逐个会话去问只会得到同一个值。

**没有指名预设的部署回答一个空对象，而不是一个错误。** 此刻没有预设在生效，界面什么都不画，而
不是画一个没人选过的名字——与这里别的任何读数同一条规则：一个没有来源的数字，是一条没人做过的
关于部署的宣称。这样的部署跑的是它自己的 `sources` 链（approval.md §The chain）；这个读回答的
是哪个预设在生效，从不回答链是怎么搭起来的。

**界面展示它，是为了让读者在被问到之前先知道会被问什么**（approval.md §Presets：「界面可以展示
哪个预设在生效」）。它对任何一次具体决定都不作宣称：六个里哪一个生效，并不说某一次请求会被怎样
回答。

## 配置

**配置方法——`config-describe` 与 `config-set`——是一份单独的契约，[配置](configuration.zh.md)。**
它们走本协议的线路，而本文不复述它们的语义：一条消息的信封属于协议，一次配置改动的含义属于
配置。

## 附件

**一条消息带引用；字节以分片走同一条流。** 一个文件被 open，字节以编号的分片送上，commit
回答一个引用，随后消息就引用它。消息的内容里永远只有一个引用、没有字节。

```xml
<attachment-open id="…">
  <media-type>image/png</media-type>
  <bytes>51200</bytes>
</attachment-open>
```
```xml
<attachment-open id="…"><result>
  <upload-id>up-1</upload-id>
  <chunk-size>1048576</chunk-size>
</result></attachment-open>
```

**分片有编号，可以乱序到达、可以并发、可以重发。** `index` 是它在序列中的位置；同一个 index
发两次不算错；若干分片可以在一条连接上、或在多条连接上同时在途。一个分片的 `data` 是 base64。

```xml
<attachment-chunk id="…">
  <upload-id>up-1</upload-id>
  <index>0</index>
  <data>iVBORw0KGgo…</data>
</attachment-chunk>
```

**分片的回答只说它已存下，不说完整与否。** commit 才是字节变成一个引用的地方——也是准入发生的
地方（媒体类型、大小、内容与声明类型一致）。

```xml
<attachment-commit id="…">
  <upload-id>up-1</upload-id>
  <digest>…</digest>
</attachment-commit>
```
```xml
<attachment-commit id="…"><result>
  <id>att-…</id>
  <media-type>image/png</media-type>
  <bytes>51200</bytes>
  <digest>…</digest>
</result></attachment-commit>
```

**续传先问哪些分片已经存下。** `attachment-status` 回答目前收到的 index 集合；客户端补发缺的。

```xml
<attachment-status id="…"><upload-id>up-1</upload-id></attachment-status>
```

**读回是一次范围读。** `attachment-get` 给一个引用，以及可选的一段偏移与长度；它回答那段字节。
Range 是读侧的续传自身，也是下载能多连接、能续传的来由。

```xml
<attachment-get id="…">
  <id>att-…</id>
  <offset>0</offset>
  <length>65536</length>
</attachment-get>
```

**一条消息在 `<attachments>` 里列引用。** 提示带一个引用列表；一个把文件交给客户端的结果内容
也带同样的。

```xml
<session-prompt id="…">
  <session>s1</session>
  <text>read this</text>
  <attachments>
    <item>
      <id>att-…</id>
      <media-type>image/png</media-type>
      <bytes>51200</bytes>
      <digest>…</digest>
    </item>
  </attachments>
</session-prompt>
```

**废弃的上传用 abort 丢掉，不留在那里。** `attachment-abort` 丢掉已暂存的分片。

**附件本身——它的准入、身份、生命周期——是
[eutopia-attachment](https://github.com/Astra-Lab-Group/eutopia-storage/blob/master/docs/attachment.zh.md) 的契约。**
本文只固定字节如何过这条线。

## 分叉与回退

**分叉把一份会话历史复制到一个新会话，并在那里继续。** 不重写任何条目：分叉是一份新记录，
源记录原样保留供审计。

```
session-fork   { session, at }          → { session: <new id> }
session-rewind { session, at, text? }   → { session: <new id> }
```

**`at` 是调用方据以操作的那条条目的 id，它可以是记录里的任何条目**——`task`、一条回复、
一次工具结果、记录持有的任何东西。新记录保留它之前的每一条，所以从一条回复处操作会保留通往那条
回复的一切、丢掉那条回复本身；从一条 `task` 处操作则保留通往那条输入的一切。把它限制成 `task`
是这条文档自己的限制，不是实现的限制，而它让界面在读者选中一条助手消息时无处说明自己要从哪里操作。

**`text` 是可选的，而它的缺席是一个事实，不是空字符串。** 带 `text` 的 rewind 追加新的用户输入；
不带 `text` 的 rewind 让分支就地停下、什么都不追加——记录停在它停下的地方，接下来发生什么取决于
读者接下来做什么。空的 `text` 被当作没有 `text`：一行空白不是输入，想不追加什么的调用方用「什么都不发」
来说这件事。

**只能对已完成的轮分叉或回退。** 生成中一半的分叉或回退被拒绝；回退刚发出的消息，意味着从
上一轮结束的地方重新开始。

**rewind 是一个分叉，其分支成为当前会话。** 界面保持同一个标签和同一个可见位置；只有标签
背后的会话标识改变。fork 是一个新会话，界面把它作为新标签打开。

**旧会话被收起，不被删除。** 它仍可读、可再被找到；列表默认隐藏它。两份记录都携带两者之间的
链接（`rewound-from`、`rewound-to`）。

## 握手

**一条连接上的第一条消息是 `hello`，在它得到回答之前不接受别的。** 客户端发出它，服务端用
自己的 `hello` 作答：各自说出自己讲的协议版本、自己是什么对端、以及自己有什么能力。

```xml
<hello id="20261219_a3f19c2b7c4d8e9f" xmlns="https://eutopia.harness/ui-protocol/v0.0.1">
  <protocol>0.0.1</protocol>
  <kind>ui-server</kind>
  <capabilities>
    <item>streaming</item>
    <item>tool-calls</item>
    <item>approval</item>
    <item>questions</item>
    <item>cancel</item>
  </capabilities>
</hello>
```

**版本是这条线协议自己的，并且是它自己的**：一个 semVer 字符串（`<major>.<minor>.<patch>`），
与命名空间的版本不同——命名空间给词汇表定版，这个给线协议定版。两个对端只有在共享的东西为空时
才拒绝一起工作：共同的 minor 就是它们用的，而能力交集为空则被拒绝。

**能力集是两份列表的交集。** 各自发出自己有的，各自算出共同的那份——没有「协商结果」字段。
它是两边都照着行动的那份列表，不再只是一条告知。

| 能力 | 含义 |
|:--|:--|
| `streaming` | 支持流式文本增量 |
| `tool-calls` | 会发起工具调用并在流中报告 |
| `approval` | 会发出批准请求 |
| `questions` | 会向用户提问 |
| `cancel` | 支持取消 |

**`kind` 说出对端是什么**：`ui-server`、`tui`、`harness`。客户端发自己的；服务端在回答里发自己的。

**`hello` 还带上它背后那次构建的程序版本**，与线协议版本并列，这样界面不必再问别的就能告诉
读者：它连到了什么、它自己跑在什么之上：

```xml
<hello id="20261219_a3f19c2b7c4d8e9f" xmlns="https://eutopia.harness/ui-protocol/v0.0.1">
  <protocol>0.0.1</protocol>
  <kind>ui-server</kind>
  <versions>
    <release>0.5.0</release>
    <commit>a01e030</commit>
  </versions>
  <capabilities>…</capabilities>
</hello>
```

| 字段 | 含义 |
|:--|:--|
| `versions/release` | 这次构建来自的 harness 发布版与 tag |
| `versions/commit` | 它背后的 commit；不是官方发布版的构建必须说，读者才能指名自己跑的是什么 |
| `versions/dirty` | 构建来自被改动的树时为 `true`——这正是这种构建不被当作发布版打 tag 的理由 |

**这些值由构建提供，没有随之构建的源码树就什么都不说。** 值在打包时注入，永不硬编码在源码里：
发布版与给它命名的 tag 是同一个决定，一棵声称自己是某个发布版而其实不是的树，是没人做过的
声明。没有构建提供的字段就是缺失——界面显示这个对端没说，这与「版本号为空」是两件不同的事。

**管兼容性的是线协议版本，不是程序版本。** `protocol` 是两个对端约定的东西；`versions` 不同
只会报告给读者，永不拒绝连接。`kind` 已经说出是哪一端在说话，所以这些字段描述的是构建本身，
不再重复它属于谁。

**握手可以重复。** 客户端可以在任何时候再次发送 `hello`，新的回答取代上一次的约定。服务端在
它能做的事变了的时候发出 `capability-refresh`——一个组件被加入或移除、一个插件被安装——客户端
以 `hello` 作答。

```xml
<capability-refresh/>
```

**`hello` 是一条连接开始时要说的**，所以在那之前发来的方法被当作协议错误拒绝。

## 一次任务的推进

```mermaid
sequenceDiagram
    participant C as 客户端
    participant S as 服务端

    C->>S: hello (版本、种类、能力)
    S-->>C: hello
    C->>S: session-new
    S-->>C: sessionId
    C->>S: session-prompt (task)
    loop 直到任务结束
        S-->>C: session-update (文本增量)
        S-->>C: session-update (工具调用)
        opt 需要用户决定
            S->>C: session-request (approval)
            C-->>S: 答复
        end
        S-->>C: session-update (工具结果)
    end
    S-->>C: session-update (结束)
    C->>S: session-close
```

**每一步都在服务端进入会话记录之后才推送。** 客户端看到的顺序与记录的顺序一致；
一个断开的客户端重新连接后看到的记录，与它断开前看到的内容是同一份。

## 错误

**一次失败的调用用回复里的一个 `<error>` 子元素作答。** 它的 `<code>` 是共享名字集里的一个
名字（gRPC 的状态名，用 kebab-case 书写），它的 `<data>` 带着属于这个名字的具体信息。
不发数字码。

| 类别 | 何时 | 码 |
|:--|:--|:--|
| 协议错误 | 不是合法 XML，或未知的元素 | `invalid-argument`、`unimplemented` |
| 会话错误 | 会话标识不存在，或已关闭 | `not-found` |
| 任务错误 | 一次任务因模型、工具或取消而失败 | `cancelled`、`internal`、`unavailable` |
| 归属错误 | `session-not-owned`：另一个连接持有这一轮 | `aborted` |

**任务错误不是协议错误。** 一个失败的任务仍然是一次成功的协议交互：会话保持可用，
客户端可以继续追加消息。

**一次拒绝在 `data` 里给出它的原因。** `session-not-owned` 是一个 `aborted` 错误的
`data` 的 `reason`，旁边是持有者与起始时间：客户端对它分支，而不是解析一句话，并告诉
它的用户另一个窗口正持有这个会话。

```xml
<error>
  <code>aborted</code>
  <message>another connection holds the turn</message>
  <data>
    <reason>session-not-owned</reason>
    <holder>conn-2</holder>
    <since>2026-12-19T12:00:00Z</since>
  </data>
</error>
```

**这套码是借来的，不是发明的**：gRPC 的状态名，`invalid-argument`、`not-found`、
`permission-denied`、`unauthenticated`、`aborted`、`failed-precondition`、`cancelled`、
`unavailable`、`internal`、`unimplemented`、`already-exists`、`out-of-range`、
`resource-exhausted`、`deadline-exceeded`、`data-loss`、`unknown`。

## 版本

**线协议有版本，`hello` 带着它**：一个 semVer 字符串，是线协议自己的、不是命名空间的（见[握手](#握手)）。
两个对端使用它们所说版本的共同 minor，只有在什么都不共享时才拒绝。

兼容性此外由方法集合保证：新增方法不破坏旧客户端；**已有方法的语义
改变则是一次不兼容变更**，需要一个新的方法名，而不是修改原方法的含义。
