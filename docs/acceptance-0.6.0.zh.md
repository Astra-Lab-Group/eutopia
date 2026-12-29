# 0.6.0 验收

[English](acceptance-0.6.0.md) | 中文

本版本的验收条件要求什么，以及每一条的证据。

## 范围

本文档固定一个里程碑的发布闸门：`PLAN.md` 为 0.6.0 陈述的验收条件，以及满足每一条所依据的
证据，粒度为每条验收条件一行。

它不陈述任何组件的内部契约——那些在各组件自己的参考文档里——也不固定设计决策，那些属于
`PLAN.md` 或设计文档。

## 验收块

来自 `PLAN.md` §0.6.0 的 `**Acceptance.**`：

1. 0.1.0 到 0.5.0 的每一项典型任务都能在浏览器里完成
2. 界面进程不是 harness 进程

以及刹车条件，它本身也是一条验收条件：

3. 没有任何界面功能靠读取 harness 的内部状态实现

## 证据

| # | 条件 | 证据 |
|:--|:--|:--|
| 1 | 每一项典型任务都能在浏览器里完成 | `eutopia-webui` 的 `make browser-check`：二十二个场景经由**真实 Chromium** 走它的私有调试管道驱动，只有页面在和适配器说话——一次任务作答、一次取消、一次被拒的写入、两次批准与完全相同的历史、一个所属组不授予任何字段的调用者打开设置界面却写不了其中任何一项、两个标签页回答同一个请求、两个标签页取消同一轮、一轮运行中才接入的标签页、标签页断开、接收方断开、请求已定后到达的答复、网络断开与恢复、构建的版本事实、上下文压力读数、用量合计、队列里等着什么、一次分叉与一次回退，一次分块上传后被取消的附件，一次刷新保住了会话而非再次索要密码，选定的模型与推理强度在一次刷新后仍在，一个只在有轮在运行时才提供的输入模式、其选择被从页面自己的请求上读回，从 `approval-preset` 画出的该部署运行的审批预设，以及折叠后的左栏保住一条图标列而非消失 |
| 2 | 界面进程不是 harness 进程 | 同一目标：`(web-adapter-main ...)` 作为一个进程启动，把 harness 作为它的孩子拉起，经这个孩子的标准流对它讲协议；harness 就是部署文档所运行的那个进程。`eutopia-ui-server` 的不变量在契约粒度上持有同一主张：适配器的连接是一对端口，它服务的那份状态由这对端口构造，而不是从 harness 的内存里读 |
| 3 | 没有功能读取 harness 的内部状态 | 界面做的每个操作都在线路上：`session-list`、`session-attach`、`session-new`、`session-prompt`、`session-cancel`、`session-close`、`session-history`、`session-trajectory`、`session-fork`、`session-rewind`、`session-models`、`session-select-model`、`session-pressure`、`session-usage`、`session-queue`、`session-jobs`、`project-list`、`project-create`、`project-move`、`skills-catalogue`、`mcp-servers`、`schedule-list`、`config-describe`、`config-set`、`access-login`、`access-resume`，以及六个 `attachment-*` 方法（`open`、`chunk`、`commit`、`get`、`status`、`abort`）。`protocol.md` §Client → server 列出它们；界面不走别的路径（待答请求的答复是携带其 id 的回复文档，不是方法——§Transport） |

组件套件在契约粒度上携带同样的条件：`eutopia-protocol` 86 条断言、`eutopia-ui-server` 30 条、
`eutopia-webui` 163 条单元测试、`eutopia-tools` 80 条、`eutopia-execution` 49 + 5 条、
`eutopia-storage` 13 条、`eutopia-security` 30 条、`eutopia-extensions` 9 + 37 条，以及 `eutopia`
16 + 110 + 19 + 13 + 16 条。

**界面是作为一整套面被断言的，而不只是若干行。** `eutopia-webui` 的 `make check` 对同一次构建跑三道
闸门：文档持有它们陈述的规则（14 条断言）、`DESIGN.md` 的 lint 零错误、渲染器从冻结的锁文件构建。
一条契约句子、一条断言、一份实现是三处不同的改动，每道闸门对应其中一处。

## 每一条如何被确认为测试

每一条条件在它的通过被信任之前，都先被证明能失败。下面是那些破坏，以及它们证明了什么：

| 条件 | 如何破坏 | 结果 |
|:--|:--|:--|
| 1 | 闸门的环境里少了 `guile-json-4` | 红：适配器根本没起来（`no code for module (json)`），每个场景都报 harness 已死 |
| 1 | `document-value` 把重复的 `<item>` 子节点读成一个对象 | 红：`config-describe` 把 `models` 答成一个对象，设置界面在一个部署声明了列表的地方只显示一个模型 |
| 2 | 适配器不从它拿到的那对端口里构造状态，而用自己的状态跟 harness 说话 | 红：那条从这对端口构造状态的不变量失败 |
| 3 | 一个列表值的配置字段被写成真列表 | 红：`wire` 分不清列表和点对，剥掉外层的包装，页面在一个方法答出数组的地方读到了一个 `<item>` |

**写在代码之后的测试只是在复述代码。** 上面有两处破坏在孤立测试里是绿的，而产品是错的，因为测试
构造的数据形状比真实路径多了一层。找出原因靠的是读线路的两端——`describe-config` 与 `wire-object`；
红跑随后确认了它。

## 本版本不主张的事

- 沙箱的解析由 permission 组件和工具注册表读取，不是由界面里的每个调用点读取：浏览器无法要求
  harness 放宽策略，界面也没有能做这件事的操作。
- 桌面外壳（0.7.0）不属于本版本。`interface.md` §The desktop shell 陈述一个外壳做什么；
  `eutopia-desktop` 不在这里构建。
