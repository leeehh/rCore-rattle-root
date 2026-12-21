# rCore 与 Rattle

在 RV64 上运行 rCore，用 Rattle 和 AnTT 验证同一份 Rust 内核逻辑。前两章已完成双编译和回归，下一章是多任务调度。

[项目交接与进度](docs/handoff.md) · [构建与复现](docs/01-reproduction.md) · [双编译框架](docs/02-dual-build.md) · [规格目录](docs/03-specs.md) · [系统性质](docs/04-system.md)

## 仓库布局

外层仓库管理 `docs/`、本页和两个 [Git 子模块](.gitmodules)的检出位置。

| 路径 | 内容 |
| --- | --- |
| [rCore/](rCore/) | `main` 维护公用工具，`chN` 保留章节参考实现，`chN-rattle` 开发并验证对应章节 |
| [rattle/](rattle/) | `rattle/rattle/` 提供编译器和程序逻辑，`rattle/antt/` 提供 AnTT |
| [docs/](docs/) | 运行步骤、契约与证明、回归结果、后续计划 |

## 快速开始

以下命令从外层 `rCore-Rattle/` 执行。首次克隆时可使用 `git clone --recurse-submodules <仓库地址>`。已有外层仓库时，先初始化子模块，再进入第一章。

```bash
git submodule update --init --recursive
git -C rCore switch main
git -C rCore switch ch1-rattle
make -C rCore/os run
make -C rCore/os verify
```

在 `rCore/os/` 内仍可直接运行 `make run`。使用 `make dual` 同时构建 RV64 内核并生成经过证明的 MIR，使用 `make check` 增加变异测试、宿主测试和 QEMU 回归。第二章需要本地 `ch2` 分支做差分回归。运行[准备脚本](docs/scripts/setup-user.sh)会在缺少 `rCore/user/` 时克隆用户程序，并按需应用 nightly 补丁。

```bash
git -C rCore switch ch2
git -C rCore switch ch2-rattle
./docs/scripts/setup-user.sh
make -C rCore/os run
make -C rCore/os check
```

切换章节会让外层 Git 显示 `rCore` 的提交位置已变化。日常章节提交在 `rCore/` 内完成。回到公用工具分支用 `git -C rCore switch main`，只在需要更新外层引用时提交子模块指针。

## 依赖环境与工具版本

| 环境 | 依赖与版本 |
| --- | --- |
| 宿主机 | x86_64 Linux、Git、GNU Make、GCC、rustup、Python 3、tar |
| Rust | `nightly-2026-08-15`，rustc 和 Cargo 均为 `1.99.0-nightly` |
| rCore | `riscv64gc-unknown-none-elf`、cargo-binutils 0.4.0、QEMU 11.0.2、仓内 RustSBI 0.4.1 |
| Rattle 与 AnTT | AVX2、Bazelisk 1.31.0（命令名 `bazel`）、Bazel 9.3.1。Rattle 自举需要 32 GiB 内存 |
| 可选现场检查 | 启用 Python 的 `gdb-multiarch`，可用 `GDB` 指定命令 |

首次构建编译器、准备用户程序和切换分支见[构建与复现](docs/01-reproduction.md)。各章的源码和证明入口见[资料索引](docs/06-sources.md)。
