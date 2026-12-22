# 05　系统调用的实现、验证与分发对照

[项目交接](handoff.md) · [局部规格](03-specs.md) · [状态迁移与证明边界](04-system.md)

## 前两章的实现

`ch1-rattle` 直接由内核向平台提交打印和退出请求，没有用户态系统调用入口。`ch2-rattle` 从用户态接收 ECALL，沿用参考分支 `ch2` 的两个调用号、参数布局、退出行为和 panic 分类。

从外层仓库根目录可以对照分支代码。若尚未建立本地章节分支，可在分支名前加 `origin/`。

```bash
git -C rCore show ch2:os/src/syscall/mod.rs
git -C rCore show ch2-rattle:os/src/kernel/trap/mod.rs
git -C rCore show ch2-rattle:os/src/kernel/syscall/mod.rs
git -C rCore show ch2-rattle:os/src/platform/trap/mod.rs
git -C rCore show ch2-rattle:verification/properties/trap.rt
```

### 从 ECALL 到恢复现场

RV64 的 `trap_handler` 将原始 `scause` 和保存的现场交给 `Batch::on_trap`。共享函数 `trap::handle` 仅在 `scause = 8` 时进入系统调用分发。它先将 `sepc` 加 4，再用原来的 `a7` 和 `a0…a2` 调用 `kernel::syscall::syscall`。只有动作 `WRITE` 会把返回值写入 `a0`。

| 输入 | 共享层动作与请求 | RV64 平台后续行为 |
| --- | --- | --- |
| `a7 = 64`，`a0 = 1` | `sys_write` 先请求 trace，再提交从 `a1` 开始的 `a2` 个字节，返回动作 `WRITE` 和长度 | 输出文本，按更新后的现场恢复原应用。除 `sepc` 和 `a0` 外，其余槽位不变。 |
| `a7 = 64`，`a0 ≠ 1` | 请求 trace 后返回 `BAD_FD`，不读取用户缓冲区 | 触发原有的非法 fd panic。 |
| `a7 = 93` | `sys_exit` 将旧 `a0` 的低 32 位按有符号 `i32` 解释，报告退出码，返回动作 `EXIT` | 选择下一个应用或在批次耗尽时请求 `0x5555`，不恢复旧应用。 |
| 其他 `a7` | 返回 `UNKNOWN_SYSCALL`，系统调用端口保持初态 | 报告未知调用号并 panic。 |

应用的退出码只用于报告。内核的成功与失败命令由批次完成或 panic 路径决定。StoreFault、StorePageFault 和 IllegalInstruction 也会触发重新选择，共享层处理这些异常时保持原现场不变，平台随后用新应用的现场覆盖原槽位或结束批次。其他非 ECALL Trap 触发 panic。

### 契约与实际运行

- **共享实现**　`os/src/kernel/syscall/{mod,fs,process}.rs` 约束分发、写请求、返回长度与退出码。`os/src/hal/syscall.rs` 定义 `SyscallPort`，`verification/platform/syscall.rt` 为每次 Trap 提供独立的观察记录。
- **形式化证明**　`verification/specs/Lib.antt` 中的 `trap_action`、`trap_frame`、`syscall_event` 分别描述动作、保存现场和端口效果。`verification/properties/trap.rt` 对任意满足前提的现场检查 `write`、`nonreturning` 和 `exception` 三类性质。ECALL 要求旧 `sepc + 4` 可表示。写请求在任意可读内存快照上逐字节对应原用户范围。
- **平台假设**　`os/src/platform/syscall.rs` 负责从用户地址构造切片和解码。真实写入要求范围有效、可读且在调用期间保持稳定，内容为合法 UTF-8。无效编码仍通过 `unwrap` 触发 panic。第二章没有用户地址空间隔离保证。
- **运行观察**　在 `ch2-rattle` 的 `os/` 下，`make check` 用相同用户镜像对照 `ch2` 与当前内核。默认 7 个应用触发 3 次异常和 65 次 ECALL，其中 61 次 `write`、4 次 `exit`。额外的 124 号调用触发 panic，写入 `0x13333`。`make check-trap` 用 GDB 对比 `trap_handler` 和 `__restore` 处的 34 个寄存器槽，并确认最后一次退出后没有恢复旧现场。

