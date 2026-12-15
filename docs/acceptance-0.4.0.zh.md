# 0.4.0 验收

[English](acceptance-0.4.0.md) | 中文

本版本的验收条件要求什么，以及每一条的证据。

## 范围

本文档固定一个里程碑的发布闸门：`PLAN.md` 为 0.4.0 陈述的验收条件，以及满足每一条所依据的
证据，粒度为每条验收条件一行。

它不陈述任何组件的内部契约——那些在各组件自己的参考文档里——也不固定设计决策。

## 验收块

来自 `PLAN.md` §0.4.0 的 `**Acceptance.**`：

1. 子代理被创建、控制并回收，在父任务结束后不留下任何进程
2. 一个目标跨若干轮推进，每一轮的结论都在记录里
3. 后台作业被提交、查询、取消
4. 存储层在进程重启后恢复状态

## 证据

| # | 条件 | 证据 |
|:--|:--|:--|
| 1 | 子代理被回收后没有残留进程 | `eutopia` 的 `make check`，`acceptance` 目标：`test/acceptance-0.4.0.scm` 注册一个真正 fork 出进程的 provider，启动孩子并从拿到的孩子里读出 pid；对父调用 `unload-session!` 会运行句柄、调用孩子的 `stop`，之后 pid 已不存在。 |
| 2 | 目标跨若干轮推进 | 同一套件：一个会话里的目标，轮数上限为三；记录三轮，每轮的结论与理由都成为会话里的 `note` 条目，状态为 `exhausted`。 |
| 3 | 作业被提交、查询、取消 | 同一套件：`jobs-submit` 返回 id，`jobs-query` 回答 `running`，`jobs-cancel` 停止工作，`jobs-collect` 回答的结果被 `job-cancelled?` 认出而不被 `job-failed?` 认出。 |
| 4 | 存储在重启后恢复状态 | 同一套件：通过 domain 写一个单元，卸掉 backend 登记，在同一目录上重新打开一个全新的 backend 与 domain，值原样读出。 |

组件套件在契约粒度上携带同样的条件：`eutopia-delegation` 16 条断言、`eutopia-agency` 7 条、
`eutopia-execution` 23 + 7 条、`eutopia-storage` 9 条。

## 每一条如何被确认为测试

每一条都在通过被信任之前先被证明能失败。破坏方式与结果：

| 条件 | 破坏方式 | 结果 |
|:--|:--|:--|
| 1 | 句柄不再调用孩子的 `stop` | 红：fork 出的进程活得比父久 |
| 2 | 从 `goal-advance!` 去掉 exhausted 分支 | 红：最后一轮之后目标仍是 `active` |
| 3 | `job-cancelled?` 改为回答 `#f` | 红：取消不再可区分 |
| 4 | backend 写入 `#f` 而不是那个值 | 红：重启后读不回东西 |
