# 10　第七章进程间通信与信号

[交接说明](handoff.md) · [C7.1 至 C7.5](03-specs.md) · [系统性质 S6、S7](04-system.md) · [第六章](09-ch6-design.md)

`ch7-rattle` 复用第六章的双编译框架，以 `ch7` 为运行基线。在 `rCore/os/` 下用 `make run` 启动，`make verify` 输出 `target/verification/verified/ch7.mir`。源码路径相对 `rCore/`。运行步骤见[构建与复现](01-reproduction.md)。

## 1　改动范围

从 `ch6` 到 `ch7` 共改动 28 个文件，增加 823 行，删除 156 行。系统调用从 19 个增至 25 个，仍由 `a7` 传编号、`a0…a3` 传参数。同时修改了 `exec` 的参数和返回语义。

| 接口 | 参考实现 | 共享逻辑覆盖的行为 |
| --- | --- | --- |
| `dup(24)`、`pipe(59)` | `os/src/syscall/fs.rs`、`os/src/fs/pipe.rs` | 分配最小空闲 FD、共享端点、传输字节、让出与 EOF |
| `exec(221)` | `os/src/syscall/process.rs`、`os/src/task/task.rs` | 从旧地址空间取出参数，构造新用户栈，传递 `argc/argv` |
| `kill(129)`、`sigaction(134)`、`sigprocmask(135)` | `os/src/task/{manager,signal,action}.rs`、`os/src/syscall/process.rs` | 按 PID 找到活进程、排队、屏蔽、安装处理动作 |
| `sigreturn(139)` 和所有返回用户态的路径 | `os/src/task/mod.rs`、`os/src/trap/mod.rs` | 处理故障、停止与继续、保存现场、投递、恢复或退出 |

硬件沿用第六章的单 hart、时钟、Sv39、跳板页、VirtIO MMIO 和 DMA。没有新增设备、CSR、页表格式或汇编入口。管道驻留在内核内存，进程信号由内核维护。本章扩展了用户栈、调度让出与恢复，以及 `sret` 前选中的现场。easy-fs 磁盘格式不变，参考代码把块缓存数组换成了 `Vec<u8>`，本章保留第六章已有的对齐约束与块设备证明。

## 2　从启动到返回用户态

```text
main.rs / main.rt → boot::run → mount → ch7b_initproc → start
RV64 用户态 → shell → fork → [open → close → dup → close] → exec(path, argv)
                       │
                       └─ ECALL / 访存故障 / 非法指令 / 时钟中断
                          ├─ ECALL 先把 sepc 加 4，执行系统调用，重取现场并写 a0
                          ├─ 故障置 SIGSEGV 或 SIGILL，保留故障 PC
                          └─ 时钟重设定时器，让出后恢复
                                     ↓
                      扫描 pending → 处理 STOP / CONT 或准备用户处理函数
                                     ↓
                      检查剩余致命信号 → 退出或 __restore → sret
```

`verification/main.rt` 继续与部署入口共享启动流程。后续 Trap 通过共享函数契约、`verification/properties/` 的组合调用和 AnTT 的有限迁移关系覆盖。S6 沿 `IoSystem.Run` 组合文件与进程轨迹，S7 沿 `Signal.During` 组合信号和进程轨迹。二者都投影到 `System.Trace`。

### exec 与重定向

- `ch7b_user_shell` 在子进程中通过 `<` 和 `>` 替换 FD 0 或 1。`ch7b_cat` 从 `argv[1]` 打开文件。shell 没有实现 `|`，管道由应用直接调用 `pipe` 创建。
- `exec` 在旧地址空间读取以空指针结尾的指针数组，逐一读取以 NUL 结尾的字符串。`os/src/kernel/argv.rs` 检查每页的用户读权限、地址运算、终止符和总长度。全部参数与镜像准备成功后再切换地址空间，失败保留原镜像和 FD。
- 新栈大小 8192 字节。记原栈顶为 `top`，则 `argv = top - 8 × (argc + 1)`，末指针为零。字符串逐个向下放置，`sp` 按参考实现向下对齐到 8 字节。`base_size`、`heap_bottom`、`program_brk` 保持为 `top`。入口 `a0 = argc`、`a1 = argv`，系统调用成功也返回 `argc`，防止 Trap 的统一写回覆盖参数。
- `verification/proofs/Argv.antt` 证明首个空指针唯一确定 `argc`、指针槽落在正确范围、逐字节复制保留 NUL。`os/src/kernel/process.rs::exec` 与 `os/src/hal/process.rs::Exec` 分开约束堆底与 `sp`。`verification/rv64_process.rs` 覆盖空指针数组与无效向量地址。`spawn` 仍按无参数新建进程。