## 第三章的系统调用与恢复

`ch3-rattle` 的 `trap_handler` 在旧任务的内核栈上工作。`platform::task::handle` 记录旧 `current`，选出该任务的计数行，再调用共享的 `kernel::dispatch::on_trap`。原始 `scause = 8` 才走 ECALL 路径，`sepc` 先前进 4 字节。时钟中断和其他异常都保留原 `sepc`，也不记入系统调用次数。

### 计数和分发顺序

`kernel::syscall::syscall` 先调用 `count::record`，再按旧 `a7` 分发。一行共 411 个 `u64`，编号 0 至 410 的调用只给对应单元加一，达到最大值后再加一次回到零。超出范围的调用不写计数表。有效范围内的未知调用也先计数，随后进入错误路径。

| 调用号和参数 | 共享层的可观察效果 | 用户态结果 |
| --- | --- | --- |
| 64，`write(fd, addr, len)` | 仅 `fd = 1` 提交输出范围。错误 fd 只发出日志请求。 | 成功返回 `len`。错误 fd 在平台侧 panic。 |
| 93，`exit(status)` | 按有符号低 32 位报告退出码，设置当前任务的退出位并重新选择。 | 调用者不再恢复。最后一个任务退出时进入完成 panic。 |
| 124，`yield()` | 轮转时保持任务存活，挂起帧保留旧 `a0`。再次选中该任务后，`trap::resume_yield` 才写回 `a0`。 | 恢复时返回零。只剩本任务时允许自切换。 |
| 169，`get_time(addr, _)` | 对一次时钟快照计算 `us = ticks / 10`。向 `addr` 写入连续的两个小端 64 位字，分别为 `us / 1000000`、`us % 1000000`。 | 返回零。 |
| 410，`trace(0, addr, _)` | 读取指定地址的一个字节。 | 返回 0 至 255。 |
| 410，`trace(1, addr, value)` | 只写 `value` 的低 8 位。 | 返回零。 |
| 410，`trace(2, id, _)` | 在本任务已更新的计数行上查询。`id = 410` 包含本次调用。 | 返回对应计数，越界返回零。 |
| 410，其他请求 | 记录调用与日志，保持用户内存不变。 | 返回 `-1` 的 RV64 位表示。 |
| 其他调用号 | 按上述规则计数，无用户读写请求。 | 平台报告未知调用号并 panic。 |

例如任务 A 和 B 的计数行初始均为零。A 首次执行 `trace(2, 410, 0)` 得到 1。A 让出后 B 首次执行相同查询也得到 1。之后 A 再次查询得到 2。若期间 A 只让出过一次，它执行 `trace(2, 124, 0)` 时得到 1。

### 契约如何连接内存和调度

- **规格。** `verification/specs/Syscall.antt` 的 `recorded` 只更新一个单元。`trap_frame` 描述立即写回的寄存器，`yield_frame` 描述恢复后写回。`syscall_event` 记录请求参数，`write_effect` 给出任意观察地址的写后字节。
- **组合。** `verification/properties/trap.rt` 的 `count_query` 检查自计数、其他编号与越界，`two_tasks` 使用两个独立可变借用检查两行互不干扰。`trace_read_back` 证明同址写后读，`get_time` 检查秒与微秒可重组为原快照折算的微秒总数，并保持 16 字节范围外的内存。`yield_continuation` 检查让出前后两个写回时刻。何时恢复由 [S2 的切换关系](04-system.md)约束。
- **返回用户态。** `verification/properties/system.rt` 的 `syscall_return` 串起用户态 ECALL、保存帧、共享分发、内存效果和返回。成功的 `write`、`get_time` 与 `trace` 返回到原 PC 加 4，恢复原用户栈，调度器和时钟不变。
- **边界。** 部署在 `os/src/platform/task.rs` 选择计数行并在切换前结束借用。`os/src/platform/syscall.rs` 负责真实的用户地址访问。输出要求有效、稳定、可读的 UTF-8 缓冲区，时间写回要求对齐且可写的 `TimeVal`，`trace` 需要可读或可写的单字节。各操作均假定没有与活动内核状态或挂起现场冲突的别名。第三章没有地址空间隔离。

