# 01　构建与复现

[项目交接](handoff.md) · [双编译框架](02-dual-build.md) · [逐章规格](03-specs.md) · [源码索引](06-sources.md)

以下命令从外层 `rCore-Rattle/` 执行。已配置好的工作区可以直接跳到要运行的章节。进入 `rCore/os/` 后，`make -C rCore/os run` 简写为 `make run`，其他目标同理。

## 首次准备

### 子模块和分支

```bash
git submodule update --init --recursive
git -C rCore switch main
```

外层的 [Git 配置](../.gitmodules) 指向 `leeehh/rCore-rattle` 和 `anthropics/rattle`。子模块初始化后可能处于分离头指针状态。先切到 `rCore` 的本地 `main`，章节驱动需要通过 `git archive main:tools` 读取已提交的工具。首次切换到只有远程跟踪引用的分支时，Git 会从对应的 `origin/分支名` 建立本地分支。

日常切换章节只操作 `rCore`。外层 `git status` 会显示该子模块的提交位置变化。只改文档时用 `git add README.md docs/`，避免顺带更新子模块指针。章节修改保存在子模块自己的分支上。保存改动后，用 `git -C rCore switch main` 返回公用框架。若需要准确回到外层所记录的提交，用 `git submodule update --checkout -- rCore`。

### Rust、QEMU 和调试器

参考[依赖环境](../README.md)。以下命令使用 rustup、GCC、GNU Make 和 Python 3。建议把用户目录下的命令放在 PATH 前面。

```bash
mkdir -p "$HOME/.local/bin"
export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$PATH"
(
    cd rCore
    rustup target add riscv64gc-unknown-none-elf
    rustup component add rust-src llvm-tools-preview rustfmt clippy
    cargo install cargo-binutils --locked
)
```

`rCore/rust-toolchain.toml` 选择与 Rattle 配套的 `nightly-2026-08-15`。部署需要 `qemu-system-riscv64`，本机装在 `$HOME/.local/bin/`。QEMU 使用 `virt`、单 hart 和仓内的 `rCore/bootloader/rustsbi-qemu.bin`，无需单独构建 RustSBI。独立的现场检查用支持 Python 的 `gdb-multiarch`，可通过环境变量 `GDB` 指定其他命令。

### AnTT 和 Rattle

仅首次搭建验证环境时执行。使用支持 AVX2 的 x86-64 Linux，准备好可作为 `bazel` 调用的 Bazelisk。自举需要联网和较长编译时间，详见 [AnTT 构建说明](../rattle/antt/README.md)和 [Rattle 自举说明](../rattle/rattle/README.md)。

```bash
(
    set -e
    cd rattle/antt
    rustup target add x86_64-unknown-linux-musl
    cargo build --locked --release -p antt -p antt-core
    ./target/release/antt check lib
    install -m 755 target/release/antt "$HOME/.local/bin/antt"
)
(
    set -e
    cd rattle/rattle
    ./bootstrap.sh
    install -m 755 build/rattle "$HOME/.local/bin/rattle"
    bazel build //bazel:checked_linux_logic
)
```

