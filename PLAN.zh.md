# 计划

[English](PLAN.md) | 中文

发行版的生命周期：每个版本包含哪些组件、它证明什么、以及在什么条件下停止。

本文是活文档。已发布的版本号不再改动，因此本文记录每个版本**声明**的内容，
而不是它最终做到的内容。

## 范围

本文固定到「发行版与组件的对应关系」这一层：哪个版本包含哪些组件、每个版本的
验收条件是什么。它不陈述组件如何实现——那是各组件自己的文档。

## 版本约定

版本号遵循语义化版本，三段各自独立：`0.1.11` 是合法的，补丁号不进位。

| 段 | 含义 |
|:--|:--|
| 次版本号 | 组件集合增长。每加一组能力，次版本号 +1 |
| 补丁号 | 同一集合内的修复与改进。不新增组件，不改变已有组件的契约 |

**约束**：次版本号的组件清单必须与上一个次版本不同。若清单未变却升了次版本号，
说明那次改动是修复而非能力增长，应留在补丁号里。

**不设 `1.0.0`。** 语义化版本的 `1.0.0` 承诺接口稳定，而本项目在可预见的时间内
不做这个承诺。发行版停在 `0.x`，与组件各自停在 `0.x` 是同一个理由。

## 发行版与组件

发行版声明它组装哪些组件、各自什么版本：

```scheme
(eutopia
  (release (version "0.3.0"))
  (components
    (component (name eutopia-cordis) (version "0.4.1"))
    (component (name eutopia-rsi)    (version "0.1.0"))
    ...))
```

版本号解析为 tag；开发期可写 commit 代替。两者都不写是错误，不存在默认值。

**组件的版本与发行版的版本是两件事。** `Eutopia 0.3.0` 可能包含
`eutopia-cordis 0.4.1`——组件独立迭代，发行版只是某一组已知兼容的组件。

## 分层与仓库数

四层，每层是一个分发单元。组件是表里的一行；仓库承载一起改、一起发的那些组件。
`architecture.zh.md` 持有两者以及由前者推出后者的规则。

| 层 | 组件 |
|:--|--:|
| L1 内核 | 1 |
| L2 Harness | 45 |
| L3 扩展 | 4 |
| L4 外壳 | 4 |
| **合计** | **54** |

**仓库与层不一一对应，也不应该对应。** 一个仓库承载互相之间被一起开发的组件——harness
核心、工具、安全边界、协议面、扩展——同一个仓库可以为一个以上层提供组件。共十四个仓库；映射见[体系结构](docs/architecture.zh.md)。

**一层的数量随它的能力增长，层的边界不动。** 确切的清单是
[体系结构](docs/architecture.zh.md)中的组件表，那里是一个组件被命名的唯一位置；仓库的划分
在同一份文档的「组件与仓库」一节。

**什么不是一个仓库。** 一个模型提供者是 `eutopia-llm` 内的一个模块，不是一个仓库：它没有
独立的生命周期，也没有会单独安装它的消费者。一个外壳的启动代码属于外壳，不是独立组件。

## 验收条件

每个版本有两个门槛，缺一不可：

1. **可运行**：该版本声明的组件全部装载成功，且能完成它声明的典型任务。
2. **不变量成立**：`eutopia-cordis` 的六条不变量在该版本的集成测试中全部通过。

一个版本不因为「组件都写完了」而发布，而因为上述两条同时成立。

## 仓库建造顺序

**一个仓库一次建完：初始化，加上覆盖它所承载每一个组件的文档。** 不存在半成品仓库，因此
下列顺序是串行的；一个仓库只它所依据的一切都已存在时才开始。

顺序依据仓库之间的构建期依赖。一个组件经由 `inject` 到达另一个组件，那是在实例装载时解析
的运行期依赖，不决定建造顺序。决定建造顺序的是契约：一个仓库的文档要陈述其组件的契约，
必须先有它所依据的组件契约。

| # | 仓库 | 依据 | 组件数 |
|--:|:--|:--|--:|
| 1 | `eutopia-cordis` | — | 1 |
| 2 | `eutopia` | cordis | 13 |
| 3 | `eutopia-execution` | cordis | 6 |
| 4 | `eutopia-storage` | cordis | 4 |
| 5 | `eutopia-tools` | cordis、execution | 8 |
| 6 | `eutopia-context` | eutopia | 2 |
| 7 | `eutopia-delegation` | eutopia、execution | 4 |
| 8 | `eutopia-protocol` | eutopia | 4 |
| 9 | `eutopia-agency` | eutopia | 1 |
| 10 | `eutopia-rsi` | eutopia | 1 |
| 11 | `eutopia-cli` | eutopia | 1 |
| 12 | `eutopia-security` | protocol | 2 |
| 13 | `eutopia-extensions` | eutopia、tools、execution、delegation | 7 |
| 14 | `eutopia-ui-server` | protocol | 1 |
| 15 | `eutopia-desktop` | ui-server | 1 |

`eutopia-cordis` 已建成，不在此重建；它列在第一行，因为它下面的一切都依据它书写。

## 进行中的工作

**这一节就是队列，放在这里，好让顺序在换上下文之后仍然活着。** 一行落地后，它移到所属批次
的表里；排在最上面的就是接下来要做的。

