# 04　从函数契约到系统性质

[项目交接](handoff.md) · [局部规格](03-specs.md) · [双编译与证明边界](02-dual-build.md) · [系统调用](05-syscalls.md)

## S1　启动与应用接续

[规格索引](data/specs.json) 将 S1 标为 `partial`。前两章在各自分支上验证了共享 Rust 代码和 HAL 模型。第一章证明启动后向退出设备提交命令。第二章证明首次交接、每次调度和 Trap 处理的契约，并对任意有限段合法批次迁移做归纳。

在外层仓库根目录可以直接查看各分支的实现，无需切换分支。若子模块尚未建立本地章节分支，可将命令中的分支名换为对应的 `origin/chN-rattle`。

```bash
git -C rCore show ch1-rattle:os/src/kernel/boot.rs
git -C rCore show ch2-rattle:os/src/kernel/batch.rs
git -C rCore show ch2-rattle:verification/specs/Lib.antt
git -C rCore show ch2-rattle:verification/proofs/Lib.antt
git -C rCore show ch2-rattle:verification/properties/batch.rt
```

### 两章的启动终点

`os/src/main.rs` 的 `rust_main` 和 `verification/main.rt` 的 `main` 都调用共享的 `kernel::boot::run`。HAL 的前置条件约束调用顺序。清零循环走到 BSS 末端后才能初始化日志，问候之后才可按阈值输出各段日志。模型检查格式串、参数和剩余日志级别。

| 分支 | 共享函数交付的结果 | 验证入口检查到哪里 |
| --- | --- | --- |
| `ch1-rattle` | 日志交付完毕后请求正常退出 | 退出设备已收到 `0x5555`。独立的 `verification/properties/panic.rt` 从进入 `panic::fail` 开始，检查先报告再提交 `0x13333`。 |
| `ch2-rattle` | 日志交付完毕后安装 Trap 向量、读取应用数量并返回满足 `Initial` 的批次 | `platform::batch::start` 调用一次 `dispatch`。有应用时检查编号 0、入口 `0x80400000`、用户栈和指令同步。空批次直接请求成功退出。 |

第二章的启动模型采用 7 个应用。共享函数 `kernel::batch::prepare` 在装载窗口清零、复制和指令同步后构造初始现场。`verification/properties/batch.rt` 的 `first` 单独覆盖所有 `0 ≤ total ≤ 16`、`len ≤ 0x20000` 和任意栈指针值。真实地址和权限须由平台保证。

### 第二章的状态和迁移

`verification/specs/Lib.antt` 中的 `State` 引用 Rattle 从 Rust 的 `Batch { total, next, phase }` 生成的类型。`Valid` 要求 `next ≤ total ≤ 16`、阶段有效，运行或失败时 `next > 0`，完成时 `next = total`。`Initial` 还要求游标为 0、处于待选阶段。

- `Step s e t` 约束一次具体迁移。旧状态和新状态都必须合法，应用总数保持不变。调度动作 7 只能从待选状态开始，且仅在有下一项时将游标加一。Trap 处理只能从运行状态开始，游标不变。动作 0 保持运行，1 至 3 回到待选，4 至 6 进入失败态。动作编号与原始 `scause` 分开编码。
- `Steps s t` 表示零次或多次合法迁移。`stay` 是合法状态上的零步，`more` 将一个 `Step` 接到已有的有限路径之前。
- `view` 将具体记录映射到抽象类型 `AppState`。待选、运行、完成和失败依次映射到 `selecting next`、`executing (next - 1)`、`finished` 和 `aborted (next - 1)`。给定应用总数 `n`，`AppStep n a event b` 约束抽象状态之间允许发生的 `Observation`。

```
        s  ───────── Step s e t ─────────►  t
        │                                   │
       view                                view
        ▼                                   ▼
     view s  ─────── AppStep n … ───────►  view t
```

| 前态 | 事件及条件 | 后态 |
| --- | --- | --- |
| `selecting i` | `launch i`，且 `i < n` | `executing i` |
| `executing i` | `returned i address len`，`write` 成功 | `executing i` |
| `executing i` | `exited i code` 或 `killed i cause` | `selecting (i + 1)` |
| `executing i` | `fatal i`，错误 fd、未知调用或未支持的 Trap | `aborted i` |
| `selecting n` | `shutdown` | `finished` |

例如 `write` 返回前后的抽象状态相同，保存现场中的 `sepc` 和 `a0` 可以变化。具体寄存器与输出请求分别由 `trap_frame` 和 `syscall_event` 约束，详见[系统调用契约](05-syscalls.md)。

### 实现如何接到证明

`os/src/kernel/batch.rs` 的 `Batch::dispatch` 保证 `Step self.old dispatch self.new`。`Batch::on_trap` 调用 `trap::handle` 再调用 `resolve`，保证动作等于 `trap_action cause cx.old.a7 cx.old.a0`，并满足 `Step self.old result self.new`。Rattle 对任意满足前置条件的输入检查这些函数，验证入口无需先运行用户程序。

