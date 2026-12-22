# 03　内核规格与证明进度

[回到交接书](handoff.md) · [系统级组装](04-system.md) · [机器可读目录](data/specs.json)

**第 1 至 9 章共 51 项局部规格，均已在函数前提和平台契约下验证。** 每项的 `status` 记录进度。`verified` 覆盖共享 Rust 代码的契约和相应模型，汇编、实际设备和 RV64 机器码的边界见[双编译方案](02-dual-build.md)。系统性质按已证明的范围单独标为 `partial`。`stage` 保留原规划中的开发顺序。

[规格索引](data/specs.json) 中的 `anchor` 和 `source` 保留原版代码位置。`evidence` 列出实际分支中的实现、证明和测试路径。可在项目根目录直接查看，无需切换分支。

```bash
git -C rCore show ch1-rattle:os/src/kernel/boot.rs
git -C rCore show ch2-rattle:verification/proofs/Lib.antt
git -C rCore show ch3-rattle:verification/proofs/Scheduler.antt
git -C rCore show ch4-rattle:verification/proofs/Isolation.antt
git -C rCore show ch5-rattle:verification/proofs/System.antt
git -C rCore show ch6-rattle:verification/proofs/IoSystem.antt
git -C rCore show ch7-rattle:verification/proofs/Signal.antt
git -C rCore show ch8-rattle:verification/proofs/Sync.antt
git -C rCore show ch8-rattle:verification/proofs/Deadlock.antt
```

下文路径相对于对应的 `rCore` 分支。在相应分支的 `os/` 下运行 `make verify` 做正式证明。运行 `make check` 还会执行 `verification/run.py` 中的变异测试，逐项检查错误实现是否在指定目标上被拒绝。

**边界记号**　B 为引导、构建与装载，M 为内存权限、映射和布局，H 为特权寄存器、中断与上下文切换，I 为 SBI、控制台和 MMIO，S 为单核调度、借用和干扰条件，D 为块设备、缓存和持久化。

## ch1　启动与内存准备

`ch1-rattle` 的 `os/src/main.rs` 与 `verification/main.rt` 都调用 `kernel::boot::run`。验证模型在记录退出命令后返回，真实平台向设备提交命令。下面三项覆盖提交命令前的共享逻辑。

### C1.1　退出编码 · 已验证

`os/src/kernel/exit.rs` · `verification/properties/exit.rt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/476dce52b6850fa4439b42f179a5ef5e6c2549aa/os/src/boards/qemu.rs) · 边界 B、I

- **前提**　输入为任意 `u32`。设备是否执行命令由平台负责。
- **已证**　`encode` 取输入低 16 位作为结果高半字，低半字固定为 `0x3333`。`exit_word` 原样传递成功 `0x5555`、失败 `0x13333`、重置 `0x7777` 三个命令，其他输入调用 `encode`。
- **反例与边界**　把低半字改为 `0x3334` 会违反 `low` 后置条件。组合性质还检查 `0x10001` 编码为 `0x13333`。

### C1.2　清零窗口 · 已验证

`os/src/kernel/bss.rs` · `verification/proofs/Invariants.antt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/476dce52b6850fa4439b42f179a5ef5e6c2549aa/os/src/main.rs) · 边界 B、M

- **前提**　平台处于冷启动阶段，清零游标和终点与有序区间 `[sbss, ebss)` 一致。部署时该区间独占、可写且与启动栈分离。
- **已证**　`bss::clear` 按地址递增，每个字节恰好请求写零一次，以剩余字节数证明终止。返回时，任意观察地址在区间内读到零，区间外保持原值。该结论只描述清零结束时的内存。
- **反例与边界**　覆盖空区间和恰等于终点的地址。跳过末字节、重复写入或向终点写入均违反契约或循环不变量。

### C1.3　启动顺序 · 已验证

`os/src/kernel/boot.rs` · `verification/specs/Lib.antt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/476dce52b6850fa4439b42f179a5ef5e6c2549aa/os/src/main.rs) · 边界 B、M、I

- **前提**　满足 C1.2 的入口条件，日志阈值 `ceiling` 在 0 到 5 之间，且与平台初始 `pending` 一致。panic 使用独立的诊断上下文。
- **已证**　`boot::run` 依次清空 BSS、初始化日志、打印问候、按阈值提交段日志，最后请求一次 `0x5555`。模型检查格式串、实参数量和地址顺序。进入 `panic::fail` 后，先报告错误，再请求 `0x13333`。
- **反例与边界**　提前初始化日志、调换启动栈端点、重复请求退出或跳过 panic 报告均被拒绝。设备输出和 MMIO 写入另由 QEMU 观察。

## ch2　批处理与 Trap

`ch2-rattle` 复用清零和日志契约，启动后安装 Trap 向量并创建批次。验证入口检查首次调度。后续 Trap 的原因与寄存器作为环境输入，由函数契约独立验证。[系统目标 S1](04-system.md) 标为 `partial`，已覆盖单步精化、有限合法路径和指定组合场景。真实硬件完整执行轨迹和任意用户程序最终退出仍在证明范围之外。

### C2.1　批次游标 · 已验证

`os/src/kernel/batch.rs` · `verification/proofs/Lib.antt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/d3beecc25e6b860ddcad15b90d1c7b46eff60ed6/os/src/batch.rs) · 边界 B、S、I

- **前提**　单核执行，独占批次状态。调度时批次合法且处于待选阶段，`i = next ≤ total = n ≤ 16`，平台装载次数为 `i`，尚未请求关机。链接表提供 `n + 1` 个有效边界。
- **已证**　`Batch::dispatch` 在 `i < n` 时仅请求装载应用 `i` 并将游标加一。在 `i = n` 时直接请求 `0x5555`。`batch_prefix` 和 `no_replay` 证明任意有限合法迁移中游标不倒退，两次成功启动的应用编号严格递增。
- **反例与边界**　空批次直接关机，满批次可启动 16 个应用。游标不动或一次加二均违反 `Step` 后置条件。