## 第四章的内存和系统调用

`ch4-rattle` 的 `kernel/syscall.rs::enter` 先更新当前任务的 500 项计数行，再选择操作。读写异常和非法指令退出当前任务，时钟抢占仍可恢复。最终完成保留 panic。

| 调用 | 共享逻辑和部署边界 |
| --- | --- |
| 64 write | 先验证整个缓冲区可读，失败返回 -1 且没有输出片段。成功按页提交物理源地址和长度，实际按片段解码 UTF-8。 |
| 169 get_time | 先检查 16 字节可能涉及的两页，再按同一次采样写回。预检失败无部分写入。 |
| 214 sbrk | 参数按有符号 32 位解释，检查堆下界和合法上界。成功返回旧 break，分配中断保留原 break 和可能的已装前缀。 |
| 215 munmap | 仅撤销完整的成功匿名映射。先核对范围和所有叶项，再清叶项和释放帧。 |
| 222 mmap | 检查对齐、权限、端点、保留区和冲突，区分参数拒绝与分配中断。 |
| 410 trace | 读写检查 U、V 和所需权限，按实际物理字节操作。计数查询包含本次请求。 |

93 exit 和 124 yield 分别触发退出与挂起。未知调用、未支持的输出描述符和内核异常仍按原分支 panic。详见[第四章规格](07-ch4-design.md)。

## 第五章的进程调用

`ch5-rattle:os/src/kernel/syscall.rs::operation` 识别 14 个调用号。`platform/syscall/` 连接实际进程表、页表和设备。ECALL 先前移 `sepc`，分发结束后重新查找当前 Trap 页，再写 `a0`。第五章移除 410 号 trace 分发。

| 编号 | 动作与边界 |
| --- | --- |
| 63 read、64 write | 输入只支持 fd 0、长度 1。先验写权限再轮询，没有数据经 idle 让出。输出只支持 fd 1，预检全段读权限后按字节输出。 |
| 93 exit、124 yield | 普通退出记录 Zombie 并把子女交给 PID 0。让出后能恢复原续点。两者均经 idle 切换。 |
| 140 set_priority、172 getpid | 优先级按有符号数解释，低于 2 返回 -1。getpid 返回当前进程的数值 PID。 |
| 169 get_time | 验证完整 16 字节可写，按小端拆分到至多两个页帧。 |
| 214 sbrk、215 munmap、222 mmap | 扩堆失败保留旧 break。munmap 只接受完整匿名段。mmap 中途失败撤销本次已装叶项并回收数据帧。 |
| 220 fork | 复制私有页和 Trap 现场。子进程修正内核栈并返回 0，父进程收到子 PID。 |
| 221 exec、400 spawn | 按目录候选长度比较可读名称和 NUL，查找失败返回 -1。exec 更新当前镜像和堆，spawn 新建子进程。 |
| 260 waitpid | 无匹配返回 -1，仍需等待返回 -2。首个匹配 Zombie 的退出码完整写回后才回收并返回 PID。写回失败返回 -1，可重试。 |

用户态访存和取指故障以 -2 退出，非法指令以 -3 退出。等待调用返回的 -2 与子进程的退出码独立。详细前提见[第五章模型](08-ch5-design.md)。

## 第六章的文件调用

`ch6-rattle:os/src/kernel/syscall.rs::operation` 识别 19 个调用号。Trap 把 `a0…a3` 交给 `os/src/platform/syscall/mod.rs`。新增的五个调用只处理根目录中的普通文件，路径为 NUL 结尾的 UTF-8 单个名称，内容长 1 至 27 字节，拒绝 `.`、`..` 和斜杠。目录参数不参与查找。