`verification/proofs/Lib.antt` 给出以下定理。

| 定理 | 结论 |
| --- | --- |
| `dispatch_refines` | 一次合法调度映射为启动当前编号或在批次耗尽时关机。 |
| `trap_refines` | 给定保存的现场和原始原因，按 `trap_action` 得到的具体迁移映射为返回、退出、终止当前应用或致命错误。 |
| `batch_prefix` | 对 `Steps` 归纳，证明末态合法、总数不变、末态游标不小于初态游标。 |
| `no_replay` | 两次成功启动之间允许任意有限段合法迁移。首次启动将游标从 `i` 加到 `i + 1`，此后游标不倒退，所以下一次启动的编号严格大于 `i`。 |
| `terminal` | 任何 `Step` 的前态只能处于待选或运行阶段，完成和失败都没有后继。 |

`verification/properties/batch.rt` 的 `two_apps` 显式传入一次 StoreFault、一次 `write` 和一次 `exit`，检查切换到应用 1、写返回后继续执行、退出后关机。`unsupported` 检查任意未知系统调用进入失败态。它们与 `main.rt` 一起编入验证工程，分别产生证明义务。

**证明边界**　单步精化和具体状态上的有限归纳均以合法输入、HAL 契约为前提。两次内核入口之间的用户执行由下一次保存的现场和 Trap 原因描述。当前没有从 RV64 机器执行到完整抽象事件轨迹的精化定理，也没有整批必定终止的结论。装载表、单核独占、栈和用户缓冲区有效性、汇编恢复、指令同步和设备行为仍依赖平台。`make check-bss` 与 `make check-trap` 提供实际运行的观察结果。

## S2　调度决策与实际恢复的任务

第三章允许同一任务多次进入用户态。要证明“退出后不会恢复”，需要把 `current` 的变化和 CPU 最终读到的内核栈联系起来。[规格索引](data/specs.json) 将 S2 标为 `partial`。证明覆盖满足栈约束的有限次模型切换。真实汇编和硬件的行为靠部署检查与运行观察核对。

### 从启动到第一次切换

`os/src/main.rs` 与 `verification/main.rt` 都调用 `kernel::boot::run` 完成清零、日志、堆和 Trap 初始化。各自的平台入口再调用 `boot::start`，顺序装入所有有效镜像，同步取指，开启时钟，构造 `Scheduler { total, current: 0, retired: 0 }`。用户镜像按 `0x20000` 分槽，任务各有 4 KiB 用户栈和 8 KiB 内核栈。

部署侧的 `platform::task::start` 为 16 个槽逐一调用 `context::initial`，在每个内核栈顶放置 34 字的用户帧，把帧地址和 `__restore` 分别写入内核续点的 `sp` 和 `ra`。启动栈保存到独立的临时现场，第一次加载任务 0。

验证入口用 `platform::switch::start` 对首个任务执行相同的共享初始化，模拟加载内核续点，再由 `trap::restore` 恢复用户帧并返回 U 态。该函数对任意满足布局约束的槽证明入口 PC、用户栈、`sscratch` 和状态字。`main.rt` 在首启后返回。后续事件由独立的函数契约、组合性质和归纳定理覆盖。

整张内核现场表的初始化由 `verification/properties/scheduler.rt` 的 `populate` 单独验证。它接收任意初值的 16 槽表，逐槽调用共享的 `context::initial`。`Initialized` 只约束已经写过的前缀，`add_slot` 每轮将此前缀延长一项。`full_bank` 在循环完成后推出 `BankOk`，`first_owner` 再将按 `current` 加载的现场与初始调度状态接成 `Stable`。这些引理在 `proofs/Lib.antt` 中直接用于循环和返回条件的证明。

### Trap 和上下文切换分别保存什么

| 操作 | 模型 | 关键效果 |
| --- | --- | --- |
| U 态进入 S 态 | `platform/trap.rt` 的 `enter`、`platform/csr.rt` 的 `from_user` | 已委托事件进入 Direct 向量。把用户 PC、原因和值写入 `sepc`、`scause`、`stval`。SIE 存入 SPIE，清除 SIE 和 SPP。 |
| `__alltraps` | `trap::save`、`Machine.Saved` | `sp` 和 `sscratch` 交换，内核栈下移 272 字节，写入用户寄存器、`sstatus` 和 `sepc`，`a0` 指向帧。x0 和 x4 所在槽保持旧值。 |
| `__switch` | `switch::run`、`Machine.Live`、`Handoff`、`Resumed` | 保存 `ra`、`sp`、`s0…s11` 共 14 字到旧槽，再从新槽取出这组寄存器。返回 PC 取 `ra` 清除最低位。其他寄存器和 CSR 保持原值。 |
| `__restore` 与 `sret` | `trap::restore`、`csr::to_user` | 从当前 `sp` 处读取用户帧，恢复用户栈和 PC，`sscratch` 指回内核栈顶。SIE 从 SPIE 恢复，SPIE 置一，SPP 清零。x0 恒为零，x4（`tp`）保留硬件当前值。 |