### `eutopia` —— 核心仓

核心的十三个组件，契约写在 `docs/reference/`。`test/invariants.scm` 的断言全部通过，
`make check` 是绿的。

| # | 组件 | 状态 |
|--:|:--|:--|
| 1 | `session` | 已建 |
| 2 | `session-projection` | 已建 |
| 3 | `llm` | 已建 |
| 4 | `tools` | 已建 |
| 5 | `session-persistence` | 已建 |
| 6 | `session-query` | 已建（直接比较；尚无近似后端） |
| 7 | `loader` | 已建 |
| 8 | `plugin-manager` | 已建 |
| 9 | `agent` | 已建 |
| 10 | `agent-loop` | 已建 |
| 11 | `system-prompt` | 已建 |
| 12 | `agent-instructions` | 已建 |
| 13 | `hmr` | 已建 |
| 14 | `config-manager` | 已建 |

`hmr` 与 `config-manager` 在核心契约里，但不在 0.1.0 的组件表里；它们随这个仓库一起建，而不
留给以后的发行版，因为仓库是一次建完的。

### 文档语言，覆盖每个仓库

**五个仓把中文内嵌在同一份文件的 `## 中文` 一节里；三个仓用与原文并列的译本，并记录配对。**
标准是后者：`foo.md` + `foo.zh.md` + `foo.i18n.yaml`，由 `verify-pairing.py` 校验——`eutopia`、
`eutopia-cordis`、`eutopia-execution` 用的是这个。

**这项选择同时覆盖 README 与文档。** 一个仓，一条规则：在 README 里学会了中文本在哪儿的读者，
不该在参考文档里再学一套。GNU 与多数大型项目的答案是只留一份英文 README、完全不做第二语言，
所以不存在可继承的上游约定；Gitea 确实带 `README.zh-cn.md`，而它的三份 README 已经漂到 187 与
200 行，没有任何东西报告这件事。配对校验是让拆分安全的东西，也是这里允许拆分的原因。

每份 README 和每份文档都迁到配对形式。这是机械工作，但它触及五个仓的二十份文档、五份 README
以及各自的 `mkdocs.yml` 导航，所以它是独立的一项工作，而不是建组件时的副产品。

| # | 仓库 | 文档数 | README | 状态 |
|--:|:--|--:|:--|:--|
| 1 | `eutopia-storage` | 5 | 是 | 已转换 |
| 2 | `eutopia-tools` | 10 | 是 | 待转换 |
| 3 | `eutopia-context` | 3 | 是 | 待转换 |
| 4 | `eutopia-delegation` | 2 | 是 | 待转换 |
| 5 | `eutopia-protocol` | 4 | 是 | 待转换 |

各仓的 `verify-bilingual.py` 换成 `verify-pairing.py`，接口与已经在用的那三个相同，这样
`make check` 在每个仓都是同一条命令。

### 一个合并的 Scheme 检查工具

**两个工具回答两个不同的问题，而且两个都需要。** `guild compile -W3` 检查文件能否编译，并报告
未绑定的名字、错误的参数数量与宏定义顺序；Gradus 的 `scripts/check-syntax.scm` 逐表单读取，报告
第一个读不出来的位置。在同一个文件上实测：reader 接受了一个有未绑定名字和错误参数数量的文件
——编译器是语义的那一半，reader 是语法的那一半。

**它们应该是一个命令。** 被要求按正确顺序跑两个工具的贡献者，只会跑其中一个。合并后的工具先读、
再编译，一份报告里给出两者。

这是一个独立项目，不是本仓里的一个文件：它需要名字、发布线与自己的文档，而且服务这里每一个
Scheme 仓，不只这一个。只记录，未开始。

**社区工具是风格检查器，而语义的那一半 Guile 自带。** 在一个含未绑定名字与错误参数数量的文件上
实测：`sift lint` 报 0 warnings、0 errors，而 `guild compile -W3` 两个都报。`scm-checker` 是
风格 linter，`skint` 是解释器，而 Guix 的 210 个 Guile 包里没有任何 Scheme linter。所以语义
检查就是 `guild compile -W3`（已经是 `make compile` 关卡），这里没有需要自写的东西。

**剩下的是 `sift`，而它现在是一个带修复的 fork，不是一个依赖。** 它的 111 条规则是它做得好的
风格检查；它的编译器集成本来就存在，但只有语言服务器在用。这个 fork 给 `lint` 与 `ci` 加上了
`--compiler`，补丁在 `https://github.com/jjba23/sift/pull/36`。

**它打包在 `capsa`，不是 `astra-guix`。** Capsa 是发布本项目自有工具的那个 channel——`gradus`
已经在那里，带一个把 store 路径烘进去的启动器——而 `astra-guix` 承载的是舰队运行所依赖的基础
设施。贡献者为了检查自己的工作而安装的工具属于前者。打包**这个 fork**而不是上游包是刻意的：
上游只有一个作者、五周大，而且 `sift` 不在 Guix 里，为它写包就会钉住一个我们无法控制的提交。

| # | 工作 | 状态 |
|--:|:--|:--|
| 1 | `lint` 与 `ci` 上的 `--compiler` | 已完成，在 fork 里；PR 待合并 |
| 2 | 从 fork 打一个 `capsa` 包，照 `capsa/packages/gradus.scm` | 下一个 |
| 3 | 当作建议用，不当关卡：关卡是 `guild compile` | 已决定 |