## 3　管道和 FD 的证明

| 目标 | 关键状态和约束 |
| --- | --- |
| C7.1 环形缓冲 | 容量 32。共享实现记录 `head` 和 `used`，用 0 和 32 区分空与满。每一步保持索引合法、可读量加可写量等于 32，回绕后仍按 FIFO 取出。 |
| C7.2 等待、短读与 EOF | 正长度读尽量读满。空且仍有写端，或写遇满时，释放借用并让出，恢复后从原进度继续。无写端且已读空时返回本次已读量，没读到字节才返回 0。 |
| C7.3 端点生命周期 | `pipe` 依次分配不同的读、写 FD，先检查输出两个 `usize` 的 16 字节范围可写。`dup` 与 `fork` 共享对象，`exec` 保留 FD，`close` 释放一份引用，退出时清空 FD，`spawn` 独立初始化。 |

S6 按管道身份记录累计入环字节 `W`、累计出环字节 `R` 和当前队列 `Q`，证明 `W = R ++ Q` 且 `length(Q) ≤ 32`。交错顺序以每次入环、出环为准。写端存活需计入在途系统调用及其他进程持有的强引用，排除环内的 `Weak`。最后一个写端释放后仍须读完余量。

`os/src/kernel/fs/pipe.rs` 的 `admit` 检查方向和用户范围，`step` 在每个字节上重新翻译地址并返回进度。`os/src/platform/syscall/fs.rs` 在 `WAIT` 时释放互斥借用、让出 CPU，恢复后继续调用 `step`。`verification/platform/fs/pipe.rt` 给出环内 32 个字节的模型。`verification/properties/pipe.rt` 组合检查跨页写回、重定向与短读。

`verification/proofs/Pipe.antt` 中的 `enqueue` 和 `dequeue` 关联实际环内字节与逻辑序列，`streams` 对包含文件动作和进程事件的任意合法有限轨迹做归纳。`drain` 证明最后一个写端消失后不再追加字节，`eof` 证明正长度读在余量耗尽时才能结束于 EOF。模型通过所有进程的 FD 表判断写端是否消失。运行时采用 `Weak::strong_count`，本章每进程单线程，阻塞调用保留自己的 FD。二者一致依赖平台引用管理。

EOF 结论只约束正长度请求的安全性。参考实现先检查空满，零长度请求也可能等待。无读端时没有 `EPIPE` 处理。这些证明不承诺调度公平、最终完成或整次写入原子性。

## 4　信号和现场的证明

### C7.4　待处理信号与屏蔽

- 活进程表覆盖当前、就绪和冻结进程。发布时登记，退出时移除，再回收僵尸进程。`verification/proofs/Recipients.antt` 证明索引与活进程和当前代次一致，`os/src/platform/task/manager.rs` 用弱引用避免阻止回收。
- `kill` 接收编号 `0…31`。移位前检查范围。目标不存在、信号已待处理时返回 `-1`，成功只置目标位。`sigprocmask` 替换整个 32 位掩码并返回旧值，替换本身不清 pending。
- `sigaction` 禁止修改 SIGKILL 和 SIGSTOP 的处理动作。RV64 的 `SignalAction` 长 16 字节，含 8 字节处理地址、4 字节掩码和 4 字节填充。`os/src/kernel/record.rs::exchange` 先取输入快照再回写，预检页权限，允许指针重叠，输出填充清零。参考内核默认动作的掩码为 40，用户库默认值为 0。
- `fork` 继承屏蔽字和动作表，清空待处理集合、当前处理标记、冻结与终止标志及备份。`spawn` 从初始状态开始。成功 `exec` 保留 pending 和进程屏蔽字，清除旧用户处理地址与备份。

### C7.5 和 S7　从投递到恢复

