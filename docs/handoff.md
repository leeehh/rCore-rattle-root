# rCore-Rattle 项目交接

[项目首页](../README.md) · [运行步骤](01-reproduction.md) · [双编译框架](02-dual-build.md) · [规格索引](data/specs.json)

**当前进度**　九章均已接入双编译。第一章验证启动与退出请求，第二章验证批处理和应用交接，第三章验证调度、系统调用和单 hart 现场切换，第四章增加 Sv39、物理帧归属和跨页访问。第五章引入进程树、动态调度和镜像生命周期，在同一条合法有限迁移上关联 S2、S3 和 S4。第六章加入 VirtIO、easy-fs 和文件描述符，S5 在同一条有限轨迹上关联进程、目录、打开对象与用户访问。第七章增加参数栈、管道和信号，S6 证明 FIFO 与排空条件，S7 关联备份现场和用户态恢复。

第八章从进程 stride 调度改为线程 FIFO 调度，S8 关联就绪队列、同步原语与现场恢复，S9 证明单类资源的快照判定和拒绝效果。第九章在内核中断、异步磁盘和输入网络队列上增加 S10 至 S12。结论范围见[系统性质](04-system.md)。

## 从哪里开始

```
rCore-Rattle/                  外层 Git 仓库
├── README.md                  环境与常用命令
├── docs/                      项目进度、设计、复现与规格
├── rCore/                     子模块，内核、章节分支与 main:tools
│   └── user/                  第 2 至 8 章共用的独立测试仓库
└── rattle/                    子模块
    ├── rattle/                Rattle 编译器与程序逻辑
    └── antt/                  AnTT 证明检查器
```

外层仓库记录两个子模块各自的一次提交，`rCore` 默认指向公用框架所在的 `main`。章节分支和提交历史属于 `rCore`。第一次在新机器上运行时，按[构建与复现](01-reproduction.md)准备本地分支。已有工程可以直接查看章节说明。

```bash
git -C rCore show main:README.md
git -C rCore show ch1-rattle:verification/README.md
git -C rCore show ch2-rattle:verification/README.md
git -C rCore show ch3-rattle:verification/README.md
git -C rCore show ch4-rattle:verification/README.md
git -C rCore show ch5-rattle:verification/README.md
git -C rCore show ch6-rattle:verification/README.md
git -C rCore show ch7-rattle:verification/README.md
git -C rCore show ch8-rattle:verification/README.md
git -C rCore show ch9-rattle:verification/README.md
```

若章节分支只有远程跟踪引用，可用 `origin/ch1-rattle:verification/README.md` 这样的写法。正式构建需要本地 `main`，第二章差分回归还会读取本地 `ch2`，第三至九章的差分回归读取各自的 `chN` 或 `origin/chN`。

## 各章实现与检查

| 分支 | 共享实现与证明 | 运行检查 |
| --- | --- | --- |
| `ch1-rattle` | C1.1 至 C1.3。退出命令编码、BSS 清零和区间外保持、日志顺序、成功与 panic 退出请求 | 19 个反例、6 个宿主测试。QEMU 按 ELF 核对日志和退出写入，GDB 观察 BSS 和两侧保护区 |
| `ch2-rattle` | C2.1 至 C2.4。批次游标、镜像装载和初始现场、Trap 决策、write 与 exit。AnTT 证明有限合法执行中任意两次成功启动的应用编号严格递增 | 37 个反例、11 个宿主测试。同组用户程序与 `ch2` 对照，GDB 观察装载窗口及现场交接 |
| `ch3-rattle` | C3.1 至 C3.5。应用驻留、轮转调度、让出与退出、按任务计数、计时与抢占。AnTT 将调度决策接到内核现场的保存与恢复 | 38 个反例、14 个宿主测试。同组用户程序与 `ch3` 对照，按任务核对输出。GDB 观察 Trap、栈与寄存器交接 |
| `ch4-rattle` | C4.1 至 C4.7。共享地址翻译、帧分配、映射与撤销、跨页读写、ELF 和现场切换。AnTT 组合任务与帧的归属。 | 38 个反例、27 项宿主测试，QEMU 对照 8、11、21 个应用，额外的跨页写回用例，GDB 观察清零和三个用户根的交接。 |
| `ch5-rattle` | C5.1 至 C5.6。fork、exec、spawn、stride、退出与接管、waitpid 及映射回滚。AnTT 连接进程身份、恢复现场与帧归属。 | 55 个反例、38 项宿主测试。QEMU 对照 19 和 43 个 ELF，另测跨页访问、PID 复用、内存耗尽和镜像替换。GDB 观察 idle、动态栈与换根。 |
| `ch6-rattle` | C6.1 至 C6.5。位图、文件数据与索引、目录和硬链接、打开对象与 FD 表。AnTT 证明设备写入隔离、文件身份和偏移的条件性质。 | 60 项宿主测试。QEMU 核对 24 和 53 个 ELF 的目录清单、命令与子进程退出码。另测 284 块文件写读及删除后的位图。GDB 观察 VirtIO 读写。 |
| `ch7-rattle` | C7.1 至 C7.5。参数传递、管道、dup、信号、Trap 现场恢复，S6 和 S7。 | 74 项宿主测试，35 和 65 个 ELF 的两组 QEMU 回归。GDB 检查 37 个现场字和用户页表。 |
| `ch8-rattle` | C8.1 至 C8.7。线程与 Trap 页归属、FIFO、定时唤醒、锁、信号量、条件变量和死锁检测，S8 和 S9。 | 110 项反例检查。QEMU 基础组和扩展组分别打包 50 和 84 个 ELF，核对 20 和 23 个子进程的退出码。GDB 对照同一页表下两个线程的现场。 |
| `ch9-rattle` | C9.1 至 C9.9。内核中断、PLIC、DMA、异步磁盘、输入、显示和网络。S10 至 S12 约束现场、请求和队列。 | 57 项变异、35 项共享 Rust 测试、43 次用户测试和设备对照，GDB 检查 BSS、两种 Trap 和异步读写。 |

