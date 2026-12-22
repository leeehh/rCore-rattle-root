# 03　内核规格与证明进度

[回到交接书](handoff.md) · [系统级组装](04-system.md) · [机器可读目录](data/specs.json)

**第 1 至 8 章共 42 项局部规格。前七章 35 项已在平台契约下验证，第 8 章 7 项待验证。** 每项的 `status` 记录进度。`verified` 覆盖共享 Rust 代码的契约和相应模型，汇编、实际设备和 RV64 机器码的边界见[双编译方案](02-dual-build.md)。`planned` 表示候选，“先证”和“组装”是建议的开发顺序。

[规格索引](data/specs.json) 中的 `anchor` 和 `source` 保留原版代码位置。`evidence` 列出实际分支中的实现、证明和测试路径。可在项目根目录直接查看，无需切换分支。

```bash
git -C rCore show ch1-rattle:os/src/kernel/boot.rs
git -C rCore show ch2-rattle:verification/proofs/Lib.antt
git -C rCore show ch3-rattle:verification/proofs/Scheduler.antt
git -C rCore show ch4-rattle:verification/proofs/Isolation.antt
git -C rCore show ch5-rattle:verification/proofs/System.antt
git -C rCore show ch6-rattle:verification/proofs/IoSystem.antt
git -C rCore show ch7-rattle:verification/proofs/Signal.antt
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

### C8.1　线程队列与等待 · 先证

[os/src/task/manager.rs](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/src/task/manager.rs)　｜　边界 S

- **前提**　同一进程 TID 对应有效槽，队列无重复，事件间串行。
- **要证**　Ready 按 FIFO，阻塞不参与选择，唤醒至多入队一次。waittid 对自身/空槽、未退出、已退出分别处理。回收后槽清空。
- **反例或边界样例**　重复唤醒。等待自身。越界 TID 不得默认一定返回错误码。

### C8.2　互斥锁与交接 · 组装

[os/src/sync/mutex.rs](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/src/sync/mutex.rs)　｜　边界 S

- **前提**　非递归，持有者释放，单核临界区无干扰。
- **要证**　自旋型争用让出重试，阻塞型按队列等待。有等待者时直接交接给队首并保持占用。无等待者才解锁。任一时刻至多一个逻辑所有者。
- **反例或边界样例**　先把锁置空再唤醒导致第三者抢入。

### C8.3　信号量 · 组装

[os/src/sync/semaphore.rs](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/src/sync/semaphore.rs)　｜　边界 S

- **前提**　请求与唤醒协作，计数不溢出，等待者未被异步删除。
- **要证**　被接纳的 down 先减，负则入队阻塞。up 增一，若新值≤0 交付给一个等待者。在稳定状态等待数=max(0,−count)。
- **反例或边界样例**　count 由 -1 到 0 时漏唤醒或唤醒两人。

### C8.4　条件变量 · 组装

[os/src/sync/condvar.rs](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/src/sync/condvar.rs)　｜　边界 S

- **前提**　持有关联锁，保证解锁到登记阻塞期间不丢通知，选择并证明该条件或标作假设。
- **要证**　wait 释放锁、登记、阻塞，恢复并重获锁后才返回。signal 唤醒至多一名既有等待者，不积存通知。
- **反例或边界样例**　通知早于登记。唤醒后忘记重新加锁。

### C8.5　安全序列判定 · 先证

[os/src/sync/deadlock.rs](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/src/sync/deadlock.rs)　｜　边界 S

- **前提**　资源维度一致，每行至多请求一个单位，累计不溢出。
- **要证**　is_safe 为真当且仅当存在能逐一完成各行的排列。空请求行可完成，其他行要求对应 work>0，每行只归还已分配资源一次。不改实账。
- **反例或边界样例**　后行能解锁前行、全体互等、空表、重复入账。

### C8.6　检测开关与拒绝 · 组装

[os/src/syscall/sync.rs](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/src/syscall/sync.rs)　｜　边界 S

- **前提**　有效对象、进程内两套独立检测器、调用前无遗留请求。
- **要证**　469 只接收 0 或 1，开启要两类都安全。拒绝的锁或信号量申请返回 -0xDEAD，清除试探请求，不发生真实获取。线程记录清理不等于释放资源。
- **反例或边界样例**　开关无效仍更新。试探失败留下 need。混合资源环检查适用范围。

### C8.7　定时唤醒 · 组装

[os/src/timer.rs](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/src/timer.rs)　｜　边界 S、H

- **前提**　时钟单调，队列与阻塞原因匹配，未溢出，快照固定。
- **要证**　移除并唤醒到期项，不提前唤醒未来项，取消后不重复唤醒。是否及时调用检查函数另列为环境进展条件。
- **反例或边界样例**　同一时刻多个到期。取消后又按旧记录唤醒。
