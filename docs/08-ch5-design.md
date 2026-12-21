# 08　第五章进程模型与证明

[项目交接](handoff.md) · [C5.1 至 C5.6](03-specs.md) · [S2 至 S4](04-system.md) · [第四章模型](07-ch4-design.md)

第五章要回答一个问题。经过 fork、exec、退出和 PID 复用，恢复的用户现场还属于当前进程的当前镜像吗？

`ch5-rattle` 在单 hart 的合法有限迁移上证明了这一点。`verification/proofs/System.antt` 的 `process_access` 把执行者、当前镜像和用户帧归属联系起来。`closed_never_runs` 排除已退役镜像重新执行。两条结论都依赖明确的初态和平台约定。下文默认路径相对 `ch5-rattle` 分支。

## 1　从启动到 shell

```text
os/src/main.rs                         verification/main.rt
Rv64::at_boot()                        Model::at_boot()
        └───────────────┬─────────────────────┘
                 kernel::boot::run
                   ├─ 清 BSS、初始化日志和堆
                   ├─ 激活内核页表
                   ├─ 创建 ch5b_initproc，PID 0 入队
                   └─ 同步栈映射、安装 Trap 向量
                        │
                两侧的 platform::start
                        │
             定时器 → 首次 fetch → PID 0
```

部署侧 `os/build.rs` 生成有序 ELF 名称与地址表，`os/src/platform/loader.rs` 支持按名查询。initproc 是用户进程。idle 是运行在启动栈上的调度器续点，没有 PID。队列为空时，`run_tasks` 继续等待，不触发完成 panic。

```text
initproc ── fork ──┬─ 父进程循环 wait，接管并回收孤儿
                   └─ 子进程 exec("ch5b_user_shell")
                                └─ read → fork → exec(命令) → waitpid
```

验证入口检查到首次调度及一个初始恢复示例。`properties/switch.rt` 中的 `delivered` 和 `checked_restore` 分别检查后续 Trap 的进入和恢复。事件由环境提供。对任意次数的交接，证明依靠契约和有限步归纳。

### 参考内核的交接样本

在参考分支的 `BASE=2` 镜像上，用 GDB 停在 `__switch`、跳板入口和 `__restore`，读取 SP、目标续点内保存的 SP、`satp` 和恢复参数。下表是一次运行的样本，页号与地址均为十六进制。K0、K1 表示按栈所在地址识别出的内核栈号。

| 事件 | 观察结果 |
| --- | --- |
| 首切 | 启动栈 SP `0x8030df20` → K0 栈顶 `0xfffffffffffff000`。内核根 PPN 为 `0x8230f`，首次用户根为 `0x82352`。 |
| initproc 调用 fork、waitpid、yield | K0 → 启动栈 → K1。K1 栈顶 `0xfffffffffffee000`，子进程用户根为 `0x82373`。 |
| 子进程调用 exec | 从根 `0x82373` 发出 221 号调用，在 K1 恢复新根 `0x82394`。 |
| shell 等待输入 | 在 63 号调用内观察到 K1 → 启动栈 → K1，随后再次让出并恢复 K0。 |

这些数值用于解释参考内核的行为。`verification/trap_gdb.py` 根据当次 ELF 解析符号，从现场读取页表和栈，不把上述地址写死为验证前提。

## 2　身份、调度和现场

第四章的固定任务槽不足以区分两次使用同一 PID 的进程。第五章使用三种身份。

| 身份 | 创建 | 成功 exec | 回收以后 |
| --- | --- | --- | --- |
| 数值 PID | 从独立的 PID 分配器取得 | 保留 | 可以复用 |
| 进程代次 | 生成新的逻辑标识 | 保留，与父子关系一起延续 | 旧代次不可再次回收 |
| 镜像身份 | 标记一个新的可执行地址空间 | 原身份退役，新身份生效 | 旧身份不可再次成为运行者 |

后两者由 `specs/Process.antt` 的逻辑时钟区分，用户接口保持原来的 PID。内核栈另有独立的分配器。栈顶为 `TRAMPOLINE − kstack_id × 69632`，栈占 16 页，间隔一页。页大小仍为 4 KiB，Sv39、ASID 0、单 hart 和 12.5 MHz 平台时钟保持不变。