第二章的标准输入是 7 个应用。前三个应用依次触发 1 次存储访问故障和 2 次非法指令。其余 4 个应用各自写入后退出，合计 61 次 write、4 次 exit。最后只提交一次成功退出命令 `0x5555`。这组数据对应默认测试集，其他合法输入由函数契约的前置条件限定。

第三章保留参考内核的完成行为。最后一个有效任务退出后，内核以 `All applications completed!` 触发 panic。比对输出时应区分这个终点和运行中发生的其他 panic。抢占会改变不同任务的输出交错。

**证明边界**　共享函数按契约单独验证。第二章的入口到首次交接，后续 Trap 的寄存器现场和原因由环境提供。第三章进一步建模 CSR、栈、计时器和两套保存现场。硬件模型的函数与定理参加正式验证。部署汇编、链接布局、裸指针访问和设备行为仍由平台保证。验证没有覆盖两种编译器的语义等价性、RV64 机器码正确性或任意用户程序的终止性。

## 如何阅读第三章

1. 从 `os/src/main.rs` 和 `verification/main.rt` 进入共享的 `kernel::boot::run`、`kernel::boot::start`。再看 `os/src/kernel/loader.rs`、`os/src/kernel/context.rs` 的驻留窗口与首个现场。
2. 从 `os/src/kernel/dispatch.rs` 看一次 Trap 如何修改用户帧、计数器、计时器和调度器。将 `os/src/platform/task.rs` 的实际切换与 `verification/platform/switch.rt` 的模型对照。
3. 进入 `verification/`，从 `properties/system.rt` 看时钟与系统调用的组合场景。从 `properties/scheduler.rt` 的 `reschedule` 跟到 `specs/Scheduler.antt` 的 `HandoffStep`，再读 `proofs/Scheduler.antt` 的 `unique_execution`、`exited_is_not_restored`。挂起后精确恢复的证明在 `proofs/Machine.antt`。

## 如何阅读第四章

从 [第四章模型与证明](07-ch4-design.md) 的真实页表样本进入 `os/src/kernel/mm/walk.rs`。对照 `verification/properties/walk.rt` 查看映射、撤销、跨页写回。再读 `verification/proofs/Isolation.antt` 的 `current_access`，它用调度恢复的活动根连接 S2 与 S3。

## 如何阅读第五章

从[第五章模型与证明](08-ch5-design.md)进入 `os/src/kernel/process.rs` 和 `task.rs`。对照 `verification/properties/process.rt` 看 fork、等待和 exec 的调用顺序。再读 `verification/proofs/System.antt` 的 `Event`、`project_trace`、`process_access` 和 `closed_never_runs`。这里的关键是区分 PID、进程代次与镜像身份。

## 如何阅读第六章