验证驱动默认使用 PATH 中的 `rattle`，并在 `rattle/rattle/` 下查找程序逻辑。若已在其他位置构建，可将 `RATTLE_ROOT` 指向含 `bazel/` 的 Rattle 源码根目录。日常修改章节代码无需重复自举。公用标注转换器由驱动构建，开发转换器的单独测试命令见 [rCore 公用框架](https://github.com/leeehh/rCore-rattle/blob/main/README.md)。

## ch1　启动、清零与退出

```bash
git -C rCore switch ch1-rattle
make -C rCore/os run
make -C rCore/os run LOG=TRACE
make -C rCore/os verify
make -C rCore/os check
make -C rCore/os check-bss
```

本章不需要用户程序。RustSBI 将控制权交给 `0x80200000` 的 `_start`。入口汇编设置 64 KiB 启动栈后转入 `rust_main`。共享的 `kernel::boot::run` 先清零 `[sbss, ebss)`，再初始化日志并打印 `[kernel] Hello, world!`。默认只显示这条内核问候。TRACE 还依次打印 `.text`、`.rodata`、`.data`、启动栈和 `.bss` 的地址。

正常退出向 `0x100000` 写入一次 32 位的 `0x5555`。panic 路径先报告再写 `0x13333`。验证入口检查正常启动，独立性质检查 panic 路径。证明范围见 [C1.1 至 C1.3](03-specs.md)。

## ch2　批处理与 Trap

从本地 `ch2` 取参考内核做 QEMU 差分回归，所以第一次准备时需要先切到 `ch2`，然后切换到验证分支。

```bash
git -C rCore switch ch2
git -C rCore switch ch2-rattle
make -C rCore/os run
make -C rCore/os run LOG=TRACE
make -C rCore/os dual
make -C rCore/os check
make -C rCore/os check-bss
make -C rCore/os check-trap
```

默认 `CHAPTER=2 TEST=2 BASE=1`。内存充足时可用 `RCORE_CHECK_JOBS=4 make -C rCore/os check` 并行检查第二章的反例。当前默认应用按文件名依次为 `ch2b_bad_address`、`ch2b_bad_instructions`、`ch2b_bad_register`、`ch2b_hello_world`、`ch2b_power_3`、`ch2b_power_5`、`ch2b_power_7`。

1. `os/build.rs` 从 `user/build/bin/` 取 0 至 16 个二进制，每项大小为 1 至 `0x20000` 字节。在 `os/src/link_app.S` 写出数量、`n + 1` 个镜像边界、填充和镜像。链接脚本还要求 `ekernel ≤ 0x80400000`，内核和全部嵌入镜像必须一起放在装载窗口之前。
2. `boot::run` 完成启动输出后安装 Trap 向量并读取应用表。`Batch::dispatch` 选择下一项。装载时清空 `[0x80400000, 0x80420000)`，复制镜像并执行 `fence.i`。用户栈和 Trap 内核栈各 8 KiB，初始现场占 34 个机器字。
3. `__restore` 进入用户态。发生 Trap 后，汇编保存现场，`trap_handler` 调用共享的 `Batch::on_trap`。成功的 write 返回原应用，仅更新 `sepc` 和 `a0`。exit 或指定异常推进到下一个应用，耗尽后正常关机。未知调用等致命错误进入 panic。
4. 验证入口 `main.rt` 到首次交接为止。后续执行通过函数契约、组合场景和 AnTT 迁移定理检查。证明分解见 [C2.1 至 C2.4](03-specs.md)、[应用状态迁移](04-system.md)和[系统调用](05-syscalls.md)。

## ch3　多道程序与分时多任务

第三章的 QEMU 差分回归优先读取本地 `ch3`，也可以读取 `origin/ch3`。回归使用 `fdtget` 读取 QEMU 设备树的时基。Debian 和 Ubuntu 由 `device-tree-compiler` 提供该命令。

```bash
git -C rCore switch ch3-rattle
make -C rCore/os run
make -C rCore/os run LOG=TRACE
make -C rCore/os run BASE=2
make -C rCore/os dual
make -C rCore/os check
make -C rCore/os check-bss
make -C rCore/os check-trap
```

默认 `CHAPTER=3 TEST=3 BASE=1`。运行与调试时关注以下三个位置。

1. **首次进入用户态。** `os/build.rs` 按名称排列用户镜像，接受 1 至 16 项。它检查每个二进制与 ELF 的入口、可装载段和含 BSS 的内存范围。槽从 `0x80400000` 开始，间隔 `0x20000`。共享内核清零各槽，复制有效镜像，最后执行一次 `fence.i`。全部 16 个现场均初始化，只有有效前缀参与调度。任务 0 经 `__switch`、`__restore` 和 `sret` 首启。
2. **让出和抢占。** `yield` 和时钟中断走轮转路径。让出任务重新得到执行权后才把用户返回值设为零，抢占保留用户帧。只剩一个任务时允许切回自身。对照两个内核时按任务检查输出与退出，允许跨任务交错和时钟事件次数变化。
3. **最终退出。** 参考内核在全部应用完成时触发 `All applications completed!`。验证分支保留该 panic，输出诊断信息后通过 SBI 的 SRST 扩展请求关机。检查正常完成时要同时核对最后的消息和此前任务的执行结果，单靠 QEMU 退出码无法区分不同 panic。

`make verify` 输出 `os/target/verification/verified/ch3.mir`。`make check` 使用同一组用户二进制运行两个内核。基础集对照每个应用内的非时钟 Trap 地址和原因序列，扩展集 `BASE=2` 另检查 sleep 和 trace。额外的双任务用例让双方各写一个标志后等待对方，双方均不主动让出，必须经时钟抢占才能继续。边界用例覆盖满表、单任务自切换、错误调用与非法镜像。

独立的 `make check-trap` 在汇编边界观察装载窗口、寄存器、Trap 帧、内核续点和实际 SBI 参数。模型、定理及适用范围见 [C3.1 至 C3.5](03-specs.md)、[S2 唯一执行权](04-system.md)和[系统调用](05-syscalls.md)。

## 第三章回归记录

在 `ch3-rattle` 工作目录运行默认 release 构建和验证。另用独立目录的源码副本运行 `make -C os run MODE=debug`，10 个基础应用也走到预期的完成 panic。部署与证明均使用本机已有的工具和 Cargo 缓存。

| 检查 | 结果 |
| --- | --- |
| `make mir` 与 `make dual` | 前端、RV64 构建和正式证明均通过。正式产物为 `verified/ch3.mir`，没有附加公理文件 |
| `make check RCORE_CHECK_JOBS=8` | 33 个共享 Rust 变异和 5 个平台模型变异全部在指定目标被拒绝。14 个宿主测试通过，含 1,966,082 种调度输入 |
| QEMU 对照 | 10 个基础应用在关闭日志和 TRACE 下与 `ch3` 对照通过。13 个扩展应用通过。无 yield 抢占、单任务自切换、16 槽满表、非法镜像及错误调用均符合预期 |
| `make check-bss` | 日志初始化前 385,024 字节 BSS 清零，前后保护区不变 |
| `make check-trap` | 一次观测中有 10 个镜像、40 次内核现场切换、82 次 write、15 次延后返回的 yield、15 次定时中断、3 次异常和 7 次 exit，最后发出 SRST |

BSS 大小随构建变化。时钟中断次数与总切换次数也会随运行变化。检查按每次中断、切换和恢复的实际关系判定结果。

## 前两章回归记录

以下结果来自独立克隆的工作区。子模块和外部用户程序取自本机仓库。复用了现有编译器、程序逻辑和 Cargo 缓存。两章均运行了 `make run`、`make check` 和 `make check-bss`，第二章另运行 `make check-trap`。

| 检查 | 第一章 | 第二章 |
| --- | --- | --- |
| 正式验证 | 生成 `verified/ch1.mir` | 生成 `verified/ch2.mir` |
| 变异检查 | 19 项均在预期目标被拒绝 | 37 项均在预期目标被拒绝 |
| 宿主测试 | 6 项通过 | 11 项通过，包含 1,440 组 Trap 现场 |
| QEMU | 五个日志级别、未知值和关闭日志均符合 ELF。注入 panic 后退出码为 1 | 默认和 TRACE 均与 `ch2` 的应用输出、Trap 和退出命令相符。空批次、16 项、非法数量和大小、未知调用 124 的处理符合预期 |
| GDB | 日志初始化前 4,096 字节 BSS 已清零，两侧保护区不变 | 20,480 字节 BSS 清零且两侧保护区不变。7 次装载与初始现场、3 次异常、61 次 write 返回和 4 次 exit，结束后没有再次恢复现场 |

`make check` 包含正式验证、变异检查、宿主测试和 QEMU 回归。GDB 目标单独运行。正式产物在 `rCore/os/target/verification/verified/`。BSS 大小和事件次数对应本次构建和输入。任意合法输入上的结论以共享代码的前置条件和 HAL 契约为准。

## ch4　Sv39 地址空间

```bash
git -C rCore switch ch4-rattle
make -C rCore/os run
make -C rCore/os run BASE=4
make -C rCore/os run BASE=2
make -C rCore/os dual
make -C rCore/os check RCORE_CHECK_JOBS=8
make -C rCore/os check-bss
make -C rCore/os check-trap
```

默认 `CHAPTER=4 TEST=4 BASE=1`，11 个基础应用。`BASE=4` 只跑本章 8 个，`BASE=2` 共 21 个。以 `remap_test passed!` 和最终 `All applications completed!` 为运行检查点，部分应用会故意产生用户态异常。

| 检查 | 本次结果 |
| --- | --- |
| 双编译 | `make mir`、`make dual` 通过，正式输出为 `os/target/verification/verified/ch4.mir`。 |
| 反例和宿主 | 38 个错误实现均在指定证明目标被拒绝，27 项宿主测试通过。 |
| QEMU | 从 `ch4` 或 `origin/ch4` 取得参考实现，以完全相同的用户 ELF 对照三组结果，8 项组还检查 TRACE。临时用户副本另跑 `rv64_buffer.rs`，覆盖跨页写回、拒绝、单任务让出与帧复用。 |
| GDB | 清零窗口和两侧保护区正确。实际交接覆盖三个用户根，核对共享跳板、私有 Trap 页、寄存器与内核栈保护页。 |

地址模型、证明前提及与参考实现的变化见[第四章说明](07-ch4-design.md)。

## ch5　进程和调度

```bash
git -C rCore switch ch5-rattle
./rCore/scripts/setup-user.sh
make -C rCore/os mir
make -C rCore/os dual
make -C rCore/os check RCORE_CHECK_JOBS=8
make -C rCore/os check-bss
make -C rCore/os check-trap
make -C rCore/os run
```

默认 `CHAPTER=5 TEST=5 BASE=1`。进入 `>> ` 提示符后，输入 `ch5b_forktest_simple`，核对子进程退出码 100、命令退出码 0 和提示符再次出现。还可运行 `ch5b_usertest`。按 `Ctrl+A` 再按 `x` 退出 QEMU。用 `make -C rCore/os run BASE=2` 启动扩展组后可输入 `ch5_spawn1`、`ch5_stride`、`ch5_usertest`。正常 shell 驻留，PID 0 退出时保留完成 panic。

| 项目 | 实测结果 |
| --- | --- |
| 双编译 | `make mir`、`make dual` 通过，正式产物为 `os/target/verification/verified/ch5.mir`。 |
| 变异与宿主 | 55 项变异在预期证明目标被拒绝，38 项 Rust 测试通过。 |
| QEMU 对照 | 从 `ch5` 或 `origin/ch5` 提取参考内核。两次分别内嵌同一组 19 和 43 个 ELF。基础组 7 条命令、扩展组 5 条命令与参考结果一致，含 30 个孤儿的回收。 |
| 额外 RV64 用例 | 临时加入 `rv64_process.rs` 与 `rv64_image.rs`，核对复制隔离、跨页读写、写回失败与重试、PID 复用、耗尽后再次映射和 exec 堆重置。 |
| GDB | 本次观察到 33,558,528 字节 BSS 清零且相邻保护区未变。记录 9 次 Trap 进入、7 次 idle 交接、3 个用户根。核对跳板、动态栈及 exec 的 Trap 页替换。 |

详细的硬件模型、参考行为和有意调整见[第五章说明](08-ch5-design.md)。

## ch6　easy-fs 与文件描述符

```bash
git -C rCore switch ch6-rattle
./rCore/scripts/setup-user.sh
make -C rCore/os mir
make -C rCore/os dual
make -C rCore/os check RCORE_CHECK_JOBS=8
make -C rCore/os check-bss
make -C rCore/os check-trap
make -C rCore/os check-block
make -C rCore/os run
```

默认 `CHAPTER=6 TEST=6 BASE=1`。`make run` 通过 `easy-fs-fuse` 重新打包 `user/target/riscv64gc-unknown-none-elf/release/fs.img`，QEMU 将它挂为 VirtIO 块设备。到 `>> ` 提示符后先运行 `ch6b_filetest_simple`，再运行 `ch6b_cat`，应读出 `Hello, world!`。扩展组用 `make -C rCore/os run BASE=2`，已在同一 shell 依次运行 `ch6_file0` 至 `ch6_file3`，全部返回 0。验证跨命令的文件状态时保持同一会话，按 `Ctrl+A` 再按 `x` 退出。

| 项目 | 实测结果 |
| --- | --- |
| 正式验证 | `make verify` 输出 `os/target/verification/verified/ch6.mir`。95 项变异在预期证明目标被拒绝，60 项宿主 Rust 测试通过。`make check` 还单独运行 `easy-fs` 和 `easy-fs-fuse` 的测试。 |
| QEMU 对照 | `verification/qemu.py` 在临时目录构建 `ch6` 或 `origin/ch6` 与当前内核。每组用同一份新镜像的独立可写副本。基础组核对 24 个 ELF 的目录清单、5 条命令和 13 个子进程退出码。扩展组分别为 53、7 和 27，包含连续两次 `ch6_file0` 及 `ch6_file1/2/3`、`ch6_usertest`。两组均与参考结果一致。 |
| 额外 RV64 用例 | 在临时用户仓库加入 `rv64_process`、`rv64_image`、`rv64_files`、`rv64_child`，单独打包运行。检查截断 ELF 被拒绝、跨页缓冲、偏移共享、旧句柄失效及 284 块不同数据的写读和删除。前后 inode 和数据位图逐字节相同。 |
| GDB | 本次 33,574,912 字节 BSS 清零，两侧保护区保持。观察 9 次 Trap 进入、7 次 idle 交接，核对 3 个用户根、内核栈和设备映射。`check-block` 用私有镜像观察超级块读和文件写，核对描述符、完成序号、状态与 512 字节数据。 |

`make check` 的 QEMU 回归也可单独执行 `python3 -B rCore/verification/qemu.py`。证明假设、实现差异和实测范围见[第六章说明](09-ch6-design.md)。

## ch7　进程间通信与信号

```bash
git -C rCore switch ch7-rattle
./rCore/scripts/setup-user.sh
make -C rCore/os run
```

在 `>> ` 提示符下依次输入以下命令。通过 `Ctrl+A` 再按 `x` 退出 QEMU。

```text
ch7b_pipetest
ch7b_pipe_large_test
ch2b_hello_world > audit7
ch7b_cat audit7
ch7b_sig_tests
ch7b_usertest
```

默认 `CHAPTER=7 TEST=7 BASE=1`。首次进入本章时，即使已准备好前六章的 `user/`，也应重新执行脚本。它会用 `scripts/user-ch7.patch` 将 `kernel_sig_test_ignore` 传给 `kill` 的参数修正为 19，保留传给 `sigprocmask` 的掩码。补丁还为跨进程信号测试加上就绪通知和投递确认，避免子进程提前退出。第二次执行会跳过已应用的补丁。

```bash
make -C rCore/os mir
make -C rCore/os verify
make -C rCore/os check RCORE_CHECK_JOBS=8
make -C rCore/os check-bss check-trap check-block check-signal
make -C rCore/os check-pipe
```

| 检查 | 结果与判定 |
| --- | --- |
| 双编译 | `verified/ch7.mir` 无额外公理。106 项变异检查，74 项宿主测试，另含 easy-fs 与打包器的测试。 |
| QEMU 差分 | 本地 `ch7` 或 `origin/ch7` 与当前内核共用同一组用户程序，分开写磁盘副本。基础镜像含 35 个 ELF，执行 13 条命令。扩展镜像含 65 个 ELF，执行 12 条命令。逐项核对子进程退出状态，故意访存错误的程序预期为 `-11`。 |
| 管道压力测试 | `check-pipe` 使用单独的基础镜像，运行 1000 轮 `ch7b_pipe_large_test`，逐轮检查完成标志和双方的字节和。 |
| 临时探针 | 复测进程与文件，另检查跨页参数、重定向、97 字节管道字节序、EOF、屏蔽、延后投递、SIGILL、僵尸进程与 PID 复用。 |
| GDB | 在启动、Trap 与块设备检查之外，`check-signal` 观察 SIGUSR1 处理函数接收编号 10。返回时验证 `a0 = 1024`、原 ECALL 的下一条 PC、37 个现场字与用户页表。 |

`ch7_usertest` 的扩展列表为空，因此回归仍检查 `ch6_usertest` 的 27 个和 `ch7b_usertest` 的 16 个子进程。详细范围见[第七章](10-ch7-design.md)。

## ch8　线程与同步

```bash
git -C rCore switch ch8-rattle
./rCore/scripts/setup-user.sh
make -C rCore/os run
```

默认 `CHAPTER=8 TEST=8 BASE=1`，在 `rCore/os/` 内直接执行 `make run`。`ch8b_initproc` 启动 `ch7b_user_shell`。在 `>> ` 提示符下输入以下命令，按 `Ctrl+A` 再按 `x` 退出 QEMU。

```text
ch8b_threads_arg
ch8b_sync_sem
ch8b_test_condvar
ch8b_usertest
```

用 `make -C rCore/os run BASE=2` 重新打包扩展组，再输入 `ch8_deadlock_mutex1`、`ch8_deadlock_sem1`、`ch8_deadlock_sem2` 和 `ch8_usertest`。`ch8_deadlock_sem1` 会在检测器拒绝请求时打印 `failed!`，预期最后出现 `deadlock test semaphore 1 OK!`，进程退出码为 0。

`ch8-rattle` 从 `user/build/app/` 打包本章筛选的应用，参考分支 `ch8` 的原始 Makefile 则从 `user/src/bin/` 取文件。第八章的 128 字节 inode 使用 28 个直接块指针，第七章使用 27 个并保留链接计数。切章后由 `make run` 按本章布局重新构建磁盘镜像。

线程 FIFO 取代进程 stride 调度。`kill` 的第二参数改为掩码。`sigaction`、`sigprocmask`、`sigreturn` 和 `sbrk` 已移出分发表，`set_priority`、`mmap`、`munmap`、`spawn`、`fstat`、`linkat` 和 `unlinkat` 固定返回 `-1`。详见[章节分发表](05-syscalls.md)。

```bash
make -C rCore/os mir
make -C rCore/os dual
make -C rCore/os check RCORE_CHECK_JOBS=8
make -C rCore/os check-bss check-trap check-block
make -C rCore/os check-pipe
```

| 检查 | 内容与判定 |
| --- | --- |
| 正式验证与反例 | `make verify` 输出 `os/target/verification/verified/ch8.mir`。`make check` 另含 110 项反例、宿主 Rust 测试、easy-fs 和打包器测试，以及 QEMU 回归。 |
| QEMU 差分 | `verification/qemu.py` 从 `ch8` 或 `origin/ch8` 提取参考内核。两个内核分别使用相同镜像的可写副本。基础组 50 个 ELF、12 条 shell 命令，`ch8b_usertest` 核对 20 个子进程。扩展组 84 个 ELF、4 条命令，`ch8_usertest` 核对 23 个子进程。两组均按程序名和退出码逐项核对。 |
| 额外 RV64 用例 | 临时加入 `rv64_ipc`、`rv64_sync`、`rv64_hold` 和 `rv64_threads`，检查参数与管道、检测器拒后重试、在途写端引用、TID 复用与定时取消。另在 `ch8-rattle` 单独运行 `rv64_threads blocked` 和 `rv64_hold cancel`，检查主线程退出时的阻塞线程回收和在途写端释放后的 EOF。 |
| 独立检查 | `check-trap` 在 `ch8b_threads_arg` 创建线程时对照 TID 0 和 1 的用户页表、`sscratch`、Trap 物理页、栈和恢复寄存器。`check-bss`、`check-block` 分别检查清零和块设备。`check-pipe` 用独立镜像核对 1000 轮管道传输。 |

可用 `python3 -B rCore/verification/qemu.py` 单独运行差分与 RV64 用例。模型假设、参考行为及回收差异见[第八章说明](11-ch8-design.md)。

## ch9　中断、设备与网络

使用分支内的 `user-ch9/`。无需准备外部 `user/`。交互启动使用 QEMU virt、VirtIO 和用户模式网络，预留宿主 UDP 6200、TCP 6201。无窗口模式使用串口，即使不打开图形窗口也会初始化 GPU。

```bash
git -C rCore switch ch9-rattle
make -C rCore/os run
make -C rCore/os run TEST=1
make -C rCore/os run GUI=on
```

三条启动命令分别执行。默认进入 `>> ` 提示符，可输入 `hello_world`。`TEST=1` 启动用户测试并在完成后关机。图形模式需要桌面会话。已缓存工具和依赖时可追加 `OFFLINE=1`。

```bash
make -C rCore/os dual
make -C rCore/os check
make -C rCore/os check-bss check-trap check-block
```

| 检查 | 复现结果 |
| --- | --- |
| 正式验证 | `make verify` 生成非空的 `os/target/verification/verified/ch9.mir`，无额外公理。`make mir` 只生成前端产物。 |
| `check-host` | 拒绝 57 项变异，35 项共享 Rust 测试和打包器的 `efs_test` 通过。 |
| `check-qemu` | 两个内核核对同一份 59 项应用清单。按顺序检查 43 次用户测试，34 次正常退出，9 次返回预期负值。`sleep_simple` 在清单中出现两次。 |
| 交互设备 | QMP 注入键盘和鼠标事件，比较输入次序与 1280×800 全帧。UDP 往返使用本地 26099 端口，HTTP 检查 `/` 和 `/close`，使用动态本地端口。 |
| GDB | 核对 BSS 两侧哨兵、用户态和内核态两种保存帧、内核时钟与外部中断返回，以及异步读写的描述符、token、状态和数据。 |

`check-qemu` 从本地 `ch9` 或 `origin/ch9` 导出参考内核。默认 shell 和测试入口分别打包为 32 MiB 镜像，两边使用相同起点的独立可写副本。只运行交互设备检查可执行 `python3 -B rCore/verification/qemu.py --devices-only`。详见[中断与设备设计](12-ch9-design.md)。

每章按[记录模板](templates/evidence.md)整理真实调用、证明目标、场景与缺口。文件系统测试注明镜像起点和是否在同一会话运行。缺少应用或设备时，单独记录未运行的场景。