### `astra-guix` —— 向量后端

组织的 Guix channel 提供 `session-query` 在几千条以上时使用的向量库。

| # | 工作 | 缘由 |
|--:|:--|:--|
| 1 | 一个 `usearch-c` 包：用 `-DUSEARCH_BUILD_LIB_C=ON` 构建，安装 `libusearch_c.so` 与 `c/usearch.h` | Guix 的 `usearch` 只装头文件，别的语言无从链接 |
| 2 | 把同一处改动提交上游 | 一个从 C 用不了的包，对每个 C 调用方都是残缺的，不止我们 |

`session-query` 不依赖这项工作：它直接比较，而几千条以下这就是对的答案。

### `eutopia` —— 向量绑定，在 `astra-guix` 之后

| # | 工作 |
|--:|:--|
| 1 | 经 `(system foreign)` 绑定 `usearch_init`、`usearch_add`、`usearch_search`、`usearch_size`、`usearch_free` |
| 2 | 按头文件声明的顺序填 `usearch_init_options_t`，并用往返验证，而不是靠读 |
| 3 | 保留直接比较的路径：索引是优化，契约就是这么写的 |

### 仓库顺序，接着走

| # | 仓库 | 组件 | 备注 |
|--:|:--|--:|:--|
| 3 | `eutopia-execution` | 5 | 已建：subprocess、sandbox、permission、approval、jobs |
| 4 | `eutopia-storage` | 4 | 已建：storage、spill、attachment、workspace |
| 5 | `eutopia-tools` | 9 | 已建：注册表、工具行与 skill |
| 6 | `eutopia-context` | 2 | 已建：token-meter 与 compaction |
| 7 | `eutopia-delegation` | 2 | 已建：subagent 与 constellation |
| 8 | `eutopia-protocol` | 3 | 已建：protocol-host、protocol-acp、protocol-a2a |
| 9 | `eutopia-agency` | 1 | 已建：goal |
| 10 | `eutopia-rsi` | 1 | 已建：rsi |
| 11 | `eutopia-cli` | 1 | 已建：一个任务、一次运行、一个输出 |
| 12 | `eutopia-security` | 2 | 已建：access 与 keyring |
| 13 | `eutopia-extensions` | 7 | 下一个：能力层 |
| 14 | `eutopia-ui-server` | 1 | |
| 15 | `eutopia-desktop` | 1 | |

## 0.1.0 — 最小可运行

**证明什么。** 这套内核可以驱动一个真实的智能体任务：接收一个任务，调用模型，
执行终端命令，压缩上下文，产出结果。

**入口。** 命令行。一个任务、一次执行、一份输出。协议层不在本版本内。

**组件。**

`eutopia-cordis`、`eutopia-loader`、`eutopia-plugin-manager`、`eutopia-agent`、
`eutopia-agent-loop`、`eutopia-system-prompt`、`eutopia-llm`、`eutopia-session`、
`eutopia-session-persistence`、`eutopia-session-projection`、`eutopia-compaction`、
`eutopia-token-meter`、`eutopia-tools`、`eutopia-tool-terminal`、`eutopia-subprocess`、
`eutopia-sandbox`、`eutopia-permission`、`eutopia-keyring`、
`eutopia-tool-credential`、`eutopia-session-query`、`eutopia-cli`。

**本版本的二十个组件已全部建成**，每一个都带有从自身文档倒推的断言，而且凡是提供
`make check` 的仓库——文档、编译器、断言三关——都是绿的。

**本版本内的建造顺序。** 版本选定集合，依赖关系给集合排序。四个批次，每一批在前一批
存在之后即可建造：

| 批次 | 组件 | 数量 | 已交付 |
|:--|:--|--:|:--|
| 1 | `eutopia-cordis` | 1 | `eutopia-cordis` |
| 2 | agent、keyring、llm、loader、permission、session、subprocess、tool-credential、tools | 9 | permission、subprocess |
| 3 | agent-loop、plugin-manager、sandbox、session-persistence、session-projection、system-prompt、token-meter | 7 | sandbox、sandbox-policy |
| 4 | cli、compaction、tool-terminal | 3 | |

**批次排序的是依赖，而依赖没有改变；改变的是哪些组件已经存在。** `eutopia-execution` 在交付
它那批 batch 2 组件的同时交付了 `sandbox`，所以 `tool-terminal`（批次 4）与 `compaction`
（批次 4）如今依赖已满足，可以开工。

**同一批次内的组件互不依赖，可以任意顺序建造。** 一个组件出现在它所依赖的最后一个组件
之后的那一批里。

**规模。** 参照实现对应约为 41,000 行；Scheme 的实现量待第一批组件完成后校准，
不以该数字作承诺。

**验收。**

- 一份实例文档自身产出一个可运行的 harness：它的 `profile` 展开、它的 `patch` 施加，
  经装配出的组件提交的任务得到回答
- 一份命名了没有模块提供的组件的文档，在任何组件启动前失败
- 一条命令跑完一个需要多次工具调用的任务
- 会话可持久化并在重启后恢复
- 上下文超限时自动压缩，且压缩后任务继续
- 沙箱拒绝写入工作目录之外的路径
- 一个 provider 抵达模型，且回复经循环返回

