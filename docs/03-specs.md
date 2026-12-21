# 03　内核规格与证明进度

[回到交接书](handoff.md) · [系统级组装](04-system.md) · [机器可读目录](data/specs.json)

**第 1 至 8 章共 42 项局部规格。前三章 12 项已在平台契约下验证，第 4 至 8 章 30 项待验证。** 每项的 `status` 记录进度。`verified` 覆盖共享 Rust 代码的契约和相应模型，汇编、实际设备和 RV64 机器码的边界见[双编译方案](02-dual-build.md)。`planned` 表示候选，“先证”和“组装”是建议的开发顺序。

[规格索引](data/specs.json) 中的 `anchor` 和 `source` 保留原版代码位置。`evidence` 列出实际分支中的实现、证明和测试路径。可在项目根目录直接查看，无需切换分支。

```bash
git -C rCore show ch1-rattle:os/src/kernel/boot.rs
git -C rCore show ch2-rattle:verification/proofs/Lib.antt
git -C rCore show ch3-rattle:verification/proofs/Scheduler.antt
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

### C4.1　Sv39 地址分解 · 先证

[os/src/mm/address.rs](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a76f106153b95fd7c0ad85f1e6b9f2da0472b104/os/src/mm/address.rs)　｜　边界 M

- **前提**　64 位输入，4 KiB 页，明确高位符号扩展与位宽。
- **要证**　规范地址的页号、三级 9 位索引和 12 位偏移重组后等于原值。非规范输入在用户访问检查处拒绝。
- **反例或边界样例**　错用低位掩码接受非规范高位，或交换两级索引。

### C4.2　物理帧分配与归还 · 先证

[os/src/mm/frame_allocator.rs](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a76f106153b95fd7c0ad85f1e6b9f2da0472b104/os/src/mm/frame_allocator.rs)　｜　边界 M

- **前提**　初始化区间 [lo,hi)，回收栈无重项，归还方持唯一有效凭证。
- **要证**　先弹最近回收帧，栈空则从游标取新帧，全部用尽才返回 None。成功交付一份凭证，归还消耗该凭证。包装层清零单独证明。
- **反例或边界样例**　二次归还，低于 lo 的伪帧，回收优先级颠倒。

### C4.3　访问资格 · 先证

[os/src/mm/page_table.rs](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a76f106153b95fd7c0ad85f1e6b9f2da0472b104/os/src/mm/page_table.rs)　｜　边界 M

- **前提**　给定稳定页表与访问所需位，遍历的中间页可读。
- **要证**　translate_user 成功需规范地址、可达叶槽、V、U、全部请求位。结果由 PPN 加原页内偏移构成。普通 translate 返回 Some 不承诺 V。
- **反例或边界样例**　有中间页但叶项已清空。只读页请求 W。最后一字节。

### C4.4　匿名映射与部分失败 · 组装

[os/src/mm/memory_set.rs](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a76f106153b95fd7c0ad85f1e6b9f2da0472b104/os/src/mm/memory_set.rs)　｜　边界 M

- **前提**　调用者检查对齐、权限、加法溢出及冲突，区间合法。
- **要证**　入参拒绝与中途失败分开。成功建立全区间、权限和数据帧。push 分配失败仍加入段记录，保存已装前缀并追踪未装入的已分配帧与中间页。
- **反例或边界样例**　在第 2 页或创建中间表时耗尽，禁止用失败不变掩盖残留。

### C4.5　撤销与堆边界 · 组装

[os/src/task/task.rs](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a76f106153b95fd7c0ad85f1e6b9f2da0472b104/os/src/task/task.rs)　｜　边界 M、H

- **前提**　区分零长请求，有效匹配段与普通堆区分开，变化量可表示。
- **要证**　munmap 按整段匹配，覆盖页齐全且段匹配才成功。sbrk 成功返回旧 break，保持下界并按原版增减页。失败单列内部副作用。
- **反例或边界样例**　跨两个段但全部页有效，缩至下界以下，页内微调。

### C4.6　跨页用户缓冲 · 组装

[os/src/mm/page_table.rs](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a76f106153b95fd7c0ad85f1e6b9f2da0472b104/os/src/mm/page_table.rs)　｜　边界 M

- **前提**　范围不回绕，各页已验证，映射稳定，返回可写切片时物理范围互斥且无别名。
- **要证**　每段不越页，顺序拼接恰覆盖请求字节，不假定物理相邻。sys_trace 读写另核对 R/W。未检查路径保留调用者义务。
- **反例或边界样例**　两虚页映到同一物理区域，末页无权限，跨 4095/4096。

### C4.7　ELF 到新地址空间 · 组装

[os/src/mm/memory_set.rs](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a76f106153b95fd7c0ad85f1e6b9f2da0472b104/os/src/mm/memory_set.rs)　｜　边界 M、B、H

- **前提**　合法且符合原装载器限制的 ELF，资源充分，段布局与入口适配。
- **要证**　每个加载段的可见数据与文件一致，未填充范围按零页处理。用户栈与保护页分开，Trap 上下文和跳板不得向 U 模式交出特权写权限。
- **反例或边界样例**　可写跳板、BSS 残留、段末页越界，入口落在非执行页。

## ch5　进程与调度

### C5.1　fork 与发布 · 组装

[os/src/task/task.rs](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a6cba0264286daffb91e07d4bb7af5a6dfba1ac3/os/src/task/task.rs)　｜　边界 M、S、H

- **前提**　父进程合法，可用 PID、栈和帧足够，复制区域稳定。
- **要证**　父获子 PID，子返回槽为 0，私有数据起始相等且物理帧不重叠，父子关系双向，恰好发布一个 Ready 子进程。共享跳板单列。
- **反例或边界样例**　复制后共用可写数据帧，子继承父返回值，重复入队。

### C5.2　exec 与 spawn · 组装

[os/src/task/task.rs](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a6cba0264286daffb91e07d4bb7af5a6dfba1ac3/os/src/task/task.rs)　｜　边界 M、B

- **前提**　按名查找结果已知，若存在则 ELF 满足装载契约。
- **要证**　exec 保留进程身份并切换镜像、栈、Trap 上下文。spawn 新建子进程，按 ELF 初始化。找不到目标单列失败。比对 exec 只更新 base_size 等字段后的堆边界。
- **反例或边界样例**　先扩堆再 exec 后调用 sbrk，检查旧 break。路径不存在。

### C5.3　stride 选择 · 先证

[os/src/task/manager.rs](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a6cba0264286daffb91e07d4bb7af5a6dfba1ac3/os/src/task/manager.rs)　｜　边界 S

- **前提**　队列无重复，优先级至少 2，累加无溢出。
- **要证**　空队列无候选，否则取最早的最小 stride 项，移出并只给它累加一次 BIG_STRIDE 整除 prio，其他项相对顺序不变。
- **反例或边界样例**　并列取末项。prio 大于 BIG_STRIDE 时错误强制最小步长 1。

### C5.4　退出与孤儿接管 · 组装

[os/src/task/mod.rs](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a6cba0264286daffb91e07d4bb7af5a6dfba1ac3/os/src/task/mod.rs)　｜　边界 S、M

- **前提**　普通非初始进程退出，父与 INITPROC 可用，交接不被并发打断。
- **要证**　记录退出码并成为 Zombie，交接后不能再调度。子女转归 INITPROC，父子视图一致。区分回收用户数据页与稍后释放 PID。
- **反例或边界样例**　子进程先退出，兄弟仍运行，父退出后孤儿丢失。

### C5.5　选择可等待子进程 · 先证

[os/src/syscall/process.rs](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a6cba0264286daffb91e07d4bb7af5a6dfba1ac3/os/src/syscall/process.rs)　｜　边界 S、M

- **前提**　指定 PID 或 -1，有效用户写回地址，独占子列表。
- **要证**　无匹配返回 -1，匹配但无 Zombie 返回 -2，两者均不移除。成功选择首个匹配 Zombie、写退出码、返回其 PID 并只收一次。
- **反例或边界样例**　首个子仍活、第二个已退出。连续等待同一个实例。

### C5.6　跨版映射失败 · 组装

[os/src/mm/memory_set.rs](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a6cba0264286daffb91e07d4bb7af5a6dfba1ac3/os/src/mm/memory_set.rs)　｜　边界 M

- **前提**　无冲突区间，按页顺序尝试，无外部干扰。
- **要证**　ch5 的 mmap 失败移除本次成功安装的叶映射，不发布新段，回收临时数据帧。中间页表、帧栈次序等另记，不能声称字节级回滚。
- **反例或边界样例**　第二次取帧失败却保留第一叶项，或误删已有映射。

## ch6　文件与描述符

### C6.1　块位图 · 先证

[easy-fs/src/bitmap.rs](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/02b58b76918d1da3dbda9edec411e8bda48d282d/easy-fs/src/bitmap.rs)　｜　边界 D

- **前提**　块可读写，位索引有效，归还对象已占用，串行访问。
- **要证**　按遍历次序选择首个可用位并只置一位，无位时报告耗尽，合法归还清掉对应位，逻辑块与磁盘块编号分别计算。
- **反例或边界样例**　首字全满，跨字边界，全部占满，重复归还。

### C6.2　文件内容和索引 · 组装

[easy-fs/src/vfs.rs](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/02b58b76918d1da3dbda9edec411e8bda48d282d/easy-fs/src/vfs.rs)　｜　边界 D

- **前提**　布局有效、容量足够，底层块操作成功，范围不溢出。
- **要证**　读返回文件与请求的交集，写按偏移改变指定范围并按需扩容。直接与间接索引定位一致，清空时数据块及索引块各回收一次。
- **反例或边界样例**　越过首个间接块边界，截断后遗留索引块。

### C6.3　目录与硬链接 · 先证

[easy-fs/src/vfs.rs](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/02b58b76918d1da3dbda9edec411e8bda48d282d/easy-fs/src/vfs.rs)　｜　边界 D

- **前提**　普通文件、合法单分量名称、资源够，最后删除后不再用旧句柄。
- **要证**　名称映射与 nlink 一致。增加链接共享 inode，删非末项保持数据，末项清空、回收块与 inode。冲突/缺名按真实分支失败。
- **反例或边界样例**　两个名字先删一个。最后删除后继续使用旧 FD 作为边界反例。

### C6.4　打开与文件偏移 · 先证

[os/src/fs/inode.rs](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/02b58b76918d1da3dbda9edec411e8bda48d282d/os/src/fs/inode.rs)　｜　边界 D、M

- **前提**　命名与 flags 满足原版，读写权限正确，用户缓冲已合法分段。
- **要证**　CREATE 打开已存在文件也清空，保留 inode 和链接关系。每次新 open 有独立偏移，成功读写按实得长度推进，EOF 不推进。
- **反例或边界样例**　两个独立 open 错共享偏移。短读按请求长度累加。

### C6.5　文件描述符和进程 · 组装

[os/src/syscall/fs.rs](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/02b58b76918d1da3dbda9edec411e8bda48d282d/os/src/syscall/fs.rs)　｜　边界 D、M、S

- **前提**　描述符表合法，用户参数和复制满足契约。
- **要证**　open 发布有效句柄，fork 克隆到同一打开对象，父子共享偏移。close 只释放一个槽。fstat 观察实际 inode 身份、类型和链接数。
- **反例或边界样例**　子读取后父从旧偏移再读。close 误截断文件。

## ch7　通信与信号

### C7.1　环形缓冲 · 先证

[os/src/fs/pipe.rs](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/438c78ca687e52efb4ad585ceda4520ba64cddab/os/src/fs/pipe.rs)　｜　边界 S

- **前提**　容量 32，头尾合法，Full 与 Empty 用状态区分。
- **要证**　可读加可写恒为 32。非满追加一个字节，非空取走队首，环绕保持 FIFO，未读取序列等于已写流去掉已读前缀。
- **反例或边界样例**　头尾相同将满判为空，写满后取一再写一。

### C7.2　阻塞、短读与 EOF · 组装

[os/src/fs/pipe.rs](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/438c78ca687e52efb4ad585ceda4520ba64cddab/os/src/fs/pipe.rs)　｜　边界 S、M

- **前提**　先取正长度、有效缓冲，写端存活以实际引用计，切换不持内部借用。
- **要证**　空且可再写时让出，满写让出。关闭最后写端仍须先排空，之后按已读量返回。只断言已完成动作的字节序，不保证所有请求结束。
- **反例或边界样例**　父关写端而子仍持有。有残余直接报 EOF。零长空读用于探边界。

### C7.3　pipe、dup 与 close · 先证

[os/src/syscall/fs.rs](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/438c78ca687e52efb4ad585ceda4520ba64cddab/os/src/syscall/fs.rs)　｜　边界 S、M

- **前提**　写回两项的用户范围合法，FD 资源可用。
- **要证**　读写端先后占用可用槽，不能相同。dup 复制引用到新的最小可用槽，close 只撤一个引用。继承的端点计入存活性。
- **反例或边界样例**　释放 FD 1 后重定向仍写终端。复制写端未计入存活。

### C7.4　信号置位与屏蔽 · 组装

[os/src/syscall/process.rs](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/438c78ca687e52efb4ad585ceda4520ba64cddab/os/src/syscall/process.rs)　｜　边界 S、H

- **前提**　进程表有效、信号编号合法且移位有定义，用户结构有效。
- **要证**　给目标 pending 插入相应位，重复待处理或目标不存在按分支失败。合法换掩码返回旧值。屏蔽状态与待处理集合分开记。
- **反例或边界样例**　错误直用编号作掩码，换掩码清掉待处理位。

### C7.5　信号返回路径 · 组装

[os/src/trap/mod.rs](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/438c78ca687e52efb4ad585ceda4520ba64cddab/os/src/trap/mod.rs)　｜　边界 S、H

- **前提**　有可用的处理动作与保存现场，当前信号可递送，排除未建模嵌套。
- **要证**　分开检查处理前后用户 PC、参数、已备份 Trap 现场和 sigreturn 恢复。验证动作模型和真实返回写回的连接。
- **反例或边界样例**　处理返回后跳回处理函数，或 a0 被系统调用返回覆盖。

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
