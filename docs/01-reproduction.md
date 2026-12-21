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
```

第 2 至 8 章共用独立的 `rCore/user/`。在外层仓库运行[用户程序准备脚本](scripts/setup-user.sh)，可重复执行。

```bash
./docs/scripts/setup-user.sh
```

- 缺少 `user/` 时，从 [LearningOS/rCore-Tutorial-Test](https://github.com/LearningOS/rCore-Tutorial-Test) 克隆到 `rCore/user/`。已有仓库时直接使用本地源码，跳过拉取。
- 优先读取当前章节的 `scripts/user-nightly.patch`。在 `main` 等没有补丁文件的分支，依次从本地 `ch2-rattle` 和 `origin/ch2-rattle` 读取，无需切换分支。
- 已打补丁时跳过。遇到冲突、同名普通目录或符号链接时停止并保留现场。脚本不提交、不重置。补丁在新克隆的用户仓库里表现为未提交改动，`rCore` 忽略整个 `user/`。

补丁更新 `rust-toolchain.toml` 的 nightly 和 RV64 目标，调整用户库的 panic 消息、打印宏、BSS 与堆指针写法，并适配第 7、8 章的函数地址转换、可变静态变量访问和裸汇编。保留 panic 处理。第二章 7 个应用的源文件和测试断言没有改动。

随后可以独立运行、验证和调试内核。

```bash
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

## 前两章回归记录

以下结果来自独立克隆的工作区。子模块和外部用户程序取自本机仓库，用户程序从未打补丁的来源重新应用补丁。复用了现有编译器、程序逻辑和 Cargo 缓存。两章均运行了 `make run`、`make check` 和 `make check-bss`，第二章另运行 `make check-trap`。

| 检查 | 第一章 | 第二章 |
| --- | --- | --- |
| 正式验证 | 生成 `verified/ch1.mir` | 生成 `verified/ch2.mir` |
| 变异检查 | 19 项均在预期目标被拒绝 | 37 项均在预期目标被拒绝 |
| 宿主测试 | 6 项通过 | 11 项通过，包含 1,440 组 Trap 现场 |
| QEMU | 五个日志级别、未知值和关闭日志均符合 ELF。注入 panic 后退出码为 1 | 默认和 TRACE 均与 `ch2` 的应用输出、Trap 和退出命令相符。空批次、16 项、非法数量和大小、未知调用 124 的处理符合预期 |
| GDB | 日志初始化前 4,096 字节 BSS 已清零，两侧保护区不变 | 20,480 字节 BSS 清零且两侧保护区不变。7 次装载与初始现场、3 次异常、61 次 write 返回和 4 次 exit，结束后没有再次恢复现场 |

`make check` 包含正式验证、变异检查、宿主测试和 QEMU 回归。GDB 目标单独运行。正式产物在 `rCore/os/target/verification/verified/`。BSS 大小和事件次数对应本次构建和输入。任意合法输入上的结论以共享代码的前置条件和 HAL 契约为准。

## 后续章节计划

以下是参考分支的实现要点与候选检查。第 3 至 9 章尚未完成双编译验证。运行参考实现时使用对应的 `chN` 分支，在 `chN-rattle` 上开发。第 3 章例如可在切换到 `ch3` 后执行 `make -C rCore/os run CHAPTER=3 TEST=3 BASE=1`。各章实际装入的应用以当次构建为准。

### ch3　多道程序与分时多任务

参考文件　`os/src/loader.rs`、`os/src/task/mod.rs`、`os/src/syscall/mod.rs`

- **变化**　应用同时驻留在按 `0x20000` 分隔的槽。初始化堆、Trap、应用与时钟，任务 0 首启。yield、时钟抢占、退出由任务状态机决定后继，再由汇编交接。保存栈和寄存器的动作独立验证或暂信。
- **实际语义**　参考实现初始化全部 16 个槽为 Ready，只有前 `num_app` 个参与选择。循环从当前项之后开始，最后可回选自己。计数先于分发，查询自身包含本次调用。trace 的裸地址 volatile 访问留在边界。
- **验收**　跟踪 yield、定时抢占、退出再调度和按任务计数。若镜像包含 `ch3b_yield0/1/2`，比较每任务顺序与切换合法性。不要固定时钟造成的全局输出交错。无 Ready 时原版以特定的 `All applications completed!` panic 收尾，仅在所有有效任务结束后视为预期。debug 下注意 64 KiB 启动栈与大计数表。
- **先证明**　C3.1–C3.5。首个跨模块证明建议选调度决策 → 状态提交 → 上下文交接请求。

### ch4　Sv39 地址空间

参考文件　`os/src/mm/frame_allocator.rs`、`os/src/mm/page_table.rs`、`os/src/mm/memory_set.rs`

- **新增**　4 KiB 帧、三级页表、内核与进程地址空间、ELF 段、trampoline 和 Trap 上下文。将纯地址计算、权限判定、页帧账本与真正加载页表的动作拆开。
- **失败语义**　`translate` 能找到叶槽并不表示 V 有效。`translate_user` 另查规范地址、V/U 和所需权限。`MemorySet::push` 在失败时仍登记段并允许部分映射留下，故不能给整个 `mmap` 声明“失败不改状态”。完整逻辑段的取消映射也有自己的匹配条件。
- **验收**　观察 `remap_test`、`ch4_mmap0` 与 `ch4_mmap1` 的权限差异、`ch4_unmap` 与 `ch4_unmap2`、`ch4b_sbrk` 收缩后访问、`ch4_trace1`。收集 VPN、PTE、PPN、页内偏移与故障原因。无就绪任务的完成路径沿用本章源码。
- **先证明**　C4.1–C4.7。按地址拆解 → 帧账本 → 权限检查 → 单页映射 → 跨页访问与回收推进。