**最后一条由人工以真实模型与凭据验证。** 其余六条由 `make check` 运行，不需要网络也不需要
密钥；这一条做不到，因为凭据本就不该由套件持有。若交给自动化去尝试，它会把自己的无能当作
结果报上来，所以这是一道人工闸门。跑了什么、得到了什么，记在
[验收](docs/acceptance-0.1.0.zh.md) 里。

**刹车。** 如果终端工具无法在进程边界被约束、而只能靠语言内的过滤器才安全，
本版本不发布——那意味着隔离原则从第一个版本起就被放弃了。

## 0.2.0 — 自我改进的基础

**证明什么。** 智能体可以观察自己的失败、按阈值决定是否值得改进、用预注册的
验证集判定一次改动是否真的是改进、并把结论记入台账。

**组件。** `eutopia-rsi`、`eutopia-norma`。

`eutopia-norma` 在 `astra-norma` 里构建，与它所用的 scope 核心同处：harness 点名这个组件，
channel 把它与官方集合一起分发。

**验收。**

- 一次失败被记录为观测，且有幂等键
- 一个签名跨过阈值后产生请求，冷却期内不重复
- 验证集在提案时被哈希钉住，事后修改会被检出
- 四目标（通过率、token、延迟、违规）的判定同时给出，且失败时列出全部违规
- 台账可读回，且能回答「某个组件在某个版本时有多好」
- 一条原则若点了词汇表里没有的 scope，被拒绝，且检查以非零状态退出
- 一次声明了 scope 的会话，得到那些 scope 的原则与根的原则，别的原则不进上下文；
  根的那段在前，且不随声明改变

**刹车。** 如果判官进程能被改进进程以任何方式到达——加载路径、环境变量、可写副本、
凭据——本项目停止。这是本项目存在的理由，不是一条可以延期的要求。

每条路径都在可被观察之处断言。加载路径、环境变量与凭据是运行中实例的属性，在进程内
断言；可写副本是可达文件系统的属性，在 Linux 后端下断言——那是唯一被强制执行而非仅
生成档案的后端。

## 0.3.0 — 完整的工具与协议门

**证明什么。** 外部客户端可以接入；工具集合覆盖日常工程工作。

**组件。** `eutopia-tool-fs`、`eutopia-tool-search`、`eutopia-tool-web`、`eutopia-skill`、
`eutopia-tool-todo`、`eutopia-approval`、`eutopia-tool-ask-user`、
协议层：`eutopia-protocol-host`、`eutopia-protocol-acp`、
`eutopia-protocol-a2a`、`eutopia-access`、`eutopia-constellation`。

`eutopia-llm` 在这个里程碑里被改动，而且这是一次缺陷修复：它的契约写着一次调用给出一串事件
和一条最终消息，而实现只把 provider 的增量拼好、返回那条消息。打开协议门才把它暴露出来。
组件自己的版本走到 0.2.0；harness 的版本不跟着它走。

**验收。**

- 一个 ACP 客户端能开会话、发提示、收到流式回复、关闭
- 技能可从文件系统加载并按需注入
- 网页抓取与搜索可用
- 协议层不要求内核提供任何它没有的能力

**刹车。** 如果 ACP 接口面要求内核不具备的能力，记录缺失能力并停止。不为满足协议
而给 harness 加一层兼容垫片。

**已记录。** 模型层把 provider 的增量拼成一条消息返回，所以 `session/update` 不伪造
就拿不出文本增量。这个缺口由上面 `eutopia-llm` 的改动补上——那是组件满足自己的契约——
而不是由适配器补。

**顺序。** 每一行在它对应的验收行成立时才算完成；2–7 的完成标准就是 `eutopia-protocol`
里已有的组件测试。

1. `eutopia-llm` 边读边发布每一段增量。已完成：组件版本 0.2.0，bundle 指向该版本，
   harness 的发布号不变。
2. `protocol-host`——以 `(protocol, external id)` 为键、存在上游会话格式之外的持久映射，
   八个操作，以及可同时挂载两个适配器并按名字选择的注册表。host 不持有任何 wire 格式。
3. `protocol-acp`——把 stdio 上的 JSON-RPC 接到这些操作：开会话、发提示、流式回复、关闭。
4. `skill`——从文件系统加载、按需注入。
5. `protocol-a2a`、`constellation`。
6. 声明 host、适配器、访问行与表面的 bundle，缺访问行时拒绝装配。

`tool-web` 与 `tool-search` 已有实现；它们缺的是装配与测试，所以是一步的工作量，不是一个组件。

## 0.4.0 — 分工与长任务

**证明什么。** 一个任务可以拆给多个子智能体；跨越多次会话的目标可以持续推进。

**组件。** `eutopia-subagent`、`eutopia-goal`、
`eutopia-jobs`、`eutopia-storage`、`eutopia-spill`、`eutopia-attachment`、
`eutopia-workspace`。

**验收。**

- 子智能体可被创建、控制、回收，且父任务结束后无残留进程
- 目标跨多轮推进，每轮的结论进台账
- 后台作业可提交、查询、取消
- 存储层在进程重启后恢复状态

