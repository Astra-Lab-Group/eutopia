# 开发

[English](developing.md) | 中文

在迭代中构建、测试并钉住一个模块。这是一篇 how-to：它假定你已有一份 checkout
和一套 Guix，并且不解释这些约束为什么存在——那由[分发](../explanation/distribution.zh.md)说明。

## 范围

下面的命令针对本仓库的 checkout 工作。它们不描述如何新增一个模块（那是「写一份
包定义 + 移动 channel 钉版本」），也不描述如何运行已部署的实例。

## 进入环境

```sh
guix shell -L . -m manifest.scm
```

manifest 携带开发环境：Guile、构建工具，以及本项目使用的库。不会向宿主安装任何东西。

## 运行检查

```sh
make check
```

`make check` 运行三组，一次改动必须全部满足：

| 组 | 何时失败 |
|:--|:--|
| `make docs` —— 配对、契约、链接、隐私 | 双语对只改了一侧、一篇文档或一份包定义违反了自己的规则、一条相对链接解析不到、或某份文档点名了内部主机、舰队域名或凭据路径 |
| `make impl` —— 组件契约的可执行断言 | 实现不满足契约所陈述的内容 |
| `make acceptance` —— 组件组装起来驱动一次 | 各仓库自己的套件都绿，而各部分合不到一起 |

`make docs` 在文档自洽时就是绿的，与任何组件是否已实现无关。
`make impl` 在组件尚未实现时失败：那是套件在尽职，不是构建坏了。

## 编辑一篇双语文档

每个 `foo.md` 都有一个 `foo.zh.md` 和一个 `foo.i18n.yaml`。记录按标题位置保存
两侧正文的哈希。

```sh
# 两边都改完之后
python3 scripts/verify-pairing.py --write
python3 scripts/verify-pairing.py         # 必须报 OK
```

`--write` 记录新的哈希；它不是消除失败的手段。一条因为「没读另一侧就重写了记录」
而通过的检查，与没有检查是同一个缺陷。

## 用另一个 commit 测试单个模块

```sh
guix build --with-commit=eutopia-kernel=<sha> -f guix.scm
```

channel 不受影响。这是运行本地或替代源码的唯一被许可方式；它保护的规则见
[分发](../explanation/distribution.zh.md)。

## 常见故障

| 症状 | 原因 | 处理 |
|:--|:--|:--|
| `verify-pairing.py` 报某节在一侧缺失 | 标题只在一侧增加或删除 | 在另一侧做同样改动，然后 `--write` |
| `guix build` 重建了一切 | 源码哈希变了 | 预期行为：不同 commit 是不同的 store path |
| 模块从意外位置加载 | 有人在 `guix shell` 之外设置了 `GUILE_LOAD_PATH` | 在 shell 内运行，不要手工导出加载路径 |
| 报 `Unbound variable:` 一个「本该存在」的原语，如 `string->utf8` | VM 原语对编译器可见，但不作为值绑定；而你以为的模块并未导出它 —— `(ice-9 iconv)` 导出的是 `string->bytevector`，不是 `string->utf8` | 用导出的过程：`(string->bytevector s "UTF-8")`；`bytevector-length`、`bytevector-u8-ref` 来自 `(rnrs bytevectors)` |