### ch5　进程和调度

参考文件　`os/src/task/task.rs`、`os/src/syscall/process.rs`、`os/src/mm/memory_set.rs`

- **变化**　ELF 按名查找，引入 `ch5b_initproc`、shell、父子树、进程生命周期、idle 中转和 stride 选择。用户返回值由系统调用层及 Trap 层最终写回。ch4 的 trace 分发不再保留。
- **验收**　从 shell 运行实际存在的 `ch5b_forktest_simple`、`ch5_spawn1`、`ch5_stride`、`ch5b_exit`、`ch5b_forktree`。记录创建 PID、父子返回、等待对象和退出码，观察孤儿移交。不要把 shell 可用当成回收正确。
- **特别核对**　`exec` 的镜像切换与已有堆边界分别审计。本章 `mmap` 失败会撤销本次已装叶项，不能推导中间页表等所有内部状态不变。stride 选择最小值，整数步长可能为零。
- **先证明**　C5.1–C5.6。有限步决策与无饥饿分开处理。

### ch6　easy-fs 与文件描述符

参考文件　`easy-fs/src/layout.rs`、`easy-fs/src/vfs.rs`、`os/src/fs/inode.rs`

- **变化**　应用由文件系统镜像提供，接入块缓存、位图、目录、inode、打开文件和 FD 表。区分文件身份、硬链接数、打开对象偏移和文件描述符。启动需要镜像内的 `ch6b_initproc`。
- **验收**　在同一 QEMU 会话运行两次 `ch6_file0`，观察 CREATE 对已有文件的清空。再检查 `ch6_file1/2/3` 涉及的属性、硬链接和大文件索引块。分别记录新建打开对象与 fork 共享对象的偏移效果。最后一次 unlink 立即回收，若仍保留旧句柄须记录风险。
- **先证明**　C6.1–C6.5。先给理想块设备与无故障执行写契约，单列设备、掉电、并发与故障恢复的缺口。

### ch7　进程间通信

参考文件　`os/src/fs/pipe.rs`、`os/src/syscall/fs.rs`、`os/src/syscall/process.rs`

- **变化**　32 字节环形缓冲、读写端、fork 与 dup 共享、重定向及信号路径。`ch7b_initproc` 由镜像启动。管道满写或空读且存在写者时释放借用并让出 CPU。最后写端消失且数据读尽才能按 EOF 返回。
- **验收**　运行 `ch7b_pipetest` 和 `ch7b_pipe_large_test`，核实关闭时的残余读取、跨轮环绕和字节守恒。执行 `ch2b_hello_world > audit7` 后用 `ch7b_cat audit7` 读取，确认 FD 1 重绑定。信号另采屏蔽、待处理与恢复事件。
- **先证明**　C7.1–C7.5。源码在检查请求长度前可能先等待，零长操作不可先验承诺立即完成。没有读端时不擅自加入 EPIPE。正长度请求的安全性可先于完成性证明。

### ch8　内核线程与同步

参考文件　`os/src/task/manager.rs`、`os/src/syscall/sync.rs`、`os/src/sync/deadlock.rs`

- **变化**　以进程保存共享资源，线程作为调度单位，FIFO 取代 stride。增加等待、定时唤醒、两类互斥、信号量、条件变量和可选的资源检测。`kill` 的第二参数按位图解释。须按 [本章分发表](05-syscalls.md) 处理消失与固定失败的功能。
- **先检查启动**　`ch8:os/Makefile` 打包源目录改为 `../user/src/bin/`，第 6、7 章用 `../user/build/app/`。先核实镜像含 `ch8b_initproc`。普通运行中写有 `-M 128m`，调试入口为 `-m 128M`。在同版 QEMU 上先复现原命令并记录诊断，若确实不兼容，单列启动参数修正与前后结果，保留只读原版。
- **验收**　先保持检测默认关闭，跟踪 `ch8b_test_condvar`、`ch8b_sync_sem`、`ch8b_race_adder_mutex_spin`、`ch8b_phil_din_mutex`。另开检测开启场景，观察安全申请、被拒申请及拒后状态。不要把一种资源的判定扩大为全系统无死锁。
- **先证明**　C8.1–C8.7。单核仍需证明或假设解锁到入队间没有会丢通知的干扰。记录线程退出、等待者恢复与实际释放的先后。

### ch9　设备与网络

- **环境**　使用分支内的 `user-ch9/`。QEMU 需要 VirtIO 和用户模式网络，预留 UDP 6200、TCP 6201。用户测试用 `make -C rCore/os run TEST=1`，图形入口用 `make -C rCore/os run GUI=on`。
- **待梳理**　先确定设备、驱动、中断、网络和用户交互的边界，再补充规格。现有 42 项局部规格覆盖第 1 至 8 章。

每章按[记录模板](templates/evidence.md)整理真实调用、证明目标、场景与缺口。文件系统测试注明镜像起点和是否在同一会话运行。缺少应用或设备时，单独记录未运行的场景。
