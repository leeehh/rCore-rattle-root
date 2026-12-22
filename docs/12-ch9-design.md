# 12　第九章中断与设备 I/O 的验证设计

[交接说明](handoff.md) · [C9.1 至 C9.9](03-specs.md) · [S10 至 S12](04-system.md) · [系统调用表](05-syscalls.md) · [第八章](11-ch8-design.md)

`ch9-rattle` 在 `ch9` 上实现双编译。第九章允许系统调用在内核态被时钟和外部中断打断，块设备也从启动期同步等待切换到运行期中断唤醒。验证沿着三条执行路径展开。S10 处理内核被打断后如何继续执行，S11 处理异步块请求从提交到返回的资源归属，S12 处理输入事件和网络报文的投递顺序。

路径相对于 `rCore/`。下文的 `kernel/`、`hal/` 和 `platform/` 省略 `os/src/` 前缀，验证模型保留 `verification/` 前缀。

## 1　构建与验证入口

准备好[构建环境](01-reproduction.md)和本地 `main`、`ch9` 分支后，在 `rCore/` 执行。第九章随仓库提供 `user-ch9/`，无需准备第二至八章的外部 `user/`。

```sh
git switch ch9-rattle
cd os
make run
```

默认使用串口和无窗口显示。`make run GUI=on` 打开图形窗口，`make run TEST=1` 启动用户测试。`make dual` 同时构建 RV64 内核、磁盘镜像和经过验证的 MIR。`make mir` 只生成前端 MIR，正式检查使用 `make verify`。

`verification/run.py` 从本地 `main:tools` 加载公共工具，把 `os/src/kernel/`、`os/src/hal/`、`easy-fs/src/verified/` 转成 `.rt`。部署端的驱动、页表、调度器、系统调用适配和网络栈位于 `os/src/platform/`。验证端由 `verification/platform/` 实现 HAL，用 `verification/properties/` 检查组合场景。`verification/specs/` 定义抽象状态和迁移关系，`verification/proofs/` 提供循环不变量及 AnTT 证明。

```text
os/src/main.rs                         verification/main.rt
Rv64::at_boot(dtb_pa)                  Model::at_boot()
          └───────────────┬──────────────────┘
                  kernel::boot::run
          ┌───────────────┴──────────────────┐
platform::start                        platform::start
task::run_tasks                        初始线程入队并出队
          │
  用户态 → __alltraps → trap_handler → 系统调用等
                                      │ SIE 开启时
                       __alltraps_k → trap_from_kernel
                                      │
                          __restore_k → 继续原内核调用
```

验证入口在首次选择初始线程后结束。之后可能发生的 Trap、设备完成和报文到达，各自由相应共享函数的契约和有限迁移轨迹刻画。`main.rt` 无需模拟整段用户程序或等待未来中断。

## 2　启动、Trap 与 PLIC

**C9.1 启动顺序**　`kernel/boot.rs` 的 `run` 先清零 `[sbss, ebss)`，在切换页表前读取设备树里的时钟频率，再初始化内存、UART、日志、GPU、键盘、鼠标、Trap、定时器和 PLIC。随后 `fs::list_apps` 访问文件系统，`task::add_initproc` 加载初始进程，最后才置位 `DEV_NON_BLOCKING_ACCESS`。列目录和加载初始进程时，磁盘请求同步完成，不依赖可调度的等待线程。HAL 用阶段约束相邻操作，BSS 循环对任意被观察地址检查区间内清零、区间外保持。

**C9.2 Trap 和调用入口**　`platform/trap/mod.rs` 的两个入口共用 `kernel/trap.rs` 的 `dispatch`。用户 ECALL 经 `kernel/syscall.rs` 的 `prepare` 把 `sepc` 加 4，读取 `a7` 和 `a0–a2`，随后打开 SIE 并执行系统调用。返回时重新取得当前 Trap 页写回 `a0`，因为 `exec` 可以替换原现场。`operation` 识别 34 个调用号，未支持的调用仍进入 panic 路径。