`properties/machine.rt` 的 `roundtrip` 从任意满足前提的用户现场出发，依次调用 `enter`、`save`、`restore`，检查没有中间处理时的精确结果。用户寄存器和 PC 保持不变，`sepc`、`scause`、`stval` 及状态字按 Trap 和返回规则更新。`proofs/Machine.antt` 的 `interrupt_enable` 证明往返后 SIE 等于最初值。跨任务时 `tp` 既不保存在帧中也不从帧恢复，应用不可依赖任务私有的 `tp`。

### 一次抢占或让出

硬件模型将“到期”“可以投递”和“内核已收到事件”分开。`Timer::advance` 推进给定的 tick 数，到期置 `pending`。`eligible` 要求 STIE 和挂起位均有效，在 S 态还要求 SIE 为一。U 态能接收已委托的 S 态时钟中断，因而内核中屏蔽的请求可以延后到返回用户态。模型没有规定中断到来的确切指令位置。

`kernel::dispatch::on_trap` 根据共享 `trap::handle` 的动作提交调度。时钟中断先重设时钟，再执行 `schedule(false)`。让出也执行 `schedule(false)`，保留原任务资格。退出、存储故障和非法指令执行 `schedule(true)`，设置当前任务的退出位。无需切换的返回或错误动作给出 `KEEP = 17`，调度器保持不变。没有可运行者时 `current = DONE = 16`，停止加载内核现场。

`verification/properties/system.rt` 的 `preempt` 从已使能且挂起的 U 态时钟事件出发，检查投递资格、Trap 进入、保存现场、重新设定期限和调度。`timer_switch` 再调用 `switch::run`，得到具体的 `HandoffStep`。这里对调用 `__switch` 时的内核寄存器另行量化，因为编译器生成的调用序列会改变 `sp`、`ra` 和被调用者保存的寄存器。

同一文件的 `suspend_or_retire` 覆盖让出、退出与指定异常。它检查 ECALL 的 PC 前进、切换前帧中仍保留旧 `a0`，以及终态没有额外切换。`resume` 以调度器已选回该任务、栈已展开到对应帧为前提，检查最终写回的 `a0` 和返回用户态的 PC。期间其他任务可以多次运行，保存的内核续点由下述 `resume_after` 定理约束。

部署层在 `platform/task.rs` 中保留旧编号，释放调度器和计数表的动态借用，然后发起切换。恢复一个已运行的任务时，`ra` 回到该任务以前的 `__switch` 调用之后。只有让出路径在此时写回 `a0 = 0`，抢占保留整个用户现场。首次运行的任务通过预置的 `__restore` 直接返回用户态。

### 从一条决策到任意有限次交接

1. **选择。** `specs/Scheduler.antt` 的 `SchedStep a retire b` 先更新旧任务的退出位，再选择环形距离最短的未退出任务。距离从 1 到 `total`，最后才检查自身。无效槽始终排除。例如三个任务中任务 0 已退出，任务 2 让出后回到 1。
2. **保存后再读取。** `specs/Machine.antt` 的 `Handoff prev next before live after loaded` 要求 `after = set before prev live`，`loaded` 来自更新后表的 `next` 槽。`self_switch` 直接推出同槽时 `loaded = live`。`Parked` 描述挂起期间所有写入都避开该槽的有限路径。`resume_after` 证明该任务再次被选中时取回先前保存的全部 14 字。
3. **栈归属。** `Owns base i ctx` 要求 `sp` 落在任务 i 的内核栈内，并为顶部的 272 字节帧留出位置。`BankOk` 要求 16 个槽分别符合该条件。各栈互不相交，故 `unique_owner` 排除另一所有者。`handoff_owner` 证明写回后整张表仍合法且所读现场属于目标任务。
4. **组合。** `properties/scheduler.rt` 的 `reschedule` 把共享调度器和切换模型接成 `HandoffStep`，终态不动现场表。`Stable` 表示调度状态和表均合法，并且活动现场属于当前任务。两次切换之间，`SameStack` 允许内核续点变化，要求下次保存时仍使用原任务的栈。
5. **有限步归纳。** `proofs/Scheduler.antt` 用 `first_owner` 连接合法初始表和任务 0，以 `stable_prefix` 沿 `Switches` 保持 `Stable`。`unique_execution` 证明只要仍有活动任务，最终加载的现场唯一属于被选中、有效且尚未退出的 `current`。`cpu_execution` 用 `Resumed` 将此结论传到 CPU 的 `sp`。`exited_is_not_restored` 则排除退出任务的栈再次成为活动栈。

`user_execution` 再向前一步。假定恢复后的内核栈向上展开了不足 8 KiB，抵达某个槽顶部的用户帧，随后执行 `Restored`。定理推出该槽只能属于当前任务，返回 U 态的 `sscratch` 也唯一标识该任务。这里不要求预先指定找到的是哪个任务的帧，也不依赖用户自行设置的 `sp`。

