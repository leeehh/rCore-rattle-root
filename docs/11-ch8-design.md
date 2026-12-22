# 11　第八章线程与同步的验证设计

[交接说明](handoff.md) · [C8.1 至 C8.7](03-specs.md) · [S8、S9](04-system.md) · [系统调用表](05-syscalls.md) · [第七章](10-ch7-design.md)

`ch8-rattle` 在 `ch8` 的线程内核上接入双编译，保留 `make run` 和用户程序接口。C8.1 至 C8.7 的共享代码契约已通过正式验证。S8、S9 分别约束有限调度轨迹与当前资源快照。真实硬件和平台适配层仍有显式假设。路径相对于 `rCore/`，内核模块省略 `os/src/` 前缀。

## 1　复现

准备好 Rust、QEMU、Rattle、AnTT 和本地 `main`、`ch8` 分支后，在 `rCore/` 执行。

```sh
git switch ch8-rattle
./scripts/setup-user.sh
cd os
make run
```

`ch8b_initproc` 会执行 `ch7b_user_shell`。基础镜像运行 `ch8b_usertest`，扩展镜像用 `make run BASE=2` 重新构建，运行 `ch8_usertest`。完整命令见[构建与复现](01-reproduction.md)。

本章从 `user/build/app/` 打包筛选后的应用。参考内核原有的打包命令从 `user/src/bin/` 取程序，包含筛选外的 ELF。差分测试先生成一份磁盘，再给两个内核分别复制一份。第八章 inode 仍为 128 字节，取消磁盘上的链接计数字段，直接块指针由 27 个变为 28 个。共享寻址算法和打包器一起改为该布局，一级间接块可寻址 128 块，二级可寻址 16384 块，文件上限为 16540 个数据块。

## 2　从进程切换到线程切换

`kernel/syscall.rs` 识别 35 个调用号。新增 `sleep(101)`、`gettid(178)`、线程创建和等待、同步对象与检测开关共 14 项。移除 `sbrk`、`sigaction`、`sigprocmask`、`sigreturn`。`kill` 改用信号位掩码。`mmap`、`munmap`、`set_priority`、`spawn`、`fstat`、`linkat`、`unlinkat` 固定返回 `-1`。本章用线程 FIFO 取代进程 stride 调度，保留故障信号处理，不安装用户态信号处理函数。

```text
main.rs / main.rt → boot::run → start → 首次用户态交接
                         后续事件从用户态 Trap 进入
             ┌──────────────────┴───────────────────┐
          ECALL                                 Timer
   sepc 加 4，读取参数                  重新设定下一次中断
   创建 / 让出 / 阻塞 / 退出             唤醒快照时刻已到期的线程
             │                         当前线程加入就绪队尾
             └───────────────┬──────────────────────┘
                     需要调度时经过 idle
                        FIFO 选择线程
                恢复该线程挂起的内核调用或首次启动
              系统调用返回时重取当前现场并写回 a0
              检查进程致命信号 → 退出或 __restore
```

`verification/main.rt` 与 `os/src/main.rs` 一起调用 `kernel::boot::run`。验证平台在 `start` 选择初始线程，沿 `task::dispatch → switch::start → trap::restore` 检查第一次用户态交接。后续 Trap 由共享函数契约、`verification/properties/` 中的组合场景和 AnTT 有限轨迹覆盖。非阻塞调用可直接返回。被唤醒的线程先进入 Ready，等重新调度后才继续原调用。

- **进程**　`platform/task/process.rs` 的 PCB 持有地址空间、FD 表、信号、线程槽、同步对象和两套检测器。`fork` 复制地址空间，继承打开对象，子进程从空同步表开始。
- **线程**　`platform/task/task.rs` 的 TCB 保存内核栈、任务上下文、用户资源、Trap 页、在途管道端点和退出码。逻辑身份区分线程实例和可复用的数字 TID。局部状态迁移由 `kernel/task.rs` 在两条路径共同执行。
- **调度**　`task::fetch` 从队首取线程。让出回队尾，阻塞离开就绪队列。`task::wake` 只接受阻塞者，重复唤醒和退出后唤醒不会入队。部署平台在遇到不合法的迁移时断言失败。
- **组合**　`verification/proofs/System.antt` 的 `Aligned` 将多个活线程关联到所属进程的当前镜像。主线程退出先清除兄弟线程的排队与定时记录，再结束进程。`platform/task/manager.rs` 保留正在使用的内核栈，避免在切走前析构。

## 3　硬件和平台模型

同一进程的线程共享 `satp`。`verification/proofs/Switch.antt` 的 `siblings` 在受保护映射下证明，同根的不同活线程拥有不同的 Trap 物理页和 `sscratch`。`properties/switch.rt` 的 `sibling_return` 检查错误 TID、错误物理页被拒绝，`properties/thread.rt` 的 `launch` 将参数和栈地址跟踪至首次恢复。