**刹车。** 如果子智能体的回收需要父进程主动干预才能保证无残留——即无法通过父组件
卸载时的效应级联自动完成——说明组合模型在跨进程场景下不成立，停止并汇报。

## 0.5.0 — 与参照实现对齐

**已交付。** 七个扩展组件（`eutopia-ptc`、`eutopia-workflow`、`eutopia-mcp`、`eutopia-lsp`、
`eutopia-schedule`、`eutopia-command`、`eutopia-telemetry`）已在 `eutopia-extensions` 建成并有断言，
`eutopia-hmr` / `eutopia-config-manager` 也取得了组件形状。第二道闸门——ACP 配置是一个可用的表面
——成立：`(profile acp)` 能装配，ACP 客户端开会话、发 prompt、收流式回复、关闭；一个连接服务
不止一个会话，同一会话能答第二次 prompt；表面（host、adapter、access 行、工具）来自 profile。
部署数据以实例名字存在平台数据目录下（`(eutopia home)`；`EUTOPIA_HOME` / `EUTOPIA_AGENTS_HOME`
覆盖），会话记录跨进程存放并可恢复，协议宿主的映射是同一 home 下的一个文件。

**会话归属是一份契约，而且已实现。** 一个会话同一时刻只有一个写者，写者为一轮所持有，不是
为一个连接：附着不是写，任意数量的观察者都可以附着，第二个写者被拒绝并被告知持有者——经由
ACP 是可机器读取的 `session-not-owned`。主张是运行期状态，从不进入记录；读不到主张表就拒绝，
而不是准入。protocol-host 0.3.0、protocol-acp 0.4.0。



**证明什么。** 组件集合覆盖参照实现的全部能力，不含界面。

**组件。** `eutopia-ptc`、`eutopia-workflow`、`eutopia-mcp`、`eutopia-telemetry`、
`eutopia-command`、`eutopia-hmr`、`eutopia-config-manager`。

**额外的模型 provider 是 `eutopia-llm` 内的模块**，不是组件：provider 没有独立的生命周期。
**终端工具启动哪个 shell 是一个设置**，也不是组件；一个不提供 POSIX shell 的宿主是这个版本
不面向的平台，不是工具集里的缺口。

**验收。** 参照实现的 base 配置中每一个 entry 都有一个 `eutopia-*` 的对应物，
或在「不迁移项」中登记了理由。

**验收：ACP 配置是一个可用的表面。** 这个版本也交付这样一个 profile：部署经由它通过 ACP 被
触达时，它能够装配并服务，而不只是能组合的行。组件集合等于参照实现是一条主张；一个能被连上、
被驱动的 profile 是另一条：

- 一个 ACP 客户端能连上由 `(profile acp)` 装配出的实例，开会话、发 prompt、收到流式回复、
  关闭——走的是实例文档的 `assembly-load`，产品外不需要任何代码。
- 一个连接能服务不止一个任务：连接保持打开、会话持久化、同一个连接上再答第二个 prompt。
- ACP 表面是产品的：host、adapter、access 行与工具表面来自 profile，部署只提供自己的事实
  （名字、role、模型、凭据、策略）。

**产品不替部署选什么。** 凭据、endpoint 与模型是部署的配置——没有任何分发替它选。

**不是这个版本。** 舰队编排、多主机拓扑、进程崩溃后把它拉起的 supervisor，以及 web/desktop
界面（0.6.0 与 0.7.0）。

**刹车。** 如果某个 entry 无法在 Scheme 里表达而不引入一个新机制——即它依赖参照
实现所在宿主语言的某个特性——把它记入「不迁移项」并说明后果，而不是发明一个
只为它存在的机制。

**刹车：如果 ACP 表面无法只靠 profile 装配出来、还需要 profile 之外的一个组件，停下汇报**
——那意味着 profile 不是部署的起点，而这条闸门就架在这个前提上。

## 0.6.0 — Web 界面

**证明什么。** 一个浏览器客户端可以使用全部能力。

**组件。** `eutopia-ui-server`、`eutopia-webui`。

**已交付。** 浏览器经由界面服务器驱动 harness，而界面服务器是它自己的进程：它把 harness 作为孩子
拉起，在管道上对它讲协议，因此页面与 harness 从不共享内存。十七个场景经由**真实 Chromium** 跑通——
一次任务、一次取消、一次被拒的写入、两次批准与完全相同的历史、两个标签页回答同一个请求、两个标签页
取消同一轮、一轮运行中接入、两端各自的断开、请求已定之后到达的答复、网络断开与恢复、构建的版本事实、
上下文压力读数、用量合计、队列里等着什么、一次分叉与一次回退，以及一次分块上传后被取消的附件。界面做的每个操作都由协议承载；没有功能读 harness 的状态。
证据见[验收](docs/acceptance-0.6.0.zh.md)。

**验收。** 浏览器中完成 0.1.0 至 0.5.0 的全部典型任务，且界面进程与 harness 进程
不是同一个进程。

**刹车。** 如果界面需要直接读取 harness 的内部状态才能实现某功能，说明协议层缺一项
能力；补协议，不补后门。

**设计（实现之前已定）。**

- 一个 bundle 装下全部核心组件；profile 是 `standard`、`acp`、`web`（核心 + 界面服务器）、
  `headless`。