**证明边界。** 上述结论依赖满足布局要求的栈空间、单 hart 无嵌套干扰、内核栈不越界，以及用户访问不破坏内核或已挂起现场。一次调用的 `sp` 可能低于用户帧。`frame_return` 仅在内核已经展开到栈顶下方 272 字节时建立返回后的栈归属。真实栈展开、汇编指令与模型的一致性、SBI 应答、用户程序执行和硬件中断到达仍由环境提供。证明没有给出调度公平性、中断延迟上界或全部应用必然结束的结论。

## 第四章的 S2 与 S3

`ch4-rattle:verification/proofs/Switch.antt` 的 `user_execution` 在有限调度序列上给出唯一执行者和恢复的用户根。任务的 `sscratch` 相同，必须经页表根和物理 Trap 页判别归属。`proofs/Vm.antt` 对 `VmSteps` 归纳，证明有效用户页对应唯一的任务与虚页。

`proofs/Isolation.antt` 中的 `current_access` 连接两条路径。若初态特权页被保留、映射和帧变更遵守抽象迁移、页表快照满足 `Represents`、现场按约定恢复且同步，那么成功的用户访问保留页内偏移，指向当前任务的用户帧，并排除初态特权帧。`handler_access` 处理在内核根下显式查询用户根的路径。完整边界与样例见[第四章说明](07-ch4-design.md)。

## 第五章的 S2、S3 与 S4

`ch5-rattle:verification/proofs/System.antt` 的 `Trace` 将进程树、执行权和内存归属放在同一条路径上。以 exec 为例，`swap` 同时保留进程身份、更新当前镜像、关闭旧镜像。若只证明各子系统分别存在一条合法路径，可能把旧镜像的页表与新镜像的进程状态配对。

1. `proofs/Process.antt` 对 `ProcessSteps` 归纳，证明父子双向关系、唯一父进程、孤儿接管和同一代进程至多回收一次。PID 数值可以再次使用。
2. `project_trace` 从 `Valid`、`Aligned` 与有限 `Trace` 得到终态的合法性、对应关系以及三条同步投影。`Switches` 给出调度历史，`History` 给出内存历史，`ProcessSteps` 给出进程历史。
3. `process_access` 要求调度初态稳定、初始保留帧有效、活动页表满足 `Represents`、现场满足 `Protected` 并按约定恢复。在成功用户访问时，当前镜像只属于一个存活进程，目标物理帧属于该镜像和对应虚页，页内偏移保持，特权帧和初始保留帧排除在外。
4. `closed_never_runs` 证明只要镜像已关闭，在任意合法后续路径上它都不能成为运行者。该性质与 PID、栈号和物理根页号的数值复用兼容。

实际容器更新、引用计数、裸指针和机器指令仍由平台保证。过程模型及 GDB 观察见[第五章说明](08-ch5-design.md)。

## 第六章的 S3 与 S5

**S3 的设备边界。** `proofs/Device.antt` 的 `Pinned` 要求 MMIO 页 `0x10001000` 和内核 BSS 中连续三页的 DMA 区初始保留。`user_isolation` 将合法内存历史、页表表示和有限设备迁移联系起来。成功用户访问的物理地址落在这两个区域之外，设备步骤不会改写该地址。即使最后一个请求仍在等待完成，结论也成立。真实设备遵守 DMA 范围与内存屏障的效果由平台保证。

**S5 的联合轨迹。** `specs/Files.antt` 把进程的 FD 槽映射到打开对象。对象记录读写权限、偏移、inode 编号和打开时的代次。目录单独维护名称、链接数和当前代次。

1. `proofs/IoSystem.antt` 的 `Run` 在第五章的内核事件之间加入当前存活进程的文件操作。`evolve` 在进程发布时同时建立 FD 表，fork 复制父表，spawn 只设标准流。exec 保留表，exit 清空表。
2. 从有效 FD 表和一条有限 `Run` 出发，`projections` 给出终态 FD 表约束、同一条路径上的目录迁移 `Steps` 和第五章的 `Trace`。若初始目录合法，`proofs/Directory.antt` 保证链接数始终等于有效名称数。末链接删除推进代次，`lifetime` 和 `never_rebind` 证明同一挂载中复用编号也无法恢复旧句柄的访问资格。
3. 普通文件传输要求 `grant` 成立，即打开对象仍有效、方向和长度获准，且当前用户根能翻译整个缓冲区。`proofs/Files.antt` 的 `progress`、`shared`、`read_byte`、`write_byte` 分别约束偏移、共享和逐字节效果。例如，子进程经继承的 FD 读走 2 字节，父进程随后也看到偏移增加 2。另一次 open 创建的对象仍保留原偏移。
4. `IoSystem.antt` 的 `io_byte` 对任意实传字节建立联合结论。给定有效且相互对应的系统初态、有限 `Run`、当前页表表示、设备保留区与合法设备迁移，获准传输的字节属于唯一存活执行者的当前镜像和对应虚页，DMA 不改写这个物理字节。读取得到对应文件字节，写入取自调用前的用户内存快照。
5. `data_sector` 在读取前或写入扩容后使用块分配历史。给定该数据槽的具体映射，传输字节对应的相对扇区必须在界内、已占用，且只能属于该 inode 的这个位置。