| 来源 | 时钟中断 | 外部中断 | 同步异常 |
| --- | --- | --- | --- |
| 用户态 | 重设下一次中断，唤醒到期线程，当前线程让出 | 调用板级 IRQ 处理函数 | ECALL 进入系统调用，访存故障和非法指令记为进程信号，其他未支持异常 panic |
| 内核态 | 重设下一次中断并唤醒到期线程，恢复原内核执行 | 调用同一 IRQ 处理函数，返回原内核现场 | 未支持，panic |

**S10 内核中断返回**　`verification/specs/Trap.antt` 的 `Kernel` 记录执行者、页表根、PC、SP、寄存器、SIE、临界区深度和最外层保存的开关。`UPIntrFreeCell` 进入首层时记住原 SIE，嵌套期间保持关中断，仅在最后退出且原先允许时重新开启。`Run` 在两个调度点之间组合进入、退出和合法内核中断。

`verification/proofs/Trap.antt` 的 `no_preemption` 排除内核时钟直接抢占。`restored` 在栈空间足够且现场合法的前提下，检查 34 字内核帧的压栈和恢复。模型区分汇编实际保存的寄存器、按帧长恢复的 SP、恒为零的 x0 和约定保持的 tp。`balanced` 和 `resumed` 证明临界区从零层回到零层时，原执行者、页表根、返回位置、栈和寄存器保持，SIE 与 CSR 入口和 `sret` 的位操作一致。中断仍可改变设备队列、使其他线程就绪，系统调用也可主动阻塞或调度。

**C9.3 PLIC 分派**　`os/Makefile` 固定 VirtIO 总线槽位。槽 `n` 的设备基址为 `0x10001000 + n × 4096`，中断源编号为 `n + 1`。`platform/boards/qemu.rs` 通过共享的 `kernel/interrupt.rs::configure` 配置 hart 0 的 PLIC，基址 `0x0c000000`，S 模式阈值为 0，M 模式阈值为 1，启用的四个源优先级均为 1。

| 设备 | 总线槽 | MMIO 基址 | 中断源 | 实际处理 |
| --- | --- | --- | --- | --- |
| UART | 独立 | `0x10000000` | 10 | 读取字符并入队 |
| 块设备 | 7 | `0x10008000` | 8 | 确认设备中断，取完成项并通知等待者 |
| GPU | 6 | `0x10007000` | 7 | 显式刷新，未启用该 PLIC 源 |
| 键盘 | 5 | `0x10006000` | 6 | 收集键盘事件 |
| 鼠标 | 4 | `0x10005000` | 5 | 收集鼠标事件 |
| 网卡 | 3 | `0x10004000` | 4 | 主动轮询，未启用该 PLIC 源 |

`kernel/interrupt.rs` 的 `registers` 检查源编号 1 至 95，计算优先级寄存器和使能字、位。`service` 依次执行 `claim → route → dispatch → complete`。正常处理后写回原中断源编号。未知源停在 claim 之后，由板级代码 panic。参考分支 `ch9` 的 `2148fcf` 已修正键鼠设备与中断源的对应关系，两个内核使用相同接线。

## 3　DMA 与异步块设备

**C9.4 连续页**　`platform/drivers/bus/virtio.rs` 的 `VirtioHal::dma_alloc` 通过帧分配器取得连续页。`kernel/dma.rs` 的 `reserve` 保留参考实现的严格上界 `current + pages < end`，失败时游标不动。非空分配按 `next − 1 − i` 产生降序页号，最后一个页框对应最低物理页。`physical` 将 44 位范围内的页号乘以 4096，`release_page` 按升序给出归还页号。平台在 `QUEUE_FRAMES` 中按批保留页框，`dma_dealloc` 根据起始页和页数取出整批，按升序核对页号后释放各页。请求缓冲区需要地址转换时，平台查询内核页表。契约覆盖地址运算和区间，分配器实际提供独占、清零且在使用期间有效的页仍是平台前提。

**C9.5 提交与完成**　文件系统经 `BlockDevice` 调到 `platform/drivers/block/virtio_blk.rs`，读写共用 `kernel/block.rs` 的 `transfer`。启动期提交后同步等待。异步调用和中断处理通过同一组按 token 索引的条件变量相连。

```text
调用线程                                  块设备和 IRQ 8
持有控制器保护，提交请求 ───────────────→ 设备可立即完成 DMA
取得 token，wait_no_sched 登记并阻塞
释放控制器保护                             ack → pop_used
调用 schedule 保存现场                     → signal(condvars[token])
       └──────── 两步的先后均允许 ──────────────┘
线程重新运行，读取响应状态，返回或 panic
```

