# rCore-Rattle

rCore-Rattle 用同一份 Rust 源码构建 rCore 的 RV64 内核，并通过 Rattle 和 AnTT 验证内核逻辑。

## 仓库布局

`rCore/` 和 `rattle/` 通过 [Git 子模块](.gitmodules)管理。

| 路径 | 内容 |
| --- | --- |
| [rCore/](rCore/) | `main` 维护公用工具，`chN` 保留章节参考实现，`chN-rattle` 开发并验证对应章节 |
| [rattle/](rattle/) | `rattle/rattle/` 提供编译器和程序逻辑，`rattle/antt/` 提供 AnTT |
| [docs/](docs/) | 构建说明、双编译框架、内核规格与证明 |

## 快速开始

在仓库根目录初始化子模块并切换到目标章节。以下以 `ch1-rattle` 为例。

```bash
git submodule update --init --recursive
git -C rCore switch main
git -C rCore switch ch1-rattle
make -C rCore/os run
make -C rCore/os verify
```

在 `rCore/os/` 下可直接执行 `make run` 启动 QEMU，执行 `make verify` 验证内核逻辑，或执行 `make dual` 同时构建和验证。

需要外部用户程序时，在仓库根目录运行[准备脚本](docs/scripts/setup-user.sh)。脚本会在缺少 `rCore/user/` 时克隆用户程序，并按需应用 nightly 补丁。

```bash
./docs/scripts/setup-user.sh
```

## 依赖环境与工具版本

| 环境 | 依赖与版本 |
| --- | --- |
| 宿主机 | x86_64 Linux、Git、GNU Make、GCC、rustup、Python 3、tar |
| Rust | `nightly-2026-08-15`，rustc 和 Cargo 均为 `1.99.0-nightly` |
| rCore | `riscv64gc-unknown-none-elf`、cargo-binutils 0.4.0、QEMU 11.0.2、仓内 RustSBI 0.4.1 |
| Rattle 与 AnTT | AVX2、Bazelisk 1.31.0（命令名 `bazel`）、Bazel 9.3.1。Rattle 自举需要 32 GiB 内存 |
| 可选现场检查 | 启用 Python 的 `gdb-multiarch`，可用 `GDB` 指定命令 |

## 文档

[构建与复现](docs/01-reproduction.md) · [双编译框架](docs/02-dual-build.md) · [内核规格](docs/03-specs.md) · [系统性质](docs/04-system.md) · [系统调用](docs/05-syscalls.md) · [资料索引](docs/06-sources.md)