- 传输是一份库：harness 自己在 stdio 或 socket 上监听。
- 一个浏览器标签是一条协议连接；一个会话同一时刻只有一个写者。
- 协议新增：`session/attach`、带 `seq` 的结构化 `session/update`、带三种结果的
  `session/request` 形状、`session/history`、`session/list`、`session/models`、
  `session/select-model`、`session/fork`、`session/rewind`。
- 界面服务器是 Guile 的 `(web server)` 加 SSE 推送与 POST 方法，说 JSON；WebUI 是
  TypeScript + React + Vite；外壳（0.7.0）是 Electron 或 Tauri。
- **窗口有顶栏、左右侧栏与中部。** 顶栏从左到右：左侧栏开关、已打开会话的标签栏（它占据
  剩余宽度，所以左右侧栏展开时标签栏正好跨过中部对话区的宽度）、辅助控件、右侧栏开关。
  左侧栏是：顶部固定的管理入口组（组件、MCP、技能、定时任务）、中部按项目与工作区分组
  的会话列表（每行一个状态点）、底部设置。折叠后的侧栏保留一条窄图标栏而不是消失。
- **一个会话有若干视图，视图是注册表的一项。** 对话是一个视图；轨迹台账与审计视图是另外
  的，经贡献注册而非硬编码；可用视图少于两个时视图标签栏隐藏。会话页的标签是一个槽，
  不是固定列表。
- **输入栏上下各有一列槽。** 上方：排队消息、运行中的后台任务、运行中的子智能体、
  todo 列表、goal。下方：状态栏，列出该会话的实时事实——子智能体与执行者的数量与状态、
  已用上下文与窗口、缓存命中率、输出 token 速度、审批模式。输入栏本身：左侧附件，右侧
  思考强度、模型选择、打断/插入/排队的选择、发送/中断。
- **右侧栏是一条停靠边缘面板的轨道**（文件、终端、预览、子智能体的对话），经槽贡献，
  并在中部之前让出空间。
- **版本与连接事实显示在主界面上**，而不是埋在设置里：harness 版本、界面服务器版本、
  外壳版本、WebUI 构建。WebUI 构建只在有它的宿主上显示（浏览器、外壳）；外壳与 harness
  版本在存在外壳的地方显示。兼容性只在 harness 与客户端之间判断，不在服务器上判断。
- **管理页面是 `main` 的带键页面**，像其他界面一样经槽声明：组件（部署配置，已有
  `config/describe`）、MCP、技能、定时任务。页面可以先于它管理的 harness 能力存在；
  背后没有东西的页面如实说明，而不是编造状态。

**工作顺序（先立结构，再逐步补全）。** 最终 0.6.0 要把上面每一条都实现。分三批：

1. **界面结构 + 已有数据能填的**：顶栏（左栏开关｜标签栏｜辅助｜右栏开关）、左侧栏三段
   （管理入口组、按项目分组的会话列表与状态点、设置）、会话内视图标签栏、输入栏按钮组
   （附件、思考强度、模型、打断/插入/排队、发送/中断）、右侧栏骨架、输入栏上下两列槽的
   结构与占位、状态栏结构。管理页面与轨迹/审计视图先立页面骨架，背后没有能力的如实标注。