临界区覆盖提交和等待登记。设备可以先写出完成项，CPU 要到释放保护后才能处理中断。此时线程可能还没执行 `schedule`。中断路径反复调用 `block::service`，每次只通知取出的 token，空队列不发通知。`transfer` 用任意一个数据字节刻画成功读写方向，失败状态保留上层断言。

`platform/drivers/block/queue.rs` 用连续两页保存拆分环。16 个描述符可容纳 5 条三项链，链头 token 为 `0、3、6、9、12`。`chain`、`slot`、`advance` 和 `descriptor` 检查槽位互换、16 位游标回绕与三项布局。设备读 16 字节请求头，按方向读或写 512 字节数据，最后写 1 字节响应。每个请求头固定在第一页 `512 + 16 × 槽号` 处，避免异步提交返回后设备继续读取已经失效的栈上请求头。该修复与下节 GPU 修复均已独立纳入参考分支 `ch9` 的 `edb2233`。

**S11 在途请求与 token 复用**　`verification/specs/Block.antt` 的 `Queue` 为每次请求分配新的逻辑身份，用 `ticket` 记录可复用 token 当前属于谁。`Step` 分别描述发布、设备完成、登记等待、解锁、调度、中断通知和恢复。`verification/proofs/Block.antt` 在这些步骤组成的有限 `Run` 上证明以下性质。

- `unique`、`disjoint` 证明不同在途请求占用不同描述符链和请求头。`in_flight` 保证设备尚未完成时，数据和响应仍由该请求保留。
- `delivery` 证明完成且已解锁的请求可以按原 token 通知，释放票据且不改变其他请求的通知数。`once` 证明发过的通知不会重复。`early` 展示设备先于登记完成、通知先于调度发生的一条合法轨迹。
- token 可以早于旧调用返回而复用。新请求须提供独立的线程及与仍被保留区域不相交的数据、响应区。`exclusive` 和 `reused` 在此条件下保持两次调用的隔离。在队列、数据、响应区彼此分离的前提下，`read_only` 和 `write_source` 证明模型允许设备写入的范围不含请求头和写盘数据源。

这些结论不保证设备最终完成或调度器最终选中等待者。真实 DMA 可见性、页表翻译、挂起栈上的响应字节和缓存区的生命周期由部署平台负责。

## 4　字符、输入和显示

**C9.6 UART 与键鼠**　UART 和两个 VirtIO 输入设备各有自己的 FIFO。一次 IRQ 收集可用项，非空批次发一次条件变量通知。读者等待时先登记再释放保护。`kernel/input.rs` 把事件类型、代码和原始值按 16、16、32 位编码，保留鼠标负位移的原始位模式。`event_get(3000)` 优先读取键盘，键盘为空才检查鼠标，两者皆空返回 0。全零事件也编码成 0。`key_pressed(3001)` 查询 UART 读缓冲区。不同设备的到达次序没有全局 FIFO 保证。

**C9.7 GPU**　`framebuffer(2000)` 经 `platform/syscall/gui.rs` 调用 `kernel/gpu.rs`。设备返回物理基址和长度，避免反复构造指向同一帧缓冲区的可变切片。有效区间须非空、按页对齐且位于 `[0x80200000, 0x88000000)`。首次映射从用户虚址 `0x10000000` 开始，权限为 U/R/W，无执行权限。这个数值与内核 UART 地址相同，使用的页表和物理目标不同。

`verification/properties/walk.rt` 的 `framebuffer_byte` 给定已连接的两级父节点和空闲叶槽，发布带 V/U/R/W 的叶项，再通过三级走表证明任意区间内字节翻译为帧缓冲区基址加字节偏移。`verification/proofs/Gpu.antt` 的 `shared` 证明两个合法映射对同一设备的每个区间内字节给出相同物理地址。`fork` 只在源、目的页框不同时复制，避免共享页自拷贝。`framebuffer_flush(2001)` 显式刷新，模型清除脏标志，保留映射信息。像素如何显示由真实设备和 QEMU 检查。

## 5　套接字与报文投递