结论以文件动作符合模型、用户页表稳定、磁盘布局有效、块操作成功及资源充足为前提。块分配、缓存和设备各有单独证明，尚未证明整个 RV64 内核精化到这条联合轨迹。盘满恢复、并发写入和断电一致性不在范围内。详见[第六章说明](09-ch6-design.md)。

## 第七章的 S6 与 S7

[第七章](10-ch7-design.md) 复用同一个 `System.Trace`，从两个角度约束进程间通信。

**S6 管道与 EOF**　`verification/proofs/Pipe.antt` 的 `streams` 对 `IoSystem.Run` 归纳，把新建、复制、继承、关闭、读写端动作和进程生命周期放在同一条轨迹。入环更新累计写入序列，出环取出队首。`drain` 证明最后写者离开后不会再增加写入量，`eof` 将正长度读的结束条件联系到读写序列长度。阻塞时进程保留正在使用的 FD，模型与实际引用计数的一致性由平台保证。

**S7 信号现场**　`verification/proofs/Recipients.antt` 从同一条文件与进程轨迹得到 PID 索引及活进程代次。`Signal.antt` 的 `During` 允许调度、内存事件、发送信号、修改屏蔽字和动作表以及重新扫描。`keeps_backup` 与 `s7` 在原镜像存活并恢复运行时保持备份和唯一进程身份。`verification/properties/signal.rt` 的 `resume` 将 `sigreturn` 的返回值写回后重新扫描，再检查页表与内核元数据。直接返回时 `Hart.Restored` 保留投递前的用户现场。退出、换镜像、冻结和再次投递均不要求直接回到原 PC。

## 第八章的 S8 与 S9

[第八章](11-ch8-design.md) 以线程为调度单位。`verification/main.rt` 仍沿共享启动流程走到首次交接。后续事件由函数契约和有限迁移关系描述。AnTT 模块路径相对于 `ch8-rattle:verification/`。

### S8　线程和同步

**身份与恢复。** `specs/Switch.antt` 用线程实例标识区分可复用的数字 TID。`proofs/System.antt` 的 `Aligned` 将每个活线程关联到存活进程的当前镜像。`process_access` 在合法页表历史、表示关系及恢复契约下，将成功的用户访问归属到该镜像并保留页内偏移。一个进程的线程共享用户页表，也能访问彼此的用户栈。`proofs/Switch.antt` 的 `siblings` 证明同一用户根下不同活线程的 `sscratch` 和 Trap 物理页各异。用户态 `sscratch = TRAP_CONTEXT_BASE − 4096 × tid`。返回前检查该地址对应的页可供内核读写，用户不可访问。

**调度与交接。** `proofs/Threads.antt` 的 `Run` 观察就绪队列、一把互斥锁和一个信号量。每次调度迁移带上队列操作的实际效果 `Effect`，并纳入这段时间内的 `LockSteps` 与 `SemSteps`。从合法初态出发，`safe` 沿任意有限 `Run` 归纳，保持调度状态、互斥和信号量计数不变量，并得到同一路径上的 `Switches`。

1. `requeue` 证明队列无重复且恰好列出所有可调度线程。让出回队尾，阻塞时登记非零 `ticket`，匹配唤醒清除登记后追加一次。`cancelled` 对阻塞者保持队列，对已就绪者按身份移除并保持其余顺序。
2. `running` 证明运行线程存活、没有等待登记、未出现在就绪队列中，加载的内核栈只归该线程。`resumed` 在同一实例挂起且未被其他调度覆盖的路径上，证明再次分派时加载保存的 14 个字。
3. `direct` 把阻塞锁的队首交接和就绪队列连接起来。给定匹配的等待登记、原所有者释放和同一线程出队入队的事实，锁保持占用，原所有者失去授权，队首得到授权，旧登记失效。
4. `proofs/Sync.antt` 的 `semaphore_invariant` 分别跟踪等待人数和检测器的可用量。`notify` 按条件变量登记时的队列位置证明之后的到达者不能抢先。`kernel::sync::wait` 还要求通知恢复后重新取得关联锁才能返回。
5. `kernel::timer::drain` 对一个任意选定的定时登记计数。固定一次快照后，到期且仍在堆中的登记被交付一次，未来项和已取消项不产生交付。部署端按 TCB 身份取消，按最早期限取出。同期限没有先后保证。

`Run` 要求部署事件符合各自的迁移关系。条件变量和定时器由对应契约与对象证明约束。实际容器和引用释放、单 hart 内核不被抢占、等待登记和 TCB 的对应、真实汇编恢复仍依赖平台。结论不包含调度公平性、等待必定返回或中断实时性。