| 编号与参数 | 动作与边界 |
| --- | --- |
| 35 unlinkat，`a1` 名称 | 删除一个名字。末链接删除后立即使旧句柄失效，再回收数据和 inode。同一编号复用后旧 FD 的读写和 fstat 仍返回 -1。 |
| 37 linkat，`a1` 原名、`a3` 新名 | 新名指向同一 inode，链接数加一。源不存在、目标已存在或计数溢出时失败。 |
| 56 open，`a1` 名称、`a2` 标志低 32 位 | 成功返回最小空闲 FD，独立偏移从 0 开始。缺名要求 CREATE。已有文件遇 CREATE 或 TRUNC 会清空，其他打开对象保留偏移。未知标志返回 -1。 |
| 57 close，`a0` FD | 关闭单槽，旧代次句柄也可关闭。空槽和越界返回 -1，其他进程的槽不变。 |
| 80 fstat，`a0` FD、`a1` 目的地址 | 普通文件写入 80 字节小端记录，包括 dev 0、ino、mode、nlink 和 56 个零字节。标准流或不可写的目的区间返回 -1，跨页失败不留下前缀。 |

- `63 read` 与 `64 write` 按 `a0` 查 FD，`a1` 为缓冲区，`a2` 为长度。普通文件先检查代次与权限。read 需要用户区间可写，write 需要可读。整个区间通过检查后按页分段，偏移只增加实传长度。读到 EOF 返回 0。标准输入仍每次读 1 字节，暂无输入时让出 CPU，恢复后重新翻译地址。
- `220 fork` 复制表并共享打开对象，`221 exec` 保留表，`400 spawn` 仅初始化标准流，`93 exit` 清表。exec 和 spawn 从磁盘根目录取 ELF，名字无效、查找失败或 ELF 头与程序段预检失败时返回 -1。镜像解析和实际装载由平台负责。

共享实现见 `os/src/kernel/fs/` 和 `easy-fs/src/verified/`。`verification/properties/files.rt` 检查槽位复用、短读和跨页写回。`verification/rv64_files.rs` 与 `rv64_child.rs` 在 QEMU 上检查文件代次、偏移和进程间共享。证明范围见 [S5](04-system.md)。

## 第七章的通信、信号和带参数 exec

`ch7-rattle` 共分发 25 个调用。`a7` 传调用号，`a0…a3` 传参数，处理完毕后重新获取当前 Trap 页并将返回值写入 `a0`。

| 编号与调用 | 参数及返回 |
| --- | --- |
| 24 dup | `a0` 为源 FD。复制同一打开对象或端点到最小空槽，成功返回新 FD。 |
| 59 pipe | `a0` 为可写的 16 字节输出区。先检查全部页，再依次写入读端和写端 FD。 |
| 129 kill | `a0` 为目标 PID，`a1` 为信号编号 0 至 31。目标已退出、编号越界或对应位已设置时返回 `-1`。 |
| 134 sigaction | `a0` 为编号，`a1` 为新动作地址，`a2` 为旧动作输出地址。禁止修改 9 和 19。先快照输入，写回旧记录后更新表。 |
| 135 sigprocmask | 以 `a0` 低 32 位替换进程屏蔽字，返回原屏蔽字。返回用户态前重新扫描待处理信号。 |
| 139 sigreturn | 恢复当前用户处理函数的备份，返回原 `a0`。无有效备份时返回 `-1`。 |
| 221 exec | `a0` 为文件名地址，`a1` 为以空指针结尾的指针数组地址。无参数也要传入含一个空指针的数组。成功时 `a0 = argc`、`a1 = argv`，保留 FD 与 PID。 |

管道沿用 63 read 和 64 write。正长度读在仍有写端时尝试读满，写端全部消失后先排空余量，再按本次实读长度返回。控制信号和故障处理见[第七章模型与证明](10-ch7-design.md)。

## 第八章的线程、同步与检测

`ch8-rattle:os/src/kernel/syscall.rs::operation` 识别 35 个调用号。`os/src/platform/syscall/mod.rs` 从 `a0…a3` 取参数，按进程查找同步对象。以下新增入口以有效下标、资源充足和计数可表示为前提。若系统调用阻塞，线程恢复后才继续调用并向当前 Trap 页的 `a0` 写回结果。