### C2.2　装载与初始现场 · 已验证

`os/src/kernel/loader.rs` · `verification/properties/loader.rt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/d3beecc25e6b860ddcad15b90d1c7b46eff60ed6/os/src/batch.rs) · 边界 B、M、H

- **前提**　源镜像可读，长度与平台记录一致且不超过 `0x20000`，与独占的目标窗口分离。本次清零和复制计数均从零开始，尚未同步指令。用户栈和入口有效。
- **已证**　`loader::load` 先清空 `[0x80400000, 0x80420000)`，再复制镜像并请求 `fence.i`。前缀等于源字节，尾部为零，窗口外不变。`prepare` 使用入口 `0x80400000` 和本次栈顶。`app_init_context` 清除 SPP，除 SP 外的通用寄存器槽均初始化为零。
- **反例与边界**　`shorter_image` 检查长镜像换短镜像后旧尾部清零。提前同步、漏掉同步或保留 SPP 均被拒绝。

### C2.3　Trap 与 ECALL 决策 · 已验证

`os/src/kernel/trap/mod.rs` · `verification/properties/trap.rt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/d3beecc25e6b860ddcad15b90d1c7b46eff60ed6/os/src/trap/mod.rs) · 边界 H、S

- **前提**　批次合法且正在运行，平台提供保存完整的寄存器现场和原始 `scause`，本次调用的事件记录为空。用户 ECALL 的 `sepc + 4` 可表示。
- **已证**　`trap::handle` 对用户 ECALL 使用旧 `a7` 和 `a0…a2` 分派调用，先使 `sepc` 加 4，仅在 `write` 成功时回写 `a0`。非 ECALL 保持保存帧不变。`Batch::on_trap` 对 StoreFault、StorePageFault 和 IllegalInstruction 转入待选状态，其他非 ECALL 进入失败状态。
- **反例与边界**　把 PC 增量改为 2、交换参数、将非法指令误判为可返回的写操作均被拒绝。完整原因码还能区分低位相同的中断与异常。

### C2.4　write 与 exit · 已验证

`os/src/kernel/syscall/mod.rs` · `verification/properties/trap.rt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/d3beecc25e6b860ddcad15b90d1c7b46eff60ed6/os/src/syscall/mod.rs) · 边界 M、I、H

- **前提**　每次调用使用新的事件记录。部署时成功写入要求用户缓冲区范围可读、长度有效且内容为合法 UTF-8。地址有效性和解码由平台承担。
- **已证**　`write`（64）在 `fd = 1` 时提交从旧 `a1` 开始、长为旧 `a2` 的输出请求，返回该长度。错误 fd 仅请求 trace。`exit`（93）将旧 `a0` 的低 32 位解释为有符号退出码，转入待选状态。错误 fd 和未知调用均进入失败状态。
- **反例与边界**　调换写请求的地址与长度、丢弃退出码、让未知调用返回成功均被拒绝。真实平台在失败分支触发 panic。QEMU 另用调用号 124 检查错误报告和失败退出。

## ch3　任务与计数

`ch3-rattle` 将共享实现、平台模型和 AnTT 定理分开检查。下面的槽号、栈地址与寄存器都指向同一个单 hart 模型。用户态与内核态的两套现场以及 S2 的有限步归纳见[系统性质](04-system.md)。

### C3.1　驻留布局 · 已验证

`os/src/kernel/loader.rs` · `verification/properties/loader.rt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/ff7c51b96973ff36cb5c34a8008e3a2c88137f50/os/src/loader.rs) · 边界 B、M、H

- **前提**　应用数 `1 ≤ n ≤ 16`，单个镜像长度不超过 `0x20000`。内核、镜像源和连续的用户栈、内核栈位于 `0x80400000` 之前。平台提供互不冲突的可读源与独占可写的目标。
- **已证**　`loader::entry(i)` 等于 `0x80400000 + i × 0x20000`，各槽互不重叠，末端不超过 `0x80600000`。`load_all` 只安装有效前缀，复制镜像、清零尾部、保持窗口外字节，最后请求一次 `fence.i`。`context::initial` 建立用户入口、独立的栈顶和以 `__restore` 为返回地址的内核现场。`populate` 逐槽初始化并证明整张表满足 `BankOk`。
- **反例与边界**　任取任务、槽内偏移和源字节，`resident` 区分镜像前缀和补零区。部署额外检查 ELF 含 BSS 的装载范围。物理窗口分开无法阻止用户程序写入其他任务的内存。

### C3.2　循环选择 · 已验证

`os/src/kernel/task.rs` · `verification/properties/scheduler.rt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/ff7c51b96973ff36cb5c34a8008e3a2c88137f50/os/src/task/mod.rs) · 边界 S

- **前提**　任务数 `1 ≤ total ≤ 16`，当前编号在有效范围内。选择前已按本次调度原因更新退出位。
- **已证**　`Scheduler::find_next` 从距离 1 扫描到 `total`，选择第一个未退出的有效任务。`First` 约束所有更近的槽均已退出。`nearest` 和 `self_only` 说明只有当前任务独自存活时才能回选自己。结果为 `DONE = 16` 当且仅当所有有效任务均已退出。
- **反例与边界**　`wrap` 检查任务 0 退出后，任务 2 跳过它回到 1。物理表中其余槽的退出位即使为零也不会入选。`only_task` 先检查自切换，再检查最后一次退出。

### C3.3　让出与退出 · 已验证

`os/src/kernel/dispatch.rs` · `verification/proofs/Machine.antt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/ff7c51b96973ff36cb5c34a8008e3a2c88137f50/os/src/task/mod.rs) · 边界 S、H、M