### 多线程环境下的 S6

`proofs/IoSystem.antt` 的 `switched` 观察调度前后的线程身份，清除由存活转入已退出状态的线程持有的临时引用。`proofs/Pipe.antt` 的 `retained` 证明在持有者持续存活且未操作文件的区间里，其他线程关闭或复用 FD 不影响这个临时引用。`discard_handle` 将线程取消、就绪队列移除与在途引用释放联系起来，环内字节保持不变。在被取消者持有最后一份在途写端、其余写端 FD 全部随同一进程退出关闭的前提下，`cancelled_eof` 证明后续正长度读取在读完已写序列时才返回 EOF。平台端在让出前把 `Arc` 移入 TCB，恢复时取回，取消时显式释放。实际强引用计数与 `Writers` 的对应仍依赖平台。

### S9　检测结果与拒绝效果

**快照判定。** `specs/Deadlock.antt` 的 `Sequence` 为当前快照给出完成顺序。`os/src/kernel/deadlock.rs` 中的 `is_safe` 对任意满足 `Scratch` 契约的矩阵选择可完成行，每完成一行就从头重扫。`proofs/Deadlock.antt` 的 `promote` 和 `eligible` 证明先完成任意合格行都保持完整序列的存在性。`progress` 证明未完成行数严格减少，`decide` 处理没有候选行的终点。`balance` 证明每个资源列只计入新完成行的原分配。由此得到返回真与存在完成序列的双向蕴含。

**受检申请。** 同一进程的互斥锁和信号量各有一份账。`enable` 在两类检查都成功时才同时开启，失败保持两个旧开关。`admit` 检查加入本次请求后的快照。若当前请求槽原为空，`rejection` 证明拒绝后恢复原快照，其他行、已有分配和可用量不变。临时扩展的空行可以保留。部署时，拒绝在实际获取与排队之前返回 `-0xDEAD`。

每行只含至多一个当前单位请求。结果限定在单类快照和经过检测的申请，条件变量恢复后重取锁会直接登记请求。跨类型环、任意未来申请和线程是否最终释放资源都超出证明范围。下文示例三给出具体的互等场景。

## 后续章节的组合方法

**复现规格**记录相同有效输入下可观察到的行为，包括固定错误、指定 panic、暂时阻塞和部分修改。**加强性质**描述另需保证的条件，例如不会发布指向已释放帧的映射。若两者冲突，保留导致差异的输入，分别说明参考行为与拟议修复。

后续章节可以按组件扩展抽象状态和事件。以 `Rep(c,a)` 表示具体状态 `c` 与抽象状态 `a` 的对应关系，`obs` 仅投影声明可观察的事件。第二章可取 `a = view c`。引入调度、等待和设备交互时还需要描述执行权、阻塞原因和环境回复。

1. 构造合法初态，证明启动协议可以产生的每个初态都有对应的抽象状态。
2. 明确入口前提、写入范围、借用权限和资源归属。上层契约应接受下层规格允许的全部结果，包括失败及其后态。
3. 证明每次合法调用都保持表示关系，具体事件经 `obs` 投影后满足抽象迁移。共享页帧、inode 或锁时，用联合不变量约束所有者和权限转移。
4. 用有限步归纳组合安全性质。终止、等待恢复、无饥饿等进度性质需要单独的下降量、资源或调度假设。

## S10　内核中断的现场保持

依据 C9.1、C9.2、C9.3。两个调度点之间，任意合法的有限屏蔽、解除屏蔽和 S 态中断序列保持线程、页表根、PC、SP 和模型中的寄存器。起止深度都为零时 SIE 恢复初值。依赖同一执行流、有效栈空间、汇编及 CSR 契约，未覆盖任意异常、主动切换或多 hart 干扰。

`Trap.antt` 用 `preserved` 证明单步保持，`uninterrupted` 归纳到任意有限步，`balanced` 和 `resumed` 将最外层的开关与 sstatus 位关联。用户时钟允许主动让出，不能套用这条结论。

```bash
git -C rCore show ch9-rattle:verification/proofs/Trap.antt
```

## S11　异步块请求的归属与单次通知

依据 C9.1、C9.2、C9.3、C9.4、C9.5。在合法有限轨迹上，在途请求各有独立 token 和请求头。通知对应已完成且已登记的请求，同一请求至多通知一次。允许在切换前唤醒，token 可复用，旧缓冲与响应区在恢复前仍受保护。依赖提交时的区域分离和设备完成契约，无活性保证。

`Block.antt` 用请求身份区分同一个 token 的两次使用。`unique`、`delivery`、`once` 关联活动登记和通知。`early` 构造先发生设备完成、再登记，且中断唤醒早于切换的轨迹。`exclusive` 和 `reused` 约束缓冲区的复用。

```bash
git -C rCore show ch9-rattle:verification/proofs/Block.antt
```

## S12　输入与网络队列的顺序和归属