| 编号与调用 | 参数及返回 |
| --- | --- |
| 101 sleep | `a0` 为毫秒数。以当前毫秒读数加等待量得到期限，溢出时取 `u64::MAX`。登记并阻塞，获调度恢复后返回 0。用户库的 `sleep_blocking` 调用此入口，`sleep` 使用读时钟和让出循环。 |
| 178 gettid | 返回当前进程内的线程号。主线程为 0。172 getpid 仍返回所属进程号。 |
| 460 thread_create | `a0` 为线程入口，`a1` 为启动参数。子线程的 `sepc` 指向入口，`sp` 指向自己的用户栈顶，`a0` 收到启动参数。调用者得到新 TID。 |
| 462 waittid | `a0` 为目标 TID。等待自身或空槽返回 `-1`，未退出返回 `-2`，已退出则返回该槽的退出码并清槽。用户库 `waittid` 遇 `-2` 自动让出并重试。 |
| 463 mutex_create | `a0 = 1` 创建阻塞锁，其他值创建争用时让出重试的自旋型锁。返回进程内的锁编号。 |
| 464 mutex_lock | `a0` 为锁编号。经检测拒绝时返回 `-0xDEAD`，成功获得锁后返回 0。 |
| 466 mutex_unlock | `a0` 为锁编号。持有者释放时，若有阻塞者则将锁直接交给队首并唤醒它。正常返回 0。 |
| 467 semaphore_create | `a0` 为初始可用量，返回进程内的信号量编号。 |
| 468 semaphore_up | `a0` 为信号量编号。增加一个单位，有等待者就交给队首。允许跨线程通知，正常返回 0。 |
| 469 enable_deadlock_detect | `a0 = 0` 关闭两类检测，`a0 = 1` 要求互斥锁和信号量两类快照均安全才开启。成功返回 0，参数非法或开启失败返回 `-1`，两开关保持原值。 |
| 470 semaphore_down | `a0` 为信号量编号。被拒绝返回 `-0xDEAD`，获准后先减计数，若结果为负则入队阻塞。取得一个单位后返回 0。 |
| 471 condvar_create | 创建空等待队列，返回进程内的条件变量编号。 |
| 472 condvar_signal | `a0` 为条件变量编号。最多唤醒一名已有等待者，空队列不保存通知，返回 0。 |
| 473 condvar_wait | `a0` 为条件变量编号，`a1` 为已持有的锁编号。释放锁、入队、阻塞，收到通知后重取锁，成功后返回 0。重取只登记请求，跳过 464 的拒绝检查。 |

**生命周期。** 93 exit 结束当前线程。非主线程在退出时就归还 TID 并撤销用户栈和 Trap 页，尚未读取的槽可能被同号新线程覆盖。`sys_waittid` 的下标越界会触发 panic。回收已退出的线程时，内核另用清槽标志区分退出码与 `-1`、`-2` 两种状态，用户态只看到数值。主线程退出结束整个进程，移除其他线程的就绪和定时登记。220 fork 和 221 exec 要求 `tasks.len() == 1`，清除槽不会缩短向量，创建过工作线程的进程即使已等待回收也可能触发断言。

**与第七章的差异。** 129 kill 的 `a0` 仍为 PID，`a1` 低 32 位改为掩码，允许信号位 2、4、6、8、11 的组合。成功将这些位并入目标进程并返回 0，目标不存在或含未知位返回 `-1`。134、135、139 和 214 不再分发，未识别编号走 panic。35、37、80、140、215、222、400 七项直接返回 `-1`。

`verification/rv64_threads.rs` 覆盖退出、复用、回收与取消定时。`verification/rv64_sync.rs` 检查开关、拒绝后重试、信号量与条件变量重新加锁。证明范围见[第八章局部规格](03-specs.md)和 [S8、S9](04-system.md)。

## 第九章的中断、设备与网络

`ch9-rattle:os/src/kernel/syscall.rs` 的 `prepare` 从 Trap 帧取得 `a7` 及 `a0…a2`，把 `sepc` 前移 4 字节。实际入口在屏蔽中断时先取得这份快照，开启 S 态中断后再调用分派器。返回时重新取得当前 Trap 帧填写 `a0`，允许 `exec` 替换旧帧。`operation` 识别 34 个调用号，未知编号沿用原有 panic。