- **前提**　单 hart、无嵌套干扰，任务正在运行。初始现场表由 `populate` 建立，后续内核执行遵守同一任务的栈边界。ECALL 的 `sepc + 4` 可表示。
- **已证**　`dispatch::on_trap` 对让出、时钟抢占保留当前任务，对退出或指定异常标记退出。`Handoff` 先保存旧任务再加载新任务。任意有限合法切换后，活动现场唯一属于新 `current`，已退出任务不能再次恢复。让出任务在恢复后才把 `a0` 写成零。
- **反例与边界**　同槽切换取回刚保存的值。其间其他任务可多次切换，只要没有覆盖挂起槽，再选中时即恢复原来的 14 个字。无候选时进入完成路径，部署保留原版 panic。真实栈展开和借用释放仍由平台负责。

### C3.4　trace 计数 · 已验证

`os/src/kernel/syscall/count.rs` · `verification/properties/trap.rt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/ff7c51b96973ff36cb5c34a8008e3a2c88137f50/os/src/syscall/mod.rs) · 边界 S、M

- **前提**　平台为当前任务独占提供一行 411 个 `u64` 计数器和空的事件记录。读写用户字节须满足地址权限和无冲突别名条件。
- **已证**　每次用户 ECALL 在分发前给当前行中对应的有效编号加一，溢出时回绕。其他编号保持原值。`trace(2, 410, 0)` 包含本次查询，查询编号大于 410 返回零。读写请求按单字节处理，非法请求返回 `-1`。
- **反例与边界**　`two_tasks` 在两个独立的计数行上检查同号查询。`trace_read_back` 检查无中间写入时可以读回先前写入的低 8 位。部署按旧 `current` 选行，用户裸地址的有效性由调用者保证。

### C3.5　时钟与抢占请求 · 已验证

`os/src/kernel/timer.rs` · `verification/properties/timer.rt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/ff7c51b96973ff36cb5c34a8008e3a2c88137f50/os/src/timer.rs) · 边界 H、S、I

- **前提**　平台委托 S 态时钟中断。周期为正，模型按给定快照推进时间，每次推进均需在 64 位范围内。QEMU virt 使用 10 MHz 时基和 100 Hz 调度周期。
- **已证**　启动开启 STIE 并设定首个期限。到期后请求挂起，U 态可接收，S 态另受 SIE 控制。处理时钟中断时先按新快照加周期重新设定期限并清除挂起请求，再轮转调度。时钟中断保持用户帧和系统调用计数。
- **反例与边界**　`deferred` 区分到期与允许投递。`scause = 5` 和 `2^63 + 5` 走不同路径。超出计数范围的期限饱和到 `u64::MAX`。实际 SBI 效果、中断延迟及调度公平性均依赖环境。

## ch4　页帧、映射与权限

本章在 `ch4-rattle` 上验证。系统性质及平台假设见[第四章模型与证明](07-ch4-design.md)。

### C4.1　Sv39 地址分解 · 已验证

`os/src/kernel/mm/walk.rs` · `verification/specs/Walk.antt` · `verification/properties/walk.rt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a76f106153b95fd7c0ad85f1e6b9f2da0472b104/os/src/mm/address.rs) · 边界 M

- **前提**　64 位地址，Sv39 三级页表，4 KiB 页。
- **已证**　规范地址经三级 9 位索引、12 位偏移和符号扩展重组后等于原值。用户翻译拒绝非规范地址。
- **反例与边界**　高半区、零、页尾、非规范高位、交换两级索引。

### C4.2　物理帧分配与归还 · 已验证

`os/src/kernel/mm/frames.rs` · `verification/proofs/Frames.antt` · `verification/properties/frames.rt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a76f106153b95fd7c0ad85f1e6b9f2da0472b104/os/src/mm/frame_allocator.rs) · 边界 M

- **前提**　分配区间有界，游标在区间内，回收栈合法且无重复，归还满足在用条件。
- **已证**　优先复用回收栈顶，栈空才推进游标，耗尽可判定。交付前清零 4096 字节。对有限分配与归还路径，not_reissued 排除在用帧未经归还被二次发放。
- **反例与边界**　重复归还、越界帧、错误的分配优先级。实际容器与析构遵守 HAL 契约是前提。

### C4.3　访问资格 · 已验证

`os/src/kernel/mm/walk.rs` · `os/src/kernel/mm/pte.rs` · `verification/specs/Walk.antt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a76f106153b95fd7c0ad85f1e6b9f2da0472b104/os/src/mm/page_table.rs) · 边界 M

- **前提**　观察期间页表稳定，中间表项指向可读表页，读表遵守 HAL 契约。
- **已证**　逐级查询区分可达槽和有效叶项。translate_user 检查规范地址、V、U 和全部请求位，成功时保留页内偏移。另证 PTE 编码、禁止覆盖和清叶，以及硬件叶项判定。
- **反例与边界**　可达空槽、只读页请求写。W=1 且 R=0 可以通过软件写位检查，硬件叶项判定拒绝。

### C4.4　匿名映射与部分失败 · 已验证

`os/src/kernel/mm/frames.rs` · `os/src/hal/frames.rs` · `verification/properties/frames.rt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a76f106153b95fd7c0ad85f1e6b9f2da0472b104/os/src/mm/memory_set.rs) · 边界 M

- **前提**　逐页安装从空闲游标开始，页表与分配适配器满足 Pages 和 LeafView 契约。
- **已证**　检查对齐、权限、加法、规范地址与特权页边界。预检发现冲突时保持原状态。发布返回首个未装页号，已装前缀具有请求标志和 V，给出中间表页数上界及部分段的记录范围。
- **反例与边界**　第二页或中间表分配失败时可能已有映射和未发布的数据帧。失败不会自动回滚。