依据 C9.3、C9.6、C9.8、C9.9。从空输入队列或满足不变量的套接字表开始，任意合法有限迁移保持每个队列的消费前缀与待取后缀。单次套接字生命周期中，已取报文匹配目标端点且与到达次序一致。首次匹配不改变其他目标，槽位重置开始新的历史。依赖解码和具体队列契约，不保证跨设备全序或网络可靠性。

`Input.antt` 为每个输入源使用固定目标，复用 `Net.antt` 的 `enqueued` 和 `dequeued`。`ordered` 与 `received` 将第 i 次取出关联到第 i 次到达。`join` 另证多段缓冲截取的组合律。键盘优先由 `properties/input.rt` 经过两次实际出队单独检查。

```bash
git -C rCore show ch9-rattle:verification/proofs/Input.antt
git -C rCore show ch9-rattle:verification/proofs/Net.antt
```

## 十二条系统级目标

| 编号 | 系统行为 | 关联条目 | 现状与前提 |
|---|---|---|---|
| S1 | 启动与应用接续 | C1.1、C1.2、C1.3、C2.1、C2.2、C2.3、C2.4 | 前两章已证明各自的启动契约，第二章还证明了单步精化与有限路径性质。实际引导、程序装载和硬件交接依赖平台。 |
| S2 | 唯一执行权 | C3.1、C3.2、C3.3、C3.4、C3.5、C5.3 | 单 hart 上的有限切换保持活动栈唯一归属。第五章加入 idle、动态栈和运行镜像，依赖调度与现场交接契约。 |
| S3 | 帧权限与用户访问 | C4.1、C4.2、C4.3、C4.4、C4.5、C4.6、C4.7、C5.6 | 第四章已证明模型内的归属、别名排除和保留帧保持。第五章将帧归属关联到存活进程的当前镜像。第六章排除初始保留的 MMIO 与 DMA 区。 |
| S4 | 进程的创建与回收 | C5.1、C5.2、C5.3、C5.4、C5.5、C5.6 | 已证明合法迁移下父子关系一致、孤儿接管和同一代至多回收一次。依赖帧、ELF、用户写回和实际容器契约。 |
| S5 | 文件身份与偏移 | C6.1、C6.2、C6.3、C6.4、C6.5 | 合法有限轨迹关联当前进程、目录、FD、打开对象与用户访问。依赖有效镜像、串行访问和成功块操作。 |
| S6 | 管道字节流与 EOF | C7.1、C7.2、C7.3 | 已证明合法轨迹上的 FIFO、容量上界与最后写端关闭后的排空条件。 |
| S7 | 信号现场 | C7.4、C7.5 | 已证明同一存活镜像的备份保持和有条件的直接恢复。 |
| S8 | 线程和同步 | C8.1、C8.2、C8.3、C8.4、C8.7 | 有限轨迹保持就绪队列、执行权、互斥和信号量计数。等待与唤醒需匹配同一线程实例。 |
| S9 | 检测结果与拒绝效果 | C8.5、C8.6 | 单类判定等价于存在完成序列，受检申请拒绝后恢复请求前的账。结论限于检测快照。 |
| S10 | 内核中断的现场保持 | C9.1、C9.2、C9.3 | 两个调度点之间的成对屏蔽和合法中断保持原执行现场。 |
| S11 | 异步块请求的归属与单次通知 | C9.1 至 C9.5 | 在途 token 唯一，完成通知与等待者匹配，恢复前保留数据和响应区。 |
| S12 | 输入与网络队列的顺序和归属 | C9.3、C9.6、C9.8、C9.9 | 每个输入源或端点生命周期内的有限轨迹保持 FIFO。 |

S1 至 S12 的状态均为 `partial`。各章已证结论以列出的模型、契约和平台条件为限，尚未给出从实际整机执行到全部系统性质的统一精化证明。

## 示例一　从页帧账本到“用户访问有依据”

[帧分配器](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a76f106153b95fd7c0ad85f1e6b9f2da0472b104/os/src/mm/frame_allocator.rs) 的 `current`、`end` 和 `recycled` 对应如下抽象视图。初始下界 `lo` 可以作为 ghost 值保留。

```text
D     = [lo, end)
Free  = set(recycled) ∪ [current, end)
Owned = D \ Free
```