| 位置 | 模型与部署端的对应 |
| --- | --- |
| `platform/task/id.rs`、`kernel/trap.rs`、`platform/trap/trap.S` | `sscratch = TRAP_CONTEXT_BASE − tid × 4096`。Sv39 叶项指向 TCB 记录的 Trap PPN，权限为 V/R/W 且无 U。活线程 Trap 帧各异，跳板仍共享。 |
| `kernel/task.rs`、`platform/task/switch.S` | 用户栈底为 `ustack_base + tid × 12288`，栈长 8192。地址范围分离，同一进程的线程仍能访问彼此的用户栈。内核栈由全局栈号分配，64 KiB 栈与 4 KiB 保护页相邻。切换仍处理 14 个字。 |
| `kernel/timer.rs`、`platform/timer.rs` | 保留 12.5 MHz 时钟和每秒 100 次的目标中断频率。`sleep_blocking` 走 101，`sleep` 在用户态反复让出。定时堆按到期时间弹出，按 TCB 身份取消。 |
| `platform/mm/memory_set.rs`、`kernel/task.rs` | 增加 `[0x100000, 0x102000)` 的 VIRT_TEST/RTC 映射。PID 0 主线程退出时向 `0x100000` 写退出值。VirtIO 块设备和 DMA 接口沿用前章。 |

`kernel/timer.rs` 用无符号读数除以 12500 得到毫秒。加法溢出时期限饱和到 `u64::MAX`，堆用无符号期限排序。板级退出码为成功 `0x5555` 或失败 `0x13333`。单 hart、内核态不被抢占、切换前释放独占借用、真实时钟进展、汇编、设备响应和引用管理仍是平台前提。

## 4　局部规格与系统性质

`os/src/kernel/`、`os/src/hal/` 和 `easy-fs/src/verified/` 的共享 Rust 源码转换为 `.rt`。锁、信号量、时钟和安全序列扫描的决定都来自共享代码。具体容器、`Arc`、`UPSafeCell`、裸指针和汇编由 `os/src/platform/` 实现，验证时接入 `verification/platform/` 的模型。

| 编号 | 共享源码，相对 `os/src/kernel/` | 契约和归纳证明要点 |
| --- | --- | --- |
| C8.1 线程与等待 | `task.rs`、`trap.rs` | 新现场的 PC、SP、`a0` 与参数一致。FIFO 只选就绪者。`waittid` 对自身或空槽返回 `-1`，未退出返回 `-2`，已退出返回该槽退出码并清空。越界索引可 panic。 |
| C8.2 互斥 | `sync.rs` | 在持有者释放的前提下，自旋型争用时让出并重试。阻塞型直接交接给队首，交接期间保持占用。 |
| C8.3 信号量 | `sync.rs` | 获准后先减，负则阻塞。`up` 增一后若仍 ≤ 0 就交付给一人。稳定状态下等待数为 `max(0, −count)`。允许另一线程发通知。 |
| C8.4 条件变量 | `sync.rs` | 释放关联锁到登记阻塞之间无切换。通知至多唤醒一人，空队列不积存通知。恢复后重取锁，可能再次阻塞。 |
| C8.5 安全序列 | `deadlock.rs` | 证明 `is_safe` 等价于当前请求存在可完成排列。每行至多请求一种资源的一个单位。每行已有分配仅归还一次。 |
| C8.6 开关与拒绝 | `deadlock.rs` | 469 只接受 0 或 1，开启要求两套快照均安全。受检请求失败返回 `-0xDEAD`，清除试探请求，保持真实分配和等待队列。首次访问可扩展零行。 |
| C8.7 定时唤醒 | `timer.rs` | 固定本次 `now_ms`，取出并唤醒全部到期项，再把被抢占线程放到队尾。同期限不约束先后。取消后旧记录不能再唤醒线程。 |

**S8 线程和同步**　`verification/proofs/Threads.antt` 用 `Run` 表示调度、队列、互斥锁和信号量的有限轨迹。`requeue` 从入队、出队和取消的具体效果推出队列恰好包含所有就绪者且无重复。`safe` 和 `running` 保持互斥和计数关系，证明运行者未阻塞且独占加载的内核栈。`direct` 关联锁的直接交接、匹配的等待登记和就绪入队。`resumed` 证明挂起期间未被其他执行覆盖的 14 字现场可以原样恢复。条件变量和时钟各有队列或登记证明。平台负责让等待对象、登记和实际 TCB 一致。没有公平或准时恢复的结论。

**S6 在多线程下的扩展**　`platform/syscall/fs.rs` 在管道调用让出前把打开对象移入 TCB，恢复后取回。其他线程关闭或复用数字 FD 不会改写这次调用的端点。进程取消兄弟线程时显式释放其引用。`verification/proofs/Pipe.antt` 的 `retained` 证明存活线程的在途引用不受其他线程操作影响。`discard_handle` 证明取消只移除目标引用且不改环中数据。若最后一个在途写端和所有剩余写端 FD 都由本次退出清理，`cancelled_eof` 证明后续正长度读取只在已写数据排空后返回 EOF。