### C4.5　撤销与堆边界 · 已验证

`os/src/kernel/mm/frames.rs` · `verification/specs/Frames.antt` · `verification/properties/frames.rt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a76f106153b95fd7c0ad85f1e6b9f2da0472b104/os/src/task/task.rs) · 边界 M、H

- **前提**　段元数据与持帧记录由平台提供。堆位于低半区，增量来自有符号 32 位参数。
- **已证**　非空撤销要求匹配完整匿名段且各页有效。先清叶再释放，缺页拒绝时保持原状态。sbrk 检查上下界并按向上取整的页界调整，成功报告旧 break，失败不提交新 break。
- **反例与边界**　跨段撤销、堆底以下、同页微调、增长冲突。部分扩展失败可能保留已装页。

### C4.6　跨页用户缓冲 · 已验证

`os/src/kernel/mm/walk.rs` · `os/src/kernel/syscall.rs` · `verification/properties/walk.rt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a76f106153b95fd7c0ad85f1e6b9f2da0472b104/os/src/mm/page_table.rs) · 边界 M

- **前提**　映射稳定，物理读写遵守观察地址契约，输出各片段符合 UTF-8 要求。
- **已证**　trace 按权限访问一个字节。get_time 先检查全部目标页，拒绝时用户字节不变，成功按页写入 16 字节。write 先预检可读性，再按页输出。分发前更新调用计数。
- **反例与边界**　从页内偏移 4090 分为 6 和 10 字节，物理帧可以不相邻。末页只读、地址溢出、最后一字节。

### C4.7　ELF 到新地址空间 · 已验证

`os/src/kernel/mm/elf.rs` · `verification/specs/Elf.antt` · `verification/properties/elf.rt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a76f106153b95fd7c0ad85f1e6b9f2da0472b104/os/src/mm/memory_set.rs) · 边界 M、B、H

- **前提**　平台提供正确的 ELF 段元数据与文件字节，按序处理加载段，分配成功。
- **已证**　检查段的对齐、顺序、长度、可执行入口覆盖，计算 U/R/W/X。逐页复制文件内容并将余下字节置零。栈前留一页间隔，栈占两页。恢复前另检查跳板与 Trap 页。
- **反例与边界**　段重叠、文件越界、不可执行入口、页尾残留、错误的特权页权限。原始 ELF 解析与容器操作仍在平台侧。

## ch5　进程与调度

本章在 `ch5-rattle` 上验证。进程、地址空间和调度的组合关系见[第五章模型与证明](08-ch5-design.md)。

### C5.1　fork 与发布 · 已验证

`os/src/kernel/process.rs` · `os/src/kernel/mm/frames.rs` · `verification/properties/process.rt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a6cba0264286daffb91e07d4bb7af5a6dfba1ac3/os/src/task/task.rs) · 边界 M、S、H

- **前提**　父进程现场已经前移 PC，区域和源帧稳定，私有页分配成功，子进程尚未发布。
- **已证**　复制区间检查源、目标帧不同，目标字节初始等于源字节。子进程修正内核栈顶并返回 0，父进程返回子 PID。先登记父子关系，再发布一次。
- **反例与边界**　源目标别名、漏复制、子进程继承父返回值或重复入队。跳板共享，用户数据页与 Trap 页私有。实际分配与容器由平台保证。

### C5.2　exec 与 spawn · 已验证

`os/src/kernel/syscall.rs` · `os/src/kernel/process.rs` · `os/src/hal/process.rs` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a6cba0264286daffb91e07d4bb7af5a6dfba1ac3/os/src/task/task.rs) · 边界 M、B、S、H

- **前提**　目录和 ELF 元数据有效，用户根稳定。成功替换前已准备好新的地址空间和独立的 Trap 页。
- **已证**　按候选名长度检查可读字节与结尾 NUL。spawn 使用新现场和默认调度参数。exec 在保留 PID 的同时切换根与 Trap 页，重置堆到新栈顶，再退役旧镜像。
- **反例与边界**　跨页名称、缺少 NUL、错误的根或 Trap、扩堆后替换镜像。查找失败返回 -1，实际 ELF 解析和装载资源由平台保证。

### C5.3　stride 选择 · 已验证

`os/src/kernel/task.rs` · `os/src/hal/sched.rs` · `verification/specs/Switch.antt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a6cba0264286daffb91e07d4bb7af5a6dfba1ac3/os/src/task/manager.rs) · 边界 S

- **前提**　就绪队列快照稳定，优先级在 2 到 isize::MAX 之间，本次加法不溢出。
- **已证**　选择队列中最早的最小 stride，仅对选中进程增加 65536 / priority，其他条目的编号、优先级、分值和次序保持。空队列不变。
- **反例与边界**　相同 stride、空队列、负优先级和最高优先级。步长可为零，不能据此推出无饥饿或长期比例公平。

### C5.4　退出与孤儿接管 · 已验证

`os/src/kernel/process.rs` · `os/src/platform/task/mod.rs` · `verification/specs/Process.antt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a6cba0264286daffb91e07d4bb7af5a6dfba1ac3/os/src/task/mod.rs) · 边界 S、M

- **前提**　PID 0 存活，当前非初始进程具有合法父子关系，退出期间无并发修改。
- **已证**　记录退出码并依次转交子女。合法迁移保持父子双向一致、父代更早及父进程唯一。旧镜像退役后不能再次执行。
- **反例与边界**　遗漏子女、提交前回收、恢复旧镜像。PID 0 退出沿用完成 panic。PID 与栈的实际释放依赖最后一个强引用的析构。

### C5.5　选择可等待子进程 · 已验证