| 编号与名称 | 本章语义 |
| --- | --- |
| 29 connect | 参数为远端 IPv4、本地端口和远端端口。建立 UDP 对象并返回 FD。 |
| 30 listen | 为端口注册监听项，FD 表中的 `PortFd` 负责对象寿命。成功时返回监听表下标。 |
| 31 accept | 参数为监听表下标，登记当前线程并轮询网卡，命中后返回连接 FD。 |
| 1000 至 1002 | 依次为 `thread_create(entry, arg)`、`gettid()`、`waittid(tid)`。等待结果和是否回收槽位分别判断，避免把负退出码当作等待状态。 |
| 1010 至 1012 | 创建、加锁、解锁。 |
| 1020 至 1022 | 创建信号量、up、down。 |
| 1030 至 1032 | 创建条件变量、signal、wait。等待时携带要释放和重新取得的锁。 |
| 2000 framebuffer | 将 GPU 显存线性映射到调用进程的 `0x10000000`，返回该虚拟地址。 |
| 2001 framebuffer_flush | 显式刷新，成功返回 0。 |
| 3000 event_get | 键盘优先，鼠标次之。高 16 位为类型，接下来 16 位为代码，低 32 位为原始值。无输入返回 0。 |
| 3001 key_pressed | 返回 UART 接收队列是否非空，值为 0 或 1。 |

本章的 `kill` 延续位掩码语义，未接入第八章的 469 号检测开关。共享函数验证参数提取、调用号分类及相应设备策略。用户指针解引用、实际 FD 对象与外设交互的边界见[第九章设计](12-ch9-design.md)。

## 各参考分支的分发表

下表按 `ch2` 至 `ch9` 各自的 `os/src/syscall/mod.rs` 整理。✓ 表示存在分发臂，× 表示已分发但处理函数固定返回 `-1`，— 表示没有分发。符号描述参考内核支持的入口，各项的证明进度见[规格索引](03-specs.md)。仅声明常量而未分发的编号不计入。