```text
新建或复制 → 完成私有页与现场初始化 → Ready
Ready → idle 选中 → Running
Running → yield / timer / 暂无输入 → Ready
Running → exec 成功 → Running，新镜像
Running → 普通退出或异常 → Zombie → 回收

U(i) → TrapIn(i) → K(i) → idle → K(j) → TrapOut(j) → U(j)
```

直接返回的系统调用可留在 K(i)。ECALL 先前移 `sepc`，返回时重新取得 Trap 页。挂起路径先将运行者移回就绪队列，保存续点并切回 idle。进程退出时使用临时保存槽。`proofs/Switch.antt` 只在稳定点要求当前镜像与已加载现场一致，`Waiting` 与 `continuation` 允许挂起者在其他进程执行多步之后恢复原续点。

`kernel/task.rs` 的 `fetch` 选择最早的最小 stride，移除该进程并只给它加 `65536 / priority`。`after_fetch` 和 `scheduled` 连接队列变化与已加载的栈。新进程从 `stride=0, priority=16` 开始。初次选中 PID 0 后 stride 为 4096。加法需要不溢出。有效优先级上界为 `isize::MAX`，大于 65536 时步长为零，因而不能从选择规则推出无饥饿。

## 3　同一条路径上的三个模型

`verification/proofs/System.antt` 以调度状态 `State`、进程关系 `Family`、内存状态 `Pool` 构成组合状态。`Aligned` 规定每个活动镜像属于某一存活进程且仍然开放，每个存活进程也有自己的活动镜像。允许先构造尚未发布的镜像。`Event` 规定哪些变化需要在同一个提交点发生。

| 事件 | 进程关系 | 调度与内存 |
| --- | --- | --- |
| `schedule` | 保持 | 调度一步，活动镜像集合不变 |
| `memory` | 保持 | 建立或修改映射，保持原有开放镜像仍开放 |
| `birth` | 登记新代次和父子关系 | 将已打开的新镜像发布为可调度者 |
| `swap` | 同一进程改用新镜像 | 替换当前执行身份，同时关闭旧镜像 |
| `terminate` | 非初始进程成为 Zombie，子女交给 PID 0 | 退出执行集合，同时关闭旧镜像 |
| `collect` | 对应父进程移除 Zombie | 调度和内存投影不变，资源释放可由后续内存步骤刻画 |

`project_trace` 对 `Trace` 归纳，从同一路径得到 `ProcessSteps`、`Switches` 和 `History`，并保持 `Valid` 与 `Aligned`。随后使用以下结论。

| 目标 | 证明入口 | 结论与前提 |
| --- | --- | --- |
| S2 唯一执行权 | `proofs/Switch.antt` | `Stable` 下运行者有唯一现场。队列符合 `Enumerates` 时移除和追加保持队列与可选集合的对应。恢复依赖 `Protected`、内核续点、栈布局和硬件交接契约。 |
| S3 帧归属 | `proofs/Vm.antt`、`proofs/Isolation.antt` | 在初始保留帧、合法映射历史、活动页表的 `Represents` 和已同步的用户返回下，成功用户访问命中当前镜像的对应虚页，保持偏移，排除特权帧和初态保留帧。关闭的镜像不可复活。 |
| S4 父子及回收 | `proofs/Process.antt` | PID 0 保持存活。普通进程的父进程唯一且代次更早，双向关系一致。退出后子女由 initproc 接管，同一代至多回收一次。 |

`process_access` 从上述投影推出该镜像所属的存活 PID 唯一。它要求合法的执行轨迹和实际恢复边界。模型允许数值 PID、栈号和页帧在不同时期复用。

## 4　共享实现和参考分支的差异

### fork、spawn 与 exec

`os/src/kernel/mm/frames.rs` 的 `duplicate` 确认复制前缀内源和目标帧不同，`copy_page` 用任意字节观察点验证 4096 字节复制。用户区域、匿名段、栈及 Trap 页私有，跳板共享。`kernel/process.rs` 的 `fork_frame` 保留复制来的用户寄存器和 PC，设置子进程内核栈与 `a0=0`。`publish` 先建立关系再入队。父进程收到子 PID。