1. 按编号从低到高扫描，排除进程掩码和当前处理动作掩码遮蔽的信号。SIGDEF、SIGKILL、SIGSTOP、SIGCONT 走内核路径。若冻结且未被终止，让出后重新扫描。
2. 选中用户信号且处理地址非零时，清除该位，记录编号，备份整个 `TrapContext`。投递只改两个字段，让 `sepc` 指向处理函数，用 `a0` 传入信号编号。处理地址为零时参考实现可能保留该位。
3. 参考实现另行按 2、4、6、8、9、11 的顺序检查剩余致命位，此处不再查屏蔽字。访存故障和非法指令默认分别产生 `-11` 和 `-4`。测试与规格应遵循这套规则。
4. 在系统调用路径上，`sigreturn` 恢复的是原系统调用已写回、尚未投递信号的现场。它必须返回备份中的 `a0`，让统一写回保持原结果。S7 还应关联同一进程和镜像、用户页表、`sstatus.SPP`、内核栈、内核页表和 Trap 入口，直至 `__restore → sret`。

**与参考实现的差异**　原版只有一个备份槽，但掩码允许时可能再次投递，且 `sigreturn` 对备份直接 `unwrap`。共享实现采用单层用户信号处理，后续用户信号延到当前处理函数返回后重新扫描。控制信号仍参与处理。备份只消费一次，无有效备份返回 `-1`。成功换镜像后不能恢复旧用户现场。

`os/src/kernel/signal.rs` 负责信号决策，`os/src/kernel/trap.rs` 逐字段复制 37 个字。动作表的索引操作由 `os/src/platform/action.rs` 实现，验证侧在 `verification/platform/signal.rt` 给出对应的数组读写及其精确契约。其余平台边界包括 PID 表的实际内存操作、页表适配器、引用计数、调度切换和跳板汇编。

`verification/proofs/Signal.antt` 的 `During` 允许进程事件、调度、信号置位、屏蔽、安装动作和重新扫描。在原镜像存活并最终恢复执行的有限轨迹上，`keeps_backup` 保持备份不变，`s7` 关联原 PID、镜像、页表及内核元数据。`verification/properties/signal.rt::resume` 将 `restore`、统一写回、再扫描、页表保护检查与 `Hart.Restored` 接起来。若再次投递、冻结或终止，不能直接断言回到被中断的 PC。

## 5　运行证据

两套内核使用同一镜像的独立可写副本。`verification/qemu.py` 逐项核对目录、输出标记、shell 和子进程退出码。外部 `user/` 使用 `scripts/setup-user.sh` 的 nightly 补丁，及 `scripts/user-ch7.patch` 的两项修正。`ch7b_sig_tests` 原先将掩码 `524288` 传给 `kill`，现在使用编号 `19`。`sigprocmask` 仍取掩码。原版跨进程测试还有调度竞态，子进程可能在父进程发送前退出。补丁通过管道通知父进程处理函数已安装，再由子进程确认实际投递后退出。两套内核使用相同的修正后测例。

| 镜像 | 对照结果 |
| --- | --- |
| `BASE=1`，35 个 ELF | 13 条命令。普通管道、3000 字节双管道、重定向读回、信号测试、缺失镜像拒绝及 `ch7b_usertest`。16 个子进程中 `ch4b_sbrk` 为 `-11`，其余为 0。 |
| `BASE=2`，65 个 ELF | 12 条命令。另测硬链接、文件状态、重复打开及 `ch6_usertest` 的 27 个子进程。`ch4b_sbrk`、`ch4_mmap1` 和 `ch4_mmap2` 为 `-11`，其余为 0。`ch7_usertest` 列表为空，单独运行了 `ch7b_usertest` 和信号套件。 |

以下程序只编入临时测试镜像。

- `rv64_ipc abc def < filea` 检查参数、标准输入、跨页指针与字符串、过长参数拒绝、第二页只读时 FD 表不变。复制写端并 fork 后，子进程写 97 个不同字节再退出。父进程请求 112 字节，实际读到 97，逐字节核对，再读返回 0。
- `rv64_signal` 检查重复发送、延后投递、重叠的动作记录、非法指令、回收前后的 PID 查找、PID 复用及处理函数内换镜像。`rv64_process`、`rv64_files` 保留前两章的进程与文件回归。
- `make check-pipe` 单独运行 1000 轮双管道测试，每轮比较父子进程的字节和，并要求出现子测例的成功标记。
- `make check-signal` 用 GDB 跟踪 `sigprocmask(0)` 解除屏蔽、SIGUSR1 处理和 `sigreturn`。以旧掩码 1024 作为原调用返回值，现场 37 个字全部匹配，用户 `satp`、下一条指令的 PC 和 `a0` 一致。`make check-bss`、`make check-trap`、`make check-block` 另查启动、换根与 DMA。GDB 结果限定于当次 QEMU 运行。