2. **协议补齐（结构背后要的数据）**：`hello` 带这次构建的程序版本（release、commit、dirty），
   由构建注入；`session/list` 加 project/workspace 与 `needs-input`；`session/update` 加活动
   类型（job、subagent、todo、goal）；会话度量（上下文已用与窗口、缓存命中、输出速度、审批
   模式）；排队消息的可见性。每项按「文档 → 断言 → 实现 → 破坏性验证」走。
   **动笔前先核对代码到底携带了什么**：构建版本由构建提供，没有构建就没有这个字段；
   `needs-input` 明确**不是**协议状态（protocol.md 会话列表把它定为界面的推导），所以这一项
   是本清单的更正，不是要加的字段；会话记录里没有 project 或 workspace，按它分组是一个设计
   决定而不是补字段；`eutopia-jobs` 有服务但没有上线，`todo` 是投影必须命名的 entry，
   `goal` 与 `subagent` 以组件形式存在；四项度量里只有两项有来源。token-meter 的压力读数
   （surface tokens、window、fraction、next-request estimate）已经算出并上线。缓存命中率同样
   有来源——提供者把它作为用量报出来——而运送它的链路现在从头到尾接通了：提供者的 `usage`
   事件作为 `usage` 条目写进记录，`session-usage` 把这些条目求和，状态栏把命中率显示为两个数
   相除。输出速度与压缩次数也都有来源，现在随同一个读数一起运送：`session-usage` 还回答
   `compactions`（数记录里的 `compact` 条目）与 `output-speed`（每次调用的补全 token 除以它的
   条目所跨的时间，对各次调用取平均；没有完成过调用时缺席，而不是一个零）。审批模式从来不是缺
   来源——它是一个还没建起来的概念：`approval.md §预设` 现在命名了各个预设（`manual`、`strict`、
   `smart-rules`、`smart-llm`、`smart-jev`、`yolo`），部署通过配置选一个，`smart` 各预设的差别
   在于「问谁」而不是「问几个」；`strict` 把它的规则源限制为只能拒绝或上报，而链会强制执行这条
   限制，不只是把它记下来。`todo` 是投影命名的 entry，而写它
   的工具在 `eutopia-tools`——`append-snapshot!` 把整份清单作为一个条目 append，投影把它读回为
   最新快照；两者已直接互相验证过，所以这一项是对早先一个读法的更正，不是一个缺口。agent-loop
   的 inbox 带着队列：`session-queue` 读它，于是界面显示什么在等待，而不是伸手进循环。输入模式
   本身也定了下来——模式只在有轮在运行时存在，收件箱属于 agent 而不属于某一轮运行，一轮结束时
   留下的消息在下一次启动时发出（input-modes.md）。
   **这份清单里的活动类型同样是一处更正，而其中只有一项站得住。** `goal` 不是活动类型：目标的
   每一轮记为 `note` 条目，而 `goal.md` 说明了原因——会话的词汇表不为某个组件拥有的状态而扩展。
   `job` 根本不写进会话记录，`subagent` 是播种条目而不是写自己的类型。只有 `todo` 是自己独立的
   条目类型，而它已经在投影了。所以这一项归结为 `todo`（已完成），外加对另外三个的一问：界面
   是否根本该知道一个 job、一个 subagent 或一个目标，如果该知道，那是属于会话的线路还是属于该
   能力自己的线路。
   **这个问题现在有答案了，而 `job` 不在其中。** 状态属于某个组件的组件，把自己的状态记在自己
   的命名空间下——`plugin:` 后跟斜杠分隔的小写段——记录保存它、投影略过它（session.md §组件拥有
   的条目）。`goal` 写 `plugin:goals/status`，`subagent` 写 `plugin:subagents/live` 与
   `plugin:subagents/reclaimed`，各自写进契约已经指明拥有它的那个会话。`job` 不写：
   `jobs.md` 说明一个 job 既没有会话也没有记录，而记录工作做了什么是 `eutopia-session` 的事——
   所以 job 的状态只属于 jobs 组件自己，想要它的界面向 jobs 组件问，而不是向会话问。**现在这条
   线路接上了**：job 带一个可选的 `session` 归属者——注册表上的标签，不是记录里的条目（jobs.md
   §列举）——`jobs-list` 回答一个会话拥有的任务、新的在前，`session-jobs` 把这份名册送上线。
   无主任务谁都不列：一个会话的清单是它启动的东西，而一个显示「不是它启动的工作」的清单，不能被
   信任来显示「它启动的工作」。界面通过 `conversation.status` 读它，对没有任务会话不画那一行。
3. **管理功能与视图填实**：组件页接上 `config/describe`（它显示名册、不编辑——编辑是设置页的
   事，`config/set` 归设置页）；轨迹台账与审计视图从记录投影出来；MCP、技能、定时任务在
   harness 有对应能力后接上。

**刹车（本段的一条）。** 页面骨架不得为了显得完整而显示任何协议没给的数字或状态；
背后没有能力时，页面说明这一点。「结构先立」不等于「状态先编」。

**已交付组件的缺陷，发现即修，不进批次。** 两处有契约却没有能真正跑起来的生产者，
而它们的断言都通过了——因为那些断言检查的是形状、不是使用：`eutopia-telemetry` 导出
`metric` 与 `event` 却从未定义它们（同时定义了 `metric-construct` 却不导出）；任何仓库
里都没有组件真正发出过一条遥测记录。这些属于 0.5.0 的交付，不属于本版本的工作。

**第三条，`astra-guix` 不打包该组件，并不成立。** 那个包带的是全部七个能力层组件——它
自己的描述就点名了它们，它 pin 的 commit 也带着 `src/eutopia/telemetry.scm`——所以该组件
一直在包里，而这里那一条是陈旧的。它留着不改写成缺陷，理由和上面数目的理由一样：这张表
里的一条要能对着包核验，一条会被证伪的还不如不写。

**同样的缺陷在 0.6.0 里是修掉，不是绕开。** 一个组件交付时带着契约却没有能跑的生产者，
不是把界面里的功能藏起来的理由；那是那个组件自己的缺陷，0.6.0 把它补完。每一条都是对
组件自身交付的修复，放在这里是因为它正是让界面的管理页为真、而不是为空的东西：

| 组件 | 缺了什么 | 在哪修 |
|:--|:--|:--|
| `eutopia-telemetry` | `metric`/`event` 导出但未定义、`metric-construct` 定义但未导出、没有发信者 | 组件本体，然后是度量一轮的那个部署 |
| 审批源 | preset 点名了 `rules`、`llm`、`jev`，但背后没有真正做决定的源 | `eutopia-execution` |
| 技能 | `skills-catalogue` 回答的是部署的提供者；harness 没有接上任何提供者 | `eutopia`（读技能目录的那个提供者） |
| `eutopia-mcp` | 配置里的 `servers` 声明了却从没被读；只有一个服务器的名册读回来变成裸行 | 该组件，然后 `mcp-servers` 与它的页面 |
| `eutopia-schedule` | 配置里的 `schedules` 声明了却从没被读：schedule.md 说部署在它点名工具的地方点名定时任务，而没有任何东西能问它点了什么 | 该组件，然后 `schedule-list` 与它的页面 |