`kernel/syscall.rs` 按候选名长度逐字节检查读权限和结尾 NUL。找不到镜像时返回 -1。spawn 从 ELF 初始化新进程。exec 准备新 Trap，提交新根、Trap 页号及堆字段，再退役旧镜像。PID、父子关系、内核栈及调度参数保留。

参考内核 `ch5:os/src/task/task.rs:153` 更新了 `base_size`、地址空间和 Trap 页，保留了旧 `heap_bottom` 和 `program_brk`。在临时用户仓库中让同一个目标 ELF 先经 spawn 启动，再由调用方扩堆一页后 exec 进入。两次均执行 `sbrk(0)`，得到以下结果。

```text
spawn 进入目标    pid=3  break=0xc000
调用方扩堆        pid=2  0xc000 → 0xd000
exec 进入同一目标 pid=2  break=0xd000
```

`ch5-rattle` 同时更新 `base_size`、`heap_bottom`、`program_brk`。`properties/process.rt::reset_heap` 检查相同栈顶下旧堆已增长的情形。RV64 用例先 spawn 栈顶更高的目标，再让调用者扩堆三页，验证失败 exec 保留原 break，成功 exec 后 break 与 spawn 进入同一目标时一致，PID 仍为原调用者。

### 退出、等待和用户缓冲区

`process::exit` 先记录状态，再逐个转交子女，解除旧地址空间。PID 与内核栈到最后一个强引用释放时才回收。`wait` 对指定 PID 或任意子进程选择首个匹配 Zombie。无匹配返回 -1，有匹配但未退出返回 -2。`collect` 先验证并写入完整 4 字节退出码，再移除子进程。错误指针返回 -1 且保留 Zombie。退出码 -2 和等待调用返回 -2 存放在不同位置。

控制台读先检查地址可写，再轮询一个 SBI 事件。暂无输入时让出执行权，恢复后重新查表。写先检查整个区间，再按字节发送，避免在跨页 UTF-8 字符中间解码。取时间时先检查全部 16 个字节。

### 映射失败与回收

`frames::publish` 遇到冲突时保持状态。中途失败时取消暂存帧，撤销已安装的叶项并释放本次数据帧，段记录只在全程成功后提交。扩堆失败保留旧 break。中间表页和回收栈次序可能改变。`munmap` 沿用第四章的限制，只允许完整匹配的匿名段。实际撤销先清叶，再执行 `sfence.vma`，最后交还帧。

## 5　验收与证明界限

[复现命令](01-reproduction.md) 使用 `make run` 进入 shell。`make check` 用临时副本分别构建 `ch5` 和 `ch5-rattle`，检查内嵌 ELF 的名称、顺序和内容，并向两个 shell 输入相同命令。

| 组合 | 核对内容 |
| --- | --- |
| 基础组 19 个 ELF、7 条命令 | 子进程退出码 100，基础测试中的 `ch4b_sbrk` 预期为 -2，进程树共 31 个节点，initproc 回收 30 个后代。未知命令使子进程退出 -4，之后可运行 hello world。 |
| 扩展组 43 个 ELF、5 条命令 | spawn、set_priority、getpid、stride 和 usertests。检查优先级 5 至 10 的六个子进程。`ch4_mmap1` 和 `ch4_mmap2` 预期为 -2。 |
| 额外 RV64 用例 | 私有页隔离、跨页读写权限、退出码 -233 分段写回、失败重试、二次等待、PID 复用、扩堆遇到已有映射时保持原堆、128 MiB 分配失败后原址再次映射、跨页文件名和 exec 堆重置。 |
| GDB | 核对启动栈、BSS 邻接区、idle 交接、16 页内核栈和保护页、跳板、Trap 替换及用户根变化。 |

`make verify` 检查共享代码、模型和 AnTT 证明。实际 ELF 解析、容器与 `Arc/Weak` 析构、裸指针、硬件指令、设备和 TLB 效果仍由平台保证。进程创建假设资源充分。没有证明任意 RV64 执行都产生合法 `Trace`，也没有证明外部输入必达、任意进程终止或调度长期公平。