`os/src/kernel/process.rs` · `os/src/kernel/syscall.rs` · `verification/proofs/Process.antt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a6cba0264286daffb91e07d4bb7af5a6dfba1ac3/os/src/syscall/process.rs) · 边界 S、M

- **前提**　子进程列表和退出状态稳定，选择指定 PID 或任意子进程。写回期间父进程页表稳定。
- **已证**　无匹配与尚未退出分别对应 -1 和 -2。选择首个匹配 Zombie。完整写入 4 字节退出码后才移除，失败保持可等待。同一代进程至多回收一次。
- **反例与边界**　只读尾页、跨非连续帧的负退出码、重试、二次等待和 PID 复用。等待调用的返回值与写入的退出码分开观察。

### C5.6　映射失败与回滚 · 已验证

`os/src/kernel/mm/frames.rs` · `os/src/hal/frames.rs` · `verification/properties/frames.rt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a6cba0264286daffb91e07d4bb7af5a6dfba1ac3/os/src/mm/memory_set.rs) · 边界 M、H

- **前提**　请求区间有效，段构造从无暂存帧的状态开始，页表和帧端口满足单核互斥契约。
- **已证**　冲突时保持原状。中途失败撤销已安装前缀、取消暂存并归还本次数据帧。成功才提交整段或新的堆边界。
- **反例与边界**　申请中途耗尽，随后在相同起点重新映射。允许保留新分配的中间表页和不同的帧回收次序。第四章的部分构建行为另见 C4.4。

## ch6　文件与描述符

`ch6-rattle` 同时提取内核、HAL 和 easy-fs 的共享算法。`kernel/block.rs` 与 `proofs/Device.antt` 检查单个 512 字节请求的方向、扇区边界、完成条件和 DMA 写入范围。设备实际响应和磁盘访问成功由平台保证。详见[第六章模型与证明](09-ch6-design.md)。

### C6.1　块位图 · 已验证

`easy-fs/src/verified/bitmap.rs` · `easy-fs/src/verified/layout.rs` · `easy-fs/src/verified/cache.rs` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/02b58b76918d1da3dbda9edec411e8bda48d282d/easy-fs/src/bitmap.rs) · 边界 D、S

- **前提**　以实际可用块数限定有效位，位图读写串行，容量和磁盘布局满足端口契约。
- **已证**　分配选首个空位且只置该位，耗尽时保持原状。归还只清除有效的已占用位。有效位号与数据扇区号可互换，缓存优先命中，写回完成后才清脏位。
- **反例与边界**　跨字和跨扇区、最后有效位、重复归还。16 MiB 镜像的数据位图有 1034 个尾位不能分配。上层写满磁盘的错误恢复未覆盖。

### C6.2　文件内容和索引 · 已验证

`easy-fs/src/verified/inode.rs` · `easy-fs/src/verified/layout.rs` · `verification/proofs/Storage.antt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/02b58b76918d1da3dbda9edec411e8bda48d282d/easy-fs/src/vfs.rs) · 边界 D、M

- **前提**　文件大小不超过 8467968 字节，索引和分配映射合法，扩容资源充足，块操作成功。
- **已证**　直接、一级和二级索引的路径对应唯一分配序号。扩容遍历新增后缀，清空按序收集数据块和索引块。合法回收迁移释放目标区间，保持其他映射。传输按扇区分段，复制长度受请求和文件末尾限制。
- **反例与边界**　检查逻辑块 26/27、154/155、282/283，跨扇区短读与 EOF。RV64 另测 284 个数据块及 4 个索引块，删除后两张位图均恢复到测试前的值。

### C6.3　目录与硬链接 · 已验证

`easy-fs/src/verified/directory.rs` · `easy-fs/src/verified/vfs.rs` · `verification/proofs/Directory.antt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/02b58b76918d1da3dbda9edec411e8bda48d282d/easy-fs/src/vfs.rs) · 边界 D、S

- **前提**　单挂载、目录串行更新，名称的有限集合无重复，起始链接数等于有效名称数。
- **已证**　查找跳过空槽，插入选首个空槽或追加。合法迁移保持普通文件的链接数与名称数相等。删除非末项保留代次，删除末项先使旧句柄失效，再回收文件块和 inode。
- **反例与边界**　重名、缺名、27 字节上限和代次溢出。数字 inode 复用后，旧 FD 的 read、write、fstat 返回 -1，仍可 close。

### C6.4　打开与文件偏移 · 已验证