**runner 是这种修复的形状，不是新范围。** 界面显示的东西必须有真正在跑的东西来回答：回答
目录的提供者、做审批决定的源、写遥测记录的发信者。把 runner 造出来，就是「这个组件交付了」
的意思，所以它是对 0.5.0 交付的缺陷修复，排在读它的界面被填上的地方（第 3 批及之后），
不是 0.1.0–0.6.0 范围之外的新增。**刹车刹的是编造状态，绝不是刹「把组件补完」**：没人回答
时页面什么都不说，而正确的应对是让那个东西能回答，不是让页面空着。

**消息操作、设置与页面切换——调查所得的细节。**

- 协议已经命名了界面需要的每一个消息操作：fork 在一个已完成的轮次处分叉（`session/fork`），
  rewind 分叉并追加新输入（`session/rewind`）。编辑消息并重发是带编辑文本的 rewind；
  重新生成是同文本的 rewind；分叉是 fork。复制与引用是界面自己的，不带协议概念。
- 这组操作到完整界面之间曾有两个协议缺口，现在都关上了：`at` 只认 `task` 条目，所以从
  助手消息处 fork 或 rewind 没有位置可说——它现在可以指记录里的任何条目，指一条记录没有的
  条目会被拒绝，而不是答出一份完整拷贝；`session/rewind` 的 `text` 必填，所以没有「原地落下
  而不发送」的 rewind——`text` 现在可选，缺席或空白的它什么都不追加。
- 设置页是导航出来的（节、子页、可寻址的节、窄视口下的横向条），字段是显式保存的：
  一次 `config/set`，再重读一次 `config/describe`。它从不显示「已生效」——改动被写下，
  部署何时重载是部署的事。
- 保存是暂存式的、按节来的，照 DSH 的设置表单那样：编辑在一次性 Save 写下它们之前只是草稿，
  无效草稿阻塞保存而不是被丢弃，失败的保存保留草稿，离开页面丢弃草稿。当前壳的每字段一个
  Save 按钮改成一节一个 Save。
- 页面切换有当前壳违反了的规则：选会话必须离开管理页；显示的内容必须绑定到加载它时的
  会话，所以接入中的会话显示空而不是上一个；视图属于会话、标签是会话加视图；关标签是
  `session/close` 并把记录留在盘上；归档会话经一个显示它们的控件可达。
- 未答的审批或提问在待答期间保持可见——锚定在对话边缘——而不只在它到达流中的位置。

**第二条刹车。** 以上任何一条都不得靠读 harness 状态实现；每一条要么是界面自己的状态，
要么是已有的协议方法，要么是第 2 批里列出的协议改动。

## 0.7.0 — 桌面界面

**证明什么。** 一个桌面应用可以使用全部能力，并与浏览器端共享同一套界面代码。

**组件。** `eutopia-desktop`。

**验收。** 桌面端与 Web 端的功能集合一致，且只有外壳代码不同。

## 不迁移项

参照实现中存在、而本项目不迁移的部分。每一项说明理由与后果。

| 项 | 理由 | 后果 |
|:--|:--|:--|
| 属性读取语法 | 依赖读取在展开期检查，不需要运行期拦截 | 依赖读取写成宏形式 |
| 值比较式变化检测 | 以提供者身份判定，不需要比较值 | 原地修改共享对象不通知依赖者 |
| 精确恢复 | 模型本身只保证观测等价 | 卸载后可能存在不可观测的残余 |

## 待决问题

记在这里而不是设计文档里，因为它们廉价且未定：

- 终端工具在 macOS 上用什么沙箱机制；`sandbox-exec` 已废弃，替代方案未验证。
- Guile 的原生 Windows 构建能否可用；约束后端与这个答案无关。
- 会话持久化的格式：一行一记录，还是完整的 S-expression 文档。
- 观测分段按组件写还是按实例写。
- 0.1.0 的终端工具是否需要伪终端；若需要，pty 的建立是一段系统调用序列。
- 会话记录是否携带 project 或 workspace，以便 `session/list` 按它分组。记录今天没有这个字段，
  而投影里的 `project` 是从记录到消息的纯折叠、不是归属关系——所以按项目分组是一个设计决定，
  不是补一个字段。备选有三：记录上加字段（由打开会话的一方写入，意味着调用方必须决定它）、
  从部署文档读一个值（每个实例一个项目，组内分组就没有意义了）、或者不分组。
- **第四个备选，也是最先该看的：项目是一个独立实体，不是会话上的一个字段。** Hermes 用
  `projects`（id、slug、name、description、primary_path、board_slug、archived）配合
  `project_folders`（project_id、path、label、is_primary），所以一个项目既命名一个主工作目录、
  **也**汇总它工作所跨越的其他目录——会话按 id 归属某个项目，而不是携带一个字符串。
  `description` 是写归属用意的地方，也就是 `IDEA.md` 这类文件要说的话。按项目分组从这层关系
  推出来，而不是靠打开会话的一方碰巧设置的字段；项目被归档的会话也仍然解析得到。代价是多了
  一件要管理的东西：会话要属于某个项目，就得先有这个项目，于是调用方需要一种方式说清是哪一个
  ——要么创建会话时显式选择，要么给一个默认值。