从[第六章模型与证明](09-ch6-design.md)进入 `os/src/kernel/fs/`，沿 read 或 write 跟到 `easy-fs/src/verified/` 和 `os/src/kernel/block.rs`。对照 `verification/properties/files.rt` 中的短读与跨页写回，再读 `verification/specs/Files.antt` 和 `verification/proofs/IoSystem.antt` 中的 `Run`、`projections` 与 `io_byte`。FD 槽属于进程，偏移属于打开对象，文件身份由 inode 编号和挂载期间的代次共同确定。

## 如何阅读第七章

从[第七章模型与证明](10-ch7-design.md)进入 `os/src/kernel/argv.rs`、`fs/pipe.rs`、`record.rs` 和 `signal.rs`。管道沿 `verification/properties/pipe.rt` 到 `verification/proofs/Pipe.antt`。信号沿 `os/src/platform/trap/mod.rs` 到 `verification/properties/signal.rt`、`verification/proofs/Recipients.antt` 和 `Signal.antt`。本章重新执行 `./scripts/setup-user.sh` 会修正 SIGSTOP 编号和跨进程信号测试的发送时序。

## 如何阅读第八章

从[第八章线程与同步](11-ch8-design.md)进入 `os/src/kernel/task.rs` 和 `timer.rs`。在 `verification/properties/thread.rt` 中看 FIFO 选择与定时唤醒，再看 `verification/proofs/Switch.antt` 的 `siblings` 如何区分共享 `satp` 的两个线程。`Threads.antt` 的 `running` 和 `direct` 分别说明执行权与阻塞锁的直接交接。

同步原语见 `os/src/kernel/sync.rs`。检查一次申请时，从 `os/src/platform/sync/deadlock.rs` 的 `Resource::request` 跟到 `os/src/kernel/deadlock.rs` 的 `admit` 和 `is_safe`。`verification/proofs/Deadlock.antt` 的 `promote` 说明若已有安全序列，先完成任一符合条件的线程后仍能找到安全序列，`rejection` 描述拒绝后恢复请求槽的条件。互斥锁和信号量各有一套检测器，混合资源环及条件变量重新加锁不在这项保证内。

## 如何阅读第九章

从 [第九章设计](12-ch9-design.md) 的双入口开始。第九章使用 `user-ch9/` 和独立的系统调用号。先看 `kernel/trap.rs` 区分 U 态与 S 态时钟，再沿 `kernel/interrupt.rs` 进入块设备完成路径。`verification/proofs/Block.antt` 给出了中断早于主动切换的合法执行。输入和网络共用 `kernel/fifo.rs`，分别由 `Input.antt` 和 `Net.antt` 约束。

## 文档导航

| 文件 | 内容 |
| --- | --- |
| [01 构建与复现](01-reproduction.md) | 子模块、编译器、各章命令和第九章设备场景 |
| [02 双编译与模块化验证](02-dual-build.md) | 共享源码、HAL、标注转换、证明入口和正式 MIR |
| [03 内核规格与证明进度](03-specs.md) · [JSON](data/specs.json) | 第 1 至 9 章的 51 项局部规格、边界和实现路径 |
| [04 系统性质](04-system.md) | S1 至 S12 的模型结论、假设与证明边界 |
| [05 系统调用](05-syscalls.md) | 逐章分发差异、已验证的调用与失败路径 |
| [06 资料索引](06-sources.md) | 当前源码、章节证明、工具文档和历史资料 |
| [07 第四章模型与证明](07-ch4-design.md) | Sv39、页帧、Trap 交接、用户缓冲区与 S2、S3 组合证明 |
| [08 第五章进程模型与证明](08-ch5-design.md) | 进程代次、动态栈、镜像替换与 S2 至 S4 的组合证明 |
| [09 第六章文件系统模型与证明](09-ch6-design.md) | VirtIO 与 DMA、easy-fs、文件身份、C6.1 至 C6.5 与 S5 的证明边界 |
| [10 第七章进程间通信与信号](10-ch7-design.md) | 参数传递、管道、信号、S6 和 S7 的证明边界及运行证据 |
| [11 第八章线程与同步](11-ch8-design.md) | 线程与 Trap 归属、C8.1 至 C8.7、S8 和 S9 的证明边界与运行检查 |
| [12 第九章中断与设备](12-ch9-design.md) | 中断现场、异步 I/O、键鼠、GPU、网络和 S10 至 S12 的证明范围 |
| [章节记录模板](templates/evidence.md) | 记录调用路径、验证结果、反例与尚未覆盖的部分 |