`os/src/kernel/fs/open.rs` · `os/src/kernel/fs/inode.rs` · `verification/specs/Files.antt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/02b58b76918d1da3dbda9edec411e8bda48d282d/os/src/fs/inode.rs) · 边界 D、M、S

- **前提**　页表和打开对象在传输中稳定，平台按权限访问完整用户区间，文件大小与数据一致。
- **已证**　每次成功 open 产生独立偏移 0。CREATE 或 TRUNC 命中已有文件会清空内容，保留其身份和其他打开对象的偏移。读写只按实传长度推进该对象，短读受 EOF 限制，拒绝访问不提交片段。
- **反例与边界**　截断后旧偏移可超过 EOF，非空写入时补零。另测短读、零长写、跨页请求及只读尾页。

### C6.5　文件描述符和进程 · 已验证

`os/src/kernel/fs/fd.rs` · `os/src/kernel/fs/stat.rs` · `os/src/hal/fs.rs` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/02b58b76918d1da3dbda9edec411e8bda48d282d/os/src/syscall/fs.rs) · 边界 D、M、S

- **前提**　进程和 FD 表有效，打开对象身份稳定，表容量充足，用户访问与引用操作履行契约。
- **已证**　发布选最小空槽，关闭仅清对应槽。fork 复制槽并共享打开对象，exec 保留表，spawn 初始化标准流，exit 清表。fstat 验证 80 字节编码与完整目的区间的写权限。
- **反例与边界**　复用关闭的标准流槽，子进程关闭后父进程仍可继续读。跨页 fstat 在末页只读时不写首段。

## ch7　通信与信号

`ch7-rattle` 扩展 `IoSystem.Run` 的端点动作，用 `Signal.During` 描述用户信号处理期间的事件。另由 `kernel/argv.rs` 和 `verification/proofs/Argv.antt` 检查参数数组、栈内指针和终止字节。参见[第七章](10-ch7-design.md)。

### C7.1　环形缓冲 · 已验证

`os/src/kernel/fs/pipe.rs` · `os/src/hal/fs.rs` · `verification/platform/fs/pipe.rt`

- **前提**　容量 32，head < 32，used ≤ 32，入环有空位，出环有数据。
- **已证**　可读量与可写量之和为 32。入环保留旧前缀，出环取队首并保留后缀。回绕保持 FIFO。
- **反例与边界**　写满取一再写一，漏掉存储或错误推进头指针会破坏契约。

### C7.2　阻塞、短读与 EOF · 已验证

`os/src/kernel/fs/pipe.rs` · `os/src/platform/syscall/fs.rs` · `verification/properties/pipe.rt`

- **前提**　正长度请求，方向正确，用户缓冲有效，写端存活由实际引用给出，让出前释放借用。
- **已证**　空且有写者时读等待，满写等待。单步等待不改变进度。最后一个写端消失后继续排空，再返回累计读量。证明已完成动作的字节序。
- **反例与边界**　父进程关闭写端但子进程仍持有。请求 112 字节时读出 97 字节，下一次读取返回 0。

### C7.3　pipe、dup 与 close · 已验证

`os/src/kernel/fs/pipe.rs` · `os/src/kernel/fs/fd.rs` · `os/src/kernel/record.rs`

- **前提**　FD 资源充足，端点身份新鲜且不同，页表稳定，单线程进程在阻塞期间保留 FD。
- **已证**　预检整段输出后依次发布读写端，两槽不同。dup 共享对象并选最小空槽，close 仅清一个槽。fork、exec 和退出遵守端点生命周期。
- **反例与边界**　第二页只读时用户记录与 FD 表不变。重定向复用 FD 0 或 1。最后一个写者退出后读端才能排空。

### C7.4　信号置位与屏蔽 · 已验证

`os/src/kernel/signal.rs` · `os/src/kernel/record.rs` · `os/src/platform/task/manager.rs`

- **前提**　活进程索引符合发布和退出事件，用户地址翻译和动作表读写满足契约。
- **已证**　索引匹配活进程代次。移位前检查编号，重复置位失败且状态不变。替换屏蔽字返回旧值并保留 pending。动作交换失败不更改表和输出。
- **反例与边界**　掩码当作编号，跨页或重叠动作记录，退出后回收前发送信号，PID 复用。

### C7.5　信号返回路径 · 已验证

`os/src/kernel/signal.rs` · `os/src/kernel/trap.rs` · `verification/properties/signal.rt`

- **前提**　用户信号处理不嵌套，原镜像仍存活，有有效备份，当前用户态和返回页表满足恢复门控条件。
- **已证**　投递时备份完整现场，仅改 sepc 和 a0。sigreturn 一次性恢复备份并返回原 a0。重新扫描允许直接返回时保持用户根和原寄存器现场。
- **反例与边界**　重复 sigreturn、新信号延后、处理期间 exec、屏蔽字 1024 经统一写回后仍为原值。

## ch8　线程与资源

`ch8-rattle` 将调度单位改为线程。同一进程内的线程共享页表、文件表、信号和同步对象。线程分别拥有 Trap 页、内核栈和待恢复的现场。下列契约与 AnTT 定理共同支持 [S8 和 S9](04-system.md)，运行时的引用管理、等待队列与时钟假设见[第八章](11-ch8-design.md)。

### C8.1　线程队列与等待 · 已验证

`os/src/kernel/task.rs` · `verification/proofs/Switch.antt` · `verification/properties/thread.rt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/src/task/manager.rs) · 边界 S、M、H

- **前提**　就绪队列无重复且恰好包含可调度线程，阻塞登记与唤醒匹配，`waittid` 的目标下标在当前进程的槽表内。
- **已证**　首次恢复的 PC、SP、a0 和 sscratch 分别匹配入口、线程栈顶、参数和该 TID 的 Trap 页地址。`fetch` 取队首并保持余项顺序，阻塞线程不能被选中，匹配的唤醒消耗一次登记。`task::wait` 对自身或空槽返回 `-1`，未退出返回 `-2`，仅对已退出的其他线程给出清槽标志和原退出码。
- **反例与边界**　退出码本身也能是 `-1` 或 `-2`，内核用单独的标志决定清槽。退出时即归还 TID，复用可覆盖尚未读取的退出码。越界索引可 panic。

### C8.2　互斥锁与交接 · 已验证

`os/src/kernel/sync.rs` · `os/src/platform/sync/mutex.rs` · `verification/proofs/Sync.antt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/src/sync/mutex.rs) · 边界 S

- **前提**　锁非递归，由持有者释放。等待者身份唯一且入队有空间。单 hart 上内核临界区不被抢占。
- **已证**　锁空闲时授予当前线程。自旋型争用让出再试，阻塞型争用排到队尾。释放时若有等待者，直接交给队首并保持占用。`exclusive` 证明从空锁开始的任意合法有限轨迹中，每一步至多有一名所有者。
- **反例与边界**　队首获授后即使尚未运行，第三个线程也不能取得这把锁。只有空队列释放才清除占用位。

### C8.3　信号量 · 已验证

`os/src/kernel/sync.rs` · `os/src/platform/sync/semaphore.rs` · `verification/proofs/Sync.antt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/src/sync/semaphore.rs) · 边界 S