- **表示关系**　`lo ≤ current ≤ end`，回收栈的元素无重复并属于 `[lo,current)`。从未发放与已归还两部分不交。要证明原版的确切选址，还要保存栈顺序，仅用集合无法区分最近归还的帧。每个在用帧有唯一回收凭证，可细分为页表页、数据页、保留中的帧等角色。
- **操作**　Free 非空且满足其他资源前提时分配必须返回合格帧 p，后态 `Free′ = Free ∖ {p}`。耗尽返回 None。释放只能消耗对应有效凭证。原版的非法释放检查不足以单独推出下界，生产调用者的合法性要证明。新分配数据帧清零发生在包装路径，选择帧号并没有证明字节为零。
- **访问**　对规范地址、存在的叶槽、有效用户映射和完整所需权限，成功翻译才可交付偏移一致的物理地址。真实访问还需要可用的指针来源与所有权、页帧在借用期间不回收、无冲突可变别名、页表与 TLB 的一致性。只证明 PTE 的比特判断无法推出所有系统调用都安全。
- **联合反例**　两页请求，第 2 页失败。ch4 保留第 1 页和已有段记录，甚至可能持有尚未成功安装的数据帧。需引入“部分构建”状态。ch5 的 mmap 撤销本次已装叶项。两者都要证明每个帧仍可追账。回滚叶项不自动回滚内部表页分配或栈次序。
- **撤销**　按执行顺序检查段、PTE、帧释放和 TLB 失效。在参考分支 ch4 的 `unmap_one` 中，帧记录先移除再清叶项。`ch4-rattle` 调整为先清叶，再释放，返回用户态时同步。若要证明撤销后不可访问，必须解释中间窗口的不可观察性、复用时机和失效协议。若找不到证据，结论只到软件表状态。

## 示例二　从管道队列到“传输没有凭空增删字节”

以 [ch7 管道](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/438c78ca687e52efb4ad585ceda4520ba64cddab/os/src/fs/pipe.rs) 的缓冲动作作为线性化点。记 W 为到目前**已入环**的字节序列，R 为**已出环**的字节序列，Q 是由头尾和满空状态还原的内容。初始为空。保持 `W = R ++ Q` 和 `0 ≤ length(Q) ≤ 32`。每个写入在 W、Q 后附加同一字节，每次读取同时从 Q 头移除、在 R 后追加。让出不改变此关系，其他线程按各自步继续保持。

要进一步断言用户看到的字节正确，补充用户缓冲读写方向、尚未完成调用的局部游标和分片顺序。EOF 依赖最后一个写端引用消失与队列排空，fork、dup 和关闭必须纳入账本。一个写者写入 40 字节必须允许分段推进，多写者不保证整次调用原子。永不关闭写端的客户可让读者一直等待。

## 示例三　检测器能证明到哪里

[ch8 is_safe](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/src/sync/deadlock.rs) 只观察已有分配与每行当前单单位请求。抽象命题为存在一个排列，按顺序处理时，当前行没有请求或对应可用量为正，完成后归还这一行已有的资源。

- 初始 `work = available`。不变量为 work 等于初始可用量加所有已完成行的原占有量。每轮有进展则未完成行严格减少，无进展即停止。模拟通过的执行顺序给出见证。
- 反方向利用可完成一步只增加 work。如果有某个完整顺序，先完成任意当前可完成行不会使其他行失去资格。若尚有行且全轮无进展，不存在下一步。模拟只更新工作副本。
- 例如两类同一检测器内的资源初始可用 `[0,1]`，T0 占有第 2 类、等待第 1 类，T1 占有第 1 类、等待第 2 类。允许 T1 先完成再 T0。改为 `[0,0]` 时二者互等。一个锁和一个信号量的混合环不由任一单独检测器完整观察。
- 在同类锁上也有边界。A 持 M0 和 M1，在条件变量上等待时只释放 M1。B 获得 M1 并通知 A，随后请求 M0。若此时 A 还未登记重取请求，检测器允许 B 等待。A 恢复后直接重取 M1，双方形成互等。线程退出时清理检测记录也不会自动归还资源。

## 可信边界与收缩顺序

| 项目 | 目前如何表述 | 将来如何缩小 |
|---|---|---|
| 规格与检查器 | 依赖规格忠实度、AnTT、Rattle 前端和 MIR 定义。正式验证拒绝额外公理 | 用独立反例审查规格是否允许恒失败 |
| 两种编译语义 | 相同共享源码在两套构建中的行为对应是待论证假设 | 缩小公共子集，逐项证明整数、布局、指针与并发前提。保留双构建差分 |
| 构建及 RV64 | 链接、用户输入、rustc、LLVM、汇编和已加载镜像由环境保证 | 用 ELF 符号、QEMU 与 GDB 核对部署行为，未来单独引入编译或机器级语义证明 |
| 引导和 RAM | 从初始可访问区间与权限开始，物理地址数值不给出权限 | 核对 ELF 区间、栈边界、保留页和唯一交接，建立从 loader 到所有权资源的定理 |
| 平台与同步 | 第三章对 Trap、时钟和切换建模。真实汇编、屏障和设备仍依赖平台 | 将机器码的实际读写和中断路由逐项对应到寄存器、内存和调度状态 |
| 进展与外部世界 | 明确假设 CPU 调度、设备回复、对端关闭及资源足够。机密性、崩溃恢复与实时性尚无保证 | 活性用无限迹与公平性，保密性用双运行与低观察，恢复用持久化及断电模型。分别确定研究范围 |

后续可替换 ch3 的就绪查找实现，保持回绕、平局、失败和计数契约不变，重建表示关系及局部证明，复用 S2 的客户与系统定理。若优化改变合法选择、资源假设或可观察错误，另立规格版本。