**C9.8 套接字**　`platform/syscall/net.rs` 的 `connect(29)` 创建 UDP 对象并返回 FD。`listen(30)` 在 FD 表中保留 `PortFd` 管理生命周期，返回监听表下标。`accept(31)` 登记当前线程，主动调用 `net_interrupt_handler` 轮询。匹配的 SYN 消费第一个可接收的监听项，创建 TCP 对象并把新 FD 写入登记线程的 Trap 现场 `a0`。

`kernel/net/mod.rs` 的 `first` 查找最低匹配下标，未找到则返回表长。空槽、监听项和已连接端点有不同标签。UDP 和 TCP 共用远端 IP、本地端口、远端端口三元组，协议未纳入匹配键。允许重复键时，`verification/proofs/Net.antt` 的 `unique` 约束首次匹配结果。`claim` 读取并清除这一次接收许可。

**C9.9 报文传递**　`accept` 和 `read_packet` 在需要数据时轮询网卡。`platform/net/mod.rs` 将帧交给 `lose-net-stack` 解析。ARP 请求由平台回复，UDP 载荷交给匹配端点。共享 `tcp` 按顺序处理 SYN、FIN、无数据 ACK 和普通数据。FIN 回复后继续尝试投递载荷，长度可以为零。读操作从端点队首取一个报文，`fragment` 按用户缓冲区各页剩余容量复制前缀。短读丢弃该报文剩余部分，TCP 也采用这一规则。

**S12 队列顺序与投递目标**　`verification/proofs/Input.antt` 的 `ordered` 证明单个输入队列的第 `i` 次出队对应第 `i` 次入队。`Net.antt` 的 `invariant` 对端点重建、轮询、投递和读取组成的有限轨迹保持队列关系。`received` 证明当前端点实例已读出的报文按投递次序排列，且每个报文的目的键与该端点一致。`join` 证明把用户容量拆成多段与一次截取同长度前缀等价。证明从已经解析和投递的事件或报文开始，不涵盖链路可靠性、TCP 重传重排或最终到达。

## 6　运行检查与信任边界

差分回归使用修正后的本地 `ch9`。除键鼠绑定、请求头和显存修复外，`41649a0` 用原始地址传递 34 字内核 Trap 帧并按无符号时间排序，`ac11432` 在 DMA 释放时移除并销毁对应批次的页帧所有者。

在 `rCore/os/` 执行下列检查。`make check` 包含主机检查和 QEMU 差分，三个 GDB 检查分别运行。

| 命令 | 检查内容 |
| --- | --- |
| `make check-host` | 正式验证、指定变异被拒绝、共享 Rust 单元测试、easy-fs 和打包器测试 |
| `make check-qemu` | 给 `ch9` 和 `ch9-rattle` 使用相同镜像的独立副本，核对 59 个应用的目录、shell、设备行为和 43 项用户测试的预期退出码 |
| `make check-bss` | 在真实启动现场写入非零模式和两侧哨兵，观察首个清零写入，在解析设备树之前核对完整 BSS 和哨兵 |
| `make check-trap` | 核对用户态 37 字 Trap 帧、页表根、内核栈保护页及 MMIO 映射。分别捕获 S 模式时钟和外部中断，核对 34 字帧、CSR、原 PC 与 SP，检查期间未进入 `__switch` |
| `make check-block` | 跟踪一次异步读和一次异步写，核对 DMA 页、三项描述符、扇区、提交与完成 token、通知对象、恢复现场、成功状态和 512 字节数据 |

`verification/qemu.py` 通过 QMP 查看实际总线槽位，向 `inputdev_event` 注入键鼠事件，包括两个队列均非空的情形。`gui_shape` 检查 1280 × 800 截图的 RGB 像素计数并逐字节比较两个内核的图像。网络检查在宿主机回送 UDP 数据，并访问 `tcp_simplehttp` 的 `/` 和 `/close`。

形式化结论以共享代码契约、合法状态迁移和 HAL 表示关系为前提。单 hart 上的中断屏蔽、汇编与 CSR、实际 MMIO 和 DMA、设备响应、第三方驱动与协议解析、内核容器及引用生命周期都需要部署实现满足相应假设。QEMU 和 GDB 为这些对应关系提供具体执行样本，覆盖范围限于所运行的场景。