- **前提**　初值在有符号 64 位非负范围内，增减不溢出，等待队列有空间，等待者没有被异步移除。
- **已证**　用 `c` 表示有符号计数，内核保存 `c + 2^63`。获准的 `down` 先减一，结果为负就入队。`up` 增一后若 `c ≤ 0` 就交给队首。稳定状态下等待数为 `max(0, −c)`，可用数为 `max(0, c)`。
- **反例与边界**　从 `-1` 增至 0 仍须唤醒一人。允许其他线程发出 `up`，可用量与持有量之和未必恒定。

### C8.4　条件变量 · 已验证

`os/src/kernel/sync.rs` · `os/src/hal/sync.rs` · `verification/proofs/Sync.antt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/src/sync/condvar.rs) · 边界 S

- **前提**　调用者持有关联锁。平台保证解锁到登记阻塞之间无切换，恢复时对应的通知已经发生，关联锁和条件变量仍有效。
- **已证**　`wait` 按释放、登记、阻塞和重获锁的顺序执行。`signal` 对空队列无效，否则仅通知队首。若登记时前方有 `k` 人，此后新到者不能抢在该线程之前，前方 `k` 人被通知后的下一次通知选中它。
- **反例与边界**　通知不携带锁。线程醒来后可能再次阻塞，只有重获锁才能返回。证明不要求一定有人发出通知。

### C8.5　安全序列判定 · 已验证

`os/src/kernel/deadlock.rs` · `verification/specs/Deadlock.antt` · `verification/proofs/Deadlock.antt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/src/sync/deadlock.rs) · 边界 S

- **前提**　每次只检查一个进程的一类资源。矩阵行列、资源下标和计数有效，每行至多请求一种资源的一个单位。平台提供独立的模拟副本。
- **已证**　`is_safe` 返回真当且仅当存在能依次完成快照中所有剩余行的排列。无请求或所需资源可用时可选该行，选中后只归还一次原分配。未完成行数严格下降，扫描过程不修改实际分配。
- **反例与边界**　空表可完成。后一行归还资源可使前一行具备条件。若仍有未完成行且找不到可选行，则不存在完整序列。

### C8.6　检测开关与拒绝 · 已验证

`os/src/kernel/deadlock.rs` · `os/src/platform/syscall/sync.rs` · `verification/proofs/Deadlock.antt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/src/syscall/sync.rs) · 边界 S

- **前提**　互斥锁和信号量各有独立检测器。受检申请的对象有效，补齐空行后当前线程的请求槽原为空，试探与提交之间无干扰。
- **已证**　469 传 0 同时关闭两类检测，传 1 仅在两类快照都安全时开启。失败返回 `-1`，两个开关不变。受检申请被拒绝时，清除试探请求并保持原分配与可用量，拒绝码为 `-0xDEAD`。
- **反例与边界**　拒绝后可重新检测。条件变量重取锁只登记请求，绕过安全判定。退出时清除线程记录不会自动归还资源。

### C8.7　定时唤醒 · 已验证

`os/src/kernel/timer.rs` · `os/src/hal/timer.rs` · `verification/properties/thread.rt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/src/timer.rs) · 边界 S、H

- **前提**　时钟单调，一次检查使用固定毫秒快照。堆顶为最早期限，每次取出只消费一个登记，取消以线程实例为准。
- **已证**　`millis` 将计数器读数除以 12500。对任意一项登记，若它仍在堆中且期限不晚于快照，`drain` 将其移除并交付一次。未来项保持原状，已取消项不会再次交付。
- **反例与边界**　同一时刻到期的多项允许任意先后。同一快照再次检查不能重复交付。时钟中断是否及时到达、就绪线程何时运行依赖环境。

## ch9　中断、异步 I/O 与网络

[第九章设计](12-ch9-design.md) 说明 RV64 驱动、共享 Rust 和验证模型的分工。以下按实际调用路径列出规格。原版链接指向课程版本，运行对照使用修正了设备接线和 DMA 生命周期的本地 `ch9`。

### C9.1　启动与异步开关 · 已验证

`os/src/kernel/boot.rs` · `os/src/kernel/bss.rs` · `verification/properties/memory.rt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/1e2b177c96fc48b900df8234dfba22c066b78fbb/os/src/main.rs) · 边界 B、M、S

- **前提**　单 hart，链接器给出有效的半开 BSS 区间。启动 HAL 的每个操作成功后才返回。
- **已证**　清零区间内字节，保留观察到的区间外字节。先读取设备树再激活内存，依次初始化 UART、日志、GPU、键鼠、Trap、定时器和 PLIC。挂载与加载 initproc 完成后才开启异步块 I/O。
- **反例与边界**　删掉 create_init 会违反 enable_async 的前提。空 BSS 不执行写入。设备树解析与实际启动顺序由平台和 GDB 共同核对。

### C9.2　两种 Trap 与定时唤醒 · 已验证

`os/src/kernel/trap.rs` · `os/src/kernel/timer.rs` · `os/src/kernel/syscall.rs` · `verification/properties/trap.rt` · `verification/properties/timer.rt` · `verification/properties/syscall.rt` · `verification/proofs/Trap.antt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/1e2b177c96fc48b900df8234dfba22c066b78fbb/os/src/trap/mod.rs) · 边界 H、M、S

- **前提**　中断来自合法的特权级，保存现场与时钟有效，频率至少为 1000 Hz，设定下次中断的加法可表示。
- **已证**　时钟中断先重设定时器并交付快照内到期项，仅从用户态进入时请求让出。外部中断进入设备分派。ECALL 前移 PC 四字节，读取 a7 及 a0 至 a2。嵌套屏蔽只在最外层恢复原 SIE。
- **反例与边界**　将内核时钟分支改为可抢占，或把到期比较改成严格小于都会失败。汇编保存与恢复分别用 37 字和 34 字现场检查。