| 编号 | 调用 | ch2 | ch3 | ch4 | ch5 | ch6 | ch7 | ch8 | ch9 |
|---:|---|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| 24 | `dup` | — | — | — | — | — | ✓ | ✓ | ✓ |
| 29 | `connect` | — | — | — | — | — | — | — | ✓ |
| 30 | `listen` | — | — | — | — | — | — | — | ✓ |
| 31 | `accept` | — | — | — | — | — | — | — | ✓ |
| 35 | `unlinkat` | — | — | — | — | ✓ | ✓ | × | — |
| 37 | `linkat` | — | — | — | — | ✓ | ✓ | × | — |
| 56 | `open / openat` | — | — | — | — | ✓ | ✓ | ✓ | ✓ |
| 57 | `close` | — | — | — | — | ✓ | ✓ | ✓ | ✓ |
| 59 | `pipe` | — | — | — | — | — | ✓ | ✓ | ✓ |
| 63 | `read` | — | — | — | ✓ | ✓ | ✓ | ✓ | ✓ |
| 64 | `write` | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| 80 | `fstat` | — | — | — | — | ✓ | ✓ | × | — |
| 93 | `exit` | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| 101 | `sleep` | — | — | — | — | — | — | ✓ | ✓ |
| 124 | `yield` | — | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| 129 | `kill` | — | — | — | — | — | ✓ | ✓ | ✓ |
| 134 | `sigaction` | — | — | — | — | — | ✓ | — | — |
| 135 | `sigprocmask` | — | — | — | — | — | ✓ | — | — |
| 139 | `sigreturn` | — | — | — | — | — | ✓ | — | — |
| 140 | `set_priority` | — | — | — | ✓ | ✓ | ✓ | × | — |
| 169 | `get_time / gettimeofday` | — | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| 172 | `getpid` | — | — | — | ✓ | ✓ | ✓ | ✓ | ✓ |
| 178 | `gettid` | — | — | — | — | — | — | ✓ | — |
| 214 | `sbrk` | — | — | ✓ | ✓ | ✓ | ✓ | — | — |
| 215 | `munmap` | — | — | ✓ | ✓ | ✓ | ✓ | × | — |
| 220 | `fork` | — | — | — | ✓ | ✓ | ✓ | ✓ | ✓ |
| 221 | `exec` | — | — | — | ✓ | ✓ | ✓ | ✓ | ✓ |
| 222 | `mmap` | — | — | ✓ | ✓ | ✓ | ✓ | × | — |
| 260 | `waitpid` | — | — | — | ✓ | ✓ | ✓ | ✓ | ✓ |
| 400 | `spawn` | — | — | — | ✓ | ✓ | ✓ | × | — |
| 410 | `trace` | — | ✓ | ✓ | — | — | — | — | — |
| 460 | `thread_create` | — | — | — | — | — | — | ✓ | — |
| 462 | `waittid` | — | — | — | — | — | — | ✓ | — |
| 463 | `mutex_create` | — | — | — | — | — | — | ✓ | — |
| 464 | `mutex_lock` | — | — | — | — | — | — | ✓ | — |
| 466 | `mutex_unlock` | — | — | — | — | — | — | ✓ | — |
| 467 | `semaphore_create` | — | — | — | — | — | — | ✓ | — |
| 468 | `semaphore_up` | — | — | — | — | — | — | ✓ | — |
| 469 | `enable_deadlock_detect` | — | — | — | — | — | — | ✓ | — |
| 470 | `semaphore_down` | — | — | — | — | — | — | ✓ | — |
| 471 | `condvar_create` | — | — | — | — | — | — | ✓ | — |
| 472 | `condvar_signal` | — | — | — | — | — | — | ✓ | — |
| 473 | `condvar_wait` | — | — | — | — | — | — | ✓ | — |
| 1000 | `thread_create` | — | — | — | — | — | — | — | ✓ |
| 1001 | `gettid` | — | — | — | — | — | — | — | ✓ |
| 1002 | `waittid` | — | — | — | — | — | — | — | ✓ |
| 1010 | `mutex_create` | — | — | — | — | — | — | — | ✓ |
| 1011 | `mutex_lock` | — | — | — | — | — | — | — | ✓ |
| 1012 | `mutex_unlock` | — | — | — | — | — | — | — | ✓ |
| 1020 | `semaphore_create` | — | — | — | — | — | — | — | ✓ |
| 1021 | `semaphore_up` | — | — | — | — | — | — | — | ✓ |
| 1022 | `semaphore_down` | — | — | — | — | — | — | — | ✓ |
| 1030 | `condvar_create` | — | — | — | — | — | — | — | ✓ |
| 1031 | `condvar_signal` | — | — | — | — | — | — | — | ✓ |
| 1032 | `condvar_wait` | — | — | — | — | — | — | — | ✓ |
| 2000 | `framebuffer` | — | — | — | — | — | — | — | ✓ |
| 2001 | `framebuffer_flush` | — | — | — | — | — | — | — | ✓ |
| 3000 | `event_get` | — | — | — | — | — | — | — | ✓ |
| 3001 | `key_pressed` | — | — | — | — | — | — | — | ✓ |

## 跨章复用时的差异

1. ch3 与 ch4 都有 `trace`。ch3 直接对数值地址做 volatile 访问，ch4 先按用户页表检查。ch5 起该分发消失。
2. ch5、ch6、ch7 用进程 stride。ch8 的线程队列改用 FIFO。`set_priority` 即使仍在分发表，也没有给 FIFO 增加优先级。
3. ch7 的 `kill` 参数表示信号编号，ch8 解释为掩码。核对两章的 [ch7 process.rs](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/438c78ca687e52efb4ad585ceda4520ba64cddab/os/src/syscall/process.rs) 和 [ch8 process.rs](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/src/syscall/process.rs)。ch8 也没有 ch7 的完整信号处理分发。
4. ch8 的七个 × 见 [process.rs](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/src/syscall/process.rs#L196-L249) 与 [fs.rs](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/src/syscall/fs.rs#L125-L151)。`ch8-rattle` 在平台分发处统一返回失败，早先章节的成功规格仅适用于对应分支。
5. 测试一个接口至少记录调用号、有效参数范围、任务身份、返回值或不返回原因、可见状态差。QEMU 内只有总通过提示不足以断言分支覆盖。