**S9 检测结果与拒绝效果**　`verification/proofs/Deadlock.antt` 在单类快照上证明每列工作量等于初始可用量加上已完成行的原分配量。模拟每轮完成一行，从头重新扫描，未完成行数严格减少。先完成任意合格行不会破坏原有的完成排列。若全轮无合格行且仍有未完成行，则不存在完整排列。扫描使用私有工作向量。请求槽原为空时，拒绝会恢复原快照。线程退出清掉检测记录不会自动归还资源。

## 5　参考内核的边界实验

以下用例只在临时用户程序和独立磁盘上运行。`sys_waittid` 表示原始系统调用，用户库 `waittid` 会在 `-2` 时让出并重试。

| 操作顺序 | QEMU 观察 | 对验证的影响 |
| --- | --- | --- |
| 第一条线程以 11 退出，主线程先睡眠再创建退出码为 22 的线程，最后才等待两次 | 两次 TID 均为 1，得到 22、`-1` | `TaskUserRes::drop` 在退出时就归还 TID。新线程可以覆盖未回收槽。内部代次可区分历史，旧数字不能唯一指定旧线程。 |
| 等待工作线程，收到 11，随后 `fork` | `task/process.rs:227` 断言失败，槽表长度 2，预期 1 | `waittid` 清槽后不缩短向量。`fork` 和 `exec` 都检查 `tasks.len() == 1`，仅剩一个活线程不足以调用。 |
| 工作线程阻塞在初值 0 的信号量，主线程观察到 `-2` 后退出 | 父进程 `syscall/process.rs:124` 回收时 PCB 强引用数为 2，预期 1 | 跨阻塞保留的进程引用必须进入退出与回收分析。 |
| 工作线程睡眠 1000 ms，主线程在 50 ms 后退出，再让另一程序等待 1150 ms | 两个程序均返回 0，未观察到旧线程继续执行 | 部署端按 TCB 身份取消，契约要求已取消项不产生唤醒。 |

**重取锁与死锁检测。** 下面的两个互斥锁都采用阻塞方式。检测开启成功，返回 0。

```text
A 获得 M0、M1 → wait(CV, M1) → 释放 M1，保留 M0，阻塞
B 获得 M1 → signal(CV) → 请求 M0，此时 A 还没有登记重取请求
B 阻塞在 M0 → A 恢复，直接重取 M1 → A 阻塞在 M1
主线程依次读取两个 sys_waittid → -2、-2
主线程再次请求开启检测 → -1
```

参考实现的 `sys_mutex_lock` 经 `Resource::request` 检查，`Condvar::wait` 恢复后直接调用 `mutex.lock()`，登记请求时跳过了安全判定。上面的交错说明即使只用同类锁，也无法由 S9 推出全局无死锁。主线程此时退出同样触发父进程的强引用断言。

`ch8-rattle` 保留 TID 复用、槽向量长度断言和条件变量重取锁的语义。为避免退出时遗留引用，阻塞前放下局部 PCB、同步对象与 TCB 的强引用，恢复时按稳定的进程内对象编号取回锁。`rv64_threads blocked` 验证父进程能回收退出时有线程阻塞在信号量上的子进程。

还单独验证了在途管道写入。让工作线程向 32 字节的环写 97 字节，父进程读到首字节后才允许子进程主线程退出。修复前，废弃内核栈上的写端引用使读者一直等待。修复后，读者读完已经入环的字节并得到 EOF。`rv64_hold cancel` 对照每个字节、子进程退出码和最后一次读取。

## 6　运行记录

| 检查 | 本次结果 |
| --- | --- |
| `make mir`、`make verify` | 生成前端 MIR 和正式 `os/target/verification/verified/ch8.mir`，正式结果无额外公理 |
| `make check` | 110 项反例按指定证明目标被拒绝，78 项共享 Rust 测试通过，easy-fs 与打包器各通过 1 项测试。检测器对照覆盖 15552 个快照 |
| QEMU 基础组 | 两个内核使用同一份含 50 个 ELF 的镜像副本。12 条 shell 命令结果一致，`ch8b_usertest` 的 20 个子进程均返回 0 |
| QEMU 扩展组 | 84 个 ELF，4 条命令结果一致。`ch8_usertest` 的 23 个子进程均返回 0。`ch8_deadlock_sem1` 中预期有申请被拒绝，进程最终返回 0 |
| 临时 RV64 用例 | 两个内核对照参数、管道在途引用、同步、开关、TID 复用和定时取消。当前内核另通过阻塞线程回收和取消写端后排空两项检查 |
| `make check-trap` | GDB 观测 TID 0 和 1 共用根，各自拥有不同的 `sscratch`、Trap 物理页与内核栈。核对 37 字 Trap 现场、14 字切换现场、保护页和 MMIO 映射 |
| `make check-bss`、`make check-block` | BSS 清零与两侧哨兵检查通过，VirtIO 读写各核对一次 DMA 映射、描述符、完成状态和 512 字节内容 |
| `make check-pipe` | 1000 轮管道传输均核对父子进程字节和与完成标志 |

运行证据对应本次单 hart QEMU 环境。形式化结论以合法迁移、表示关系、HAL 契约和数值范围为前提，详见[系统性质](04-system.md)。