### C9.3　PLIC 配置与同号完成 · 已验证

`os/src/kernel/interrupt.rs` · `verification/properties/interrupt.rt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/1e2b177c96fc48b900df8234dfba22c066b78fbb/os/src/boards/qemu.rs) · 边界 H、I

- **前提**　QEMU virt 的槽位与 MMIO 匹配。hart 0 的控制器可用，claim 给出当前待处理源，处理函数正常返回。
- **已证**　先配置 S/M 阈值 0 和 1，再以优先级 1 启用 5、6、8、10，最后开放外部中断。四个源分别交给鼠标、键盘、磁盘和 UART，处理后按领取的编号完成。
- **反例与边界**　遗漏键盘使 unmask 的前提不成立。未知源不执行 complete，实际入口保持 panic。GPU 和网卡未纳入这四个中断源。

### C9.4　连续 DMA 页与释放范围 · 已验证

`os/src/kernel/dma.rs` · `verification/properties/dma.rt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/1e2b177c96fc48b900df8234dfba22c066b78fbb/os/src/drivers/bus/virtio.rs) · 边界 M、D

- **前提**　请求的页数非零，页号可用 44 位表示，平台提供对应连续页并在设备使用期间持有它们。
- **已证**　分配成功等价于 current + pages < end，失败时游标不变。生成的页号降序排列，最低页乘 4096 为物理基址，升序释放第 i 页对应基址加 4096 × i。
- **反例与边界**　恰好触及上界仍要拒绝。实际帧持有、设备停止访问的时刻和物理连续性依赖平台。

### C9.5　异步块请求与描述符 · 已验证

`os/src/kernel/block.rs` · `verification/properties/block.rt` · `verification/proofs/Block.antt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/1e2b177c96fc48b900df8234dfba22c066b78fbb/os/src/drivers/block/virtio_blk.rs) · 边界 M、D、I、S

- **前提**　控制器拥有连续两页，空闲槽存在。提交使用有效的 512 字节缓冲区、独立响应字节和不与其他在途区域冲突的 DMA 地址。
- **已证**　五条三描述符链使用头号 0、3、6、9、12。同步分支等待完成。异步分支提交后按 token 登记，再解锁、切换、检查响应。完成路径只通知弹出项对应的等待者。
- **反例与边界**　改错 token、跳过释放锁或切换、缩短请求头间距会违反契约。设备是否完成和线程何时恢复取决于环境。

### C9.6　UART、键鼠与事件编码 · 已验证

`os/src/kernel/input.rs` · `os/src/kernel/fifo.rs` · `verification/properties/input.rt` · `verification/proofs/Input.antt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/1e2b177c96fc48b900df8234dfba22c066b78fbb/os/src/drivers/input/mod.rs) · 边界 H、I、S

- **前提**　每个输入源有独立队列。一次选择的输入是实际读取的非空状态，具体队列操作满足 Inbox 契约。
- **已证**　非空批次请求一次通知。event_get 优先选择键盘，键盘空时检查鼠标。事件类型、代码与值按 16、16、32 位无损拼接。key_pressed 观察 UART 字符队列。
- **反例与边界**　两个输入队列都有事件时先返回键盘。编码为全零的合法事件与空队列返回值相同，不能由 0 推断设备没有事件。

### C9.7　显存线性映射与刷新 · 已验证

`os/src/kernel/gpu.rs` · `os/src/kernel/mm/pte.rs` · `os/src/kernel/mm/walk.rs` · `verification/properties/gpu.rt` · `verification/properties/walk.rt` · `verification/proofs/Gpu.antt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/1e2b177c96fc48b900df8234dfba22c066b78fbb/os/src/drivers/gpu/mod.rs) · 边界 M、I

- **前提**　显存由设备持续持有，用户目标区间空闲。页表组合证明要求两级父节点链接有效，待写叶槽为空。
- **已证**　非空、按页对齐且位于内核 RAM 范围内的显存可映射到用户 0x10000000。任意区间内字节经三级翻译落在设备基址加相同偏移处，叶权限为 V/U/R/W。共享页在 fork 时免复制，刷新保留映射。
- **反例与边界**　错开对齐、越过内存上界时返回失败，平台保留断言。添加执行权限会违反 map 前提。屏幕像素通过 QEMU 实测。

### C9.8　端点选择与监听消费 · 已验证

`os/src/kernel/net/mod.rs` · `verification/properties/net.rt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/1e2b177c96fc48b900df8234dfba22c066b78fbb/os/src/net/socket.rs) · 边界 I、S

- **前提**　表的长度和槽位在查找期间稳定，解析得到的 IPv4 和端口代表实际收到的报文。
- **已证**　按远端 IP、本地端口、远端端口组成的键选择最小匹配下标。未命中返回表长。监听端口只匹配已登记的接收者，消费后同一登记不能重复使用。
- **反例与边界**　本地与远端端口对调或消费后仍保持已登记状态会失败。重复端点的行为遵循首次匹配，不保证端点全局唯一。

### C9.9　网络动作与报文交付 · 已验证

`os/src/kernel/net/mod.rs` · `os/src/kernel/fifo.rs` · `verification/proofs/Net.antt` · `verification/properties/net.rt` · [原版参考](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/1e2b177c96fc48b900df8234dfba22c066b78fbb/os/src/net/mod.rs) · 边界 I、M、S

- **前提**　网卡收发、协议解析和报文标识正确，读偏移不超过报文长度，队列有插入空间。
- **已证**　区分 SYN、FIN、纯 ACK 和数据动作。推入队尾、取出队首，空队列保持不变。多段读取的累计偏移等于总容量与报文剩余长度中较小者加起点。
- **反例与边界**　短缓冲只取得报文前缀，槽位复用重置历史。证明不包括 TCP 重传、完整连接状态机或必然到达。
