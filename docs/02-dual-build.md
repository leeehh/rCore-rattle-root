# 02　双编译与模块化验证

[交接说明](handoff.md) · [环境与运行](01-reproduction.md) · [规格索引](03-specs.md) · [系统性质](04-system.md) · [章节记录模板](templates/evidence.md)

双编译共享内核的 Rust 实现。部署构建用 Cargo 和 rustc 生成 RV64 镜像。验证构建从同一份源码提取契约，让 Rattle 和 AnTT 在 x86-64 Linux 模型下检查内核逻辑。两条路径独立构建，验证所得的 MIR 不参与 RV64 编译或链接。

## 两个入口，一份内核

```
         部署路径                         验证路径

         main.rs                         main.rt
            │                               │
       Rv64::at_boot()                Model::at_boot()
            │                               │
            └──────────────┬────────────────┘
                           ▼
                    kernel::boot::run
                           │
                 ┌─────────┴─────────┐
                 │    kernel/        │
                 │    hal/           │
                 │    共享业务逻辑   │
                 └─────────┬─────────┘
                           │
            ┌──────────────┴───────────────┐
            ▼                              ▼
       platform/Rv64                platform/Model
            │                              │
      SBI / MMIO / 内存              AnTT 规格与证明
            │                              │
        RV64 内核                    Verified MIR
            │
           QEMU
```

外层仓库管理 `docs/` 和两个子模块。下表的路径均相对 `rCore/`。在已接入双编译的 `chN-rattle` 分支修改章节实现，公用工具由这个子模块自己的 `main` 分支维护。

| 路径 | 作用 |
| --- | --- |
| `os/src/main.rs`、`os/src/platform/` | RV64 入口和硬件适配器。读取链接符号和寄存器，完成实际内存访问、设备操作及汇编交接。 |
| `os/src/kernel/` | 两条路径共用的内核实现，包含数据结构、控制流、打印宏和函数契约。 |
| `os/src/hal/` | 以 trait 声明平台接口、调用条件、观察量与状态变化。 |
| `easy-fs/src/verified/` | 第六章起参与提取的文件系统算法与端口。内核和宿主打包器都通过 easy-fs 使用这些 Rust 实现。 |
| `verification/main.rt`、`verification/platform/` | 验证入口和平台模型。模型实现同一组 HAL 接口，并证明模型方法履行接口契约。 |
| `verification/properties/` | 独立的组合性质。用普通函数调用共享实现，以 `requires`、`ensures` 和 `prove!` 检查结论。 |
| `verification/specs/Lib.antt` | 共享契约引用的数学函数、状态谓词和迁移关系。 |
| `verification/proofs/Lib.antt`、`Invariants.antt` | 默认证明规则、手写定理，以及循环不变量和终止度量。 |
| `verification/run.py`、`tests.rs`、`qemu.py` | 本章的验证配置和反例、宿主 Rust 测试、QEMU 回归。 |
| `main:tools/rs2rt/`、`main:tools/verification/` | 标注转换器、驱动、共用语言项和默认证明文件。 |

## 从 Rust 源码到验证工程

前五章的 `verification/run.py` 都指定 `modules=("hal", "kernel")`。从第六章起改为 `modules=("hal", "kernel", "verified")`。驱动在临时目录并列放置 `os/src/hal/`、`os/src/kernel/` 和 `easy-fs/src/verified/`，由同一转换器生成三个模块。`verified/` 中的 `bitmap.rs`、`cache.rs`、`layout.rs`、`inode.rs`、`directory.rs` 和 `vfs.rs` 都会生成对应的 `.rt`。外层 easy-fs 文件中的锁、缓存容器、磁盘结构体转换和真实设备操作保留在部署侧。

以下是前八章共有的 `os/src/kernel/logging.rs` 中的日志筛选函数，省略了说明注释。

```rust
//@ #![dialect(Rust)]

//@ #[total]
pub fn enabled(level: u8, ceiling: u8) -> bool
//@ ensures { result ≡ leb level ceiling }
{
    level <= ceiling
}
```

部署时 `rustc` 将 `//@` 行作为注释。转换时 `rs2rt` 识别独立行标注，用等宽空格替换标记，保留行号和字节偏移。上例要求对所有 `u8` 输入，返回值等于数学上的“小于等于”判断。转换器检查标注位置，擦除证明节点后核对 Rust 语法树和词法单元。驱动随后对生成目录执行 `rs2rt --check`。AnTT 命题由后续正式验证检查。

- 每个共享文件开头声明一次 `//@ #![dialect(Rust)]`。函数属性写在签名前，前后置条件写在完整签名之后、函数体或声明分号之前。多行标注的每一行都带 `//@`。
- 契约名可省略。为关键条件取名，便于在验证错误和反例测试中识别失败目标。共享函数体内可用 `//@ prove! { ... };` 声明中间结论。较长的数学定义放进 `specs/`，通过 `specs.名称` 引用。
- 共享源码的条件编译仅支持 `#[cfg(test)]`。板级配置、环境变量和汇编留在平台侧。宏由两个编译器分别展开，转换器不展开宏。
- 驱动将生成的共享模块与章节、框架提供的手写 `.rt` 组装到独立构建目录。在生成树中，`kernel/boot.rs` 对应 `kernel/boot.rt`，目录入口 `name/mod.rs` 或 `name/mod.rt` 对应 `name.rt`。修改原始文件，下一次构建会重建相应模式的输出目录。

在外层仓库根目录执行以下命令，可在保留当前章节分支的同时查看工具和各章的详细说明。

```bash
git -C rCore show main:tools/rs2rt/README.md
git -C rCore show main:tools/verification/driver.py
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

## 如何读函数证明

**调用者证明前提，函数实现证明保证。** 每个受验证的调用点都要满足 `requires`。函数的 `ensures` 约束正常返回的结果和状态。`#[total]` 额外要求函数在模型的执行假设下终止、不发生 panic。调用方可使用被调用函数的契约，无需展开其函数体。Rattle 会分别检查纳入验证工程的函数，入口无需枚举每条执行路径。

Rattle 的[分离逻辑](../rattle/rattle/logic/README.md)处理所有权、借用与资源分离，使调用方可以保留其他独立资源的不变量。`&mut` 参数的 `.old` 和 `.new` 分别描述借用开始和结束时的值，`&` 参数用 `.now`。AnTT 规格里的 `×` 表示逻辑合取。

**第一章的 BSS 清零。** `hal::Platform` 声明 `ghost watch` 和 `ghost byte`，模型将它们映射到任意观察地址及其字节值。`bss::clear` 的循环不变量描述已清零的前缀、当前游标和其余位置的旧值，剩余字节数用作终止度量。清零结束时，任意地址在区间内为零，在区间外保持原值。日志初始化可以随后使用全局内存。启动入口检查正常退出请求，`properties/panic.rt` 另行检查错误报告和失败退出请求。

**第二章的应用交接。** `main.rt` 检查到首次调度。后续 Trap 的现场和原因作为环境输入，`Batch::on_trap` 及 `trap::handle` 分别对满足契约的输入接受验证。`properties/batch.rt` 中的 `two_apps` 串联异常、再次调度、写入、退出和关机。`proofs/Lib.antt` 证明具体的单步关系 `Step` 可经 `view` 映射到 `AppStep`，并对 `Steps` 归纳，证明有限合法路径上游标不会倒退，任意两次成功启动的应用编号严格递增。详见[系统性质](04-system.md)。

**第三章的硬件模型。** `os/src/platform/` 的汇编和裸指针代码只在 RV64 路径构建。验证路径在 `verification/platform/` 手写 `cpu.rt`、`csr.rt`、`trap.rt`、`switch.rt` 和 `timer.rt`。它们与共享实现使用同一组 `TrapContext`、`TaskContext` 类型。模型给出寄存器、内核栈和定时器的读写步骤，Rattle 检查这些步骤的后置条件。以 `__switch` 为例，先写旧槽再读新槽，因而同槽交接会读回刚才保存的现场。

第三章将 AnTT 规格按 `Machine`、`Scheduler`、`Syscall` 拆分，在 `specs/Lib.antt` 导出。共享契约通过 `specs.machine`、`specs.scheduler`、`specs.syscall` 引用它们。`proofs/Lib.antt` 加载机器与调度定理。`properties/` 通过实际调用检查任意合法单步和具体组合，AnTT 对有限路径归纳，二者均经过正式验证流程。详见 [S2](04-system.md)。

**第四章的内存模型。** 共享 `kernel/mm/` 实现三级遍历、PTE 更新、帧处理、区间策略、ELF 页装载和用户缓冲区分段。平台模型按物理页和槽号提供表项，按任意观察地址记录字节。AnTT 用 `Represents` 连接用户根的查询结果与帧归属模型。见[第四章说明](07-ch4-design.md)。

**第五章的进程模型。** `kernel/process.rs` 与 `kernel/task.rs` 分别处理进程生命周期和 stride 选择。两侧平台分别提供真实容器和模型观察量。`proofs/System.antt` 的 `Trace` 同步进程、调度和内存的提交点。`project_trace` 证明同一条有限路径满足三种迁移关系，`process_access` 将用户访问归属到存活进程的当前镜像。见[第五章说明](08-ch5-design.md)。

**第六章的文件和设备模型。** `kernel/fs/` 负责名称、打开模式、FD 表和用户缓冲区，`verified/` 负责磁盘布局、索引、缓存和目录，`kernel/block.rs` 约束一次块请求的提交、等待和取回。`properties/{files,directory,storage,block}.rt` 分别组合调用这些实现。`proofs/IoSystem.antt` 把文件操作关联到进程与当前用户根，`proofs/Device.antt` 单独证明设备模型在保留页假设下的写入隔离。见[第六章说明](09-ch6-design.md)。

**第七章的管道与信号。** `kernel/argv.rs` 构造未发布的参数栈，`kernel/fs/pipe.rs` 执行传输决策与单字节动作，`kernel/record.rs` 检查跨页记录，`kernel/signal.rs` 决定投递和恢复。平台负责动作表的索引访问、引用计数、页表和真实调度。`verification/platform/signal.rt` 与 `platform/fs/pipe.rt` 为动作表和环内字节提供模型。组合性质见[第七章](10-ch7-design.md)。

**第八章的线程与同步。** `kernel/task.rs` 从就绪队列头选择线程，`kernel/timer.rs` 按一次时钟快照处理到期项。`kernel/trap.rs` 在共享的进程页表下检查当前线程的 Trap 映射。`verification/proofs/Switch.antt` 的 `siblings` 将线程身份与用户态的 `satp`、`sscratch` 和 Trap 页关联。`kernel/sync.rs` 处理互斥、信号量与条件变量，`verification/proofs/Threads.antt` 的 `Run` 将调度步骤与锁、信号量的有限迁移关联起来。

`kernel/deadlock.rs` 中的 `is_safe` 是共享实现。`hal/deadlock.rs` 定义读取和更新模拟快照的 `Scratch` 接口。部署侧的 `os/src/platform/sync/deadlock.rs` 持有真实资源表的只读借用，在独立副本上模拟释放。`verification/platform/deadlock.rt` 提供双线程模型。`verification/proofs/Deadlock.antt` 证明通用扫描返回真当且仅当这类资源的当前请求存在安全序列。见[第八章说明](11-ch8-design.md)。

**第九章的中断与设备。** `kernel/interrupt.rs` 对两个 HAL 接口分别验证配置和领取、分派、完成的顺序。`kernel/block.rs` 处理异步请求生命周期和描述符，`kernel/gpu.rs` 与 `kernel/mm/` 关联显存和地址翻译。`kernel/fifo.rs` 同时供就绪队列、UART、键鼠、套接字使用。`verification/proofs/` 下的 `Trap.antt`、`Block.antt`、`Input.antt` 和 `Net.antt` 证明有限执行中现场、请求和消息顺序的性质。详见[第九章设计](12-ch9-design.md)。

## 构建和排查

先按[环境与运行](01-reproduction.md)准备子模块、分支和所需用户程序。在外层仓库根目录使用 `make -C rCore/os 目标`，或进入 `rCore/os/` 直接执行下表命令。

| 命令 | 执行内容 |
| --- | --- |
| `make run` | 构建 RV64 内核并在 QEMU 中启动。可加 `LOG=TRACE` 观察日志。 |
| `make mir` | 转换和组装后执行前端 `rattle mir`，快速检查语法与模块，跳过证明。 |
| `make verify` | 正式执行下列四个阶段，导出经过检查的 MIR。 |
| `make dual` | 完成 `build` 和 `verify`。启动 QEMU 另用 `make run`。 |
| `make check` | 正式验证后运行指定反例、宿主 Rust 测试和 QEMU 回归。 |
| `make check-bss`、`make check-trap` | 独立的 GDB 检查。九章都有 BSS 检查，第二至九章另有 Trap 检查。 |
| `make check-block` | 第六至九章用 GDB 观察实际 VirtIO 队列的一次读与一次写，运行使用独立的可写镜像副本。 |
| `make check-pipe` | 第七、八章用独立镜像检查 1000 轮管道传输。 |
| `make check-signal` | 第七章在 GDB 中观察信号投递，核对 `sigreturn` 之后的现场、页表与实际返回寄存器。 |

构建驱动按阶段写出文件。预览产物放在 `os/target/verification/preview/`，正式产物放在 `os/target/verification/verified/`。目录中的 `src/` 保存本次验证工程。产物名以章节名开头，各章 AnTT 导入统一使用 `Rattle.rcore` 命名空间。

| 正式阶段 | 输入和结果 | 出错时先看 |
| --- | --- | --- |
| `contracts` | 读取 `src/main.rt` 与 `specs/`，生成 `chN.contracts` | 标注、导入、类型和规格定义 |
| `theorem` | 结合契约和 `proofs/`，检查各函数和手写证明，生成 `chN.theorem` | 具体失败目标、调用前提、循环不变量和下降量 |
| `typing` | 检查定理中的 MIR 类型和静态初始化，生成 `chN.typing` | 类型、布局及初始状态 |
| `verdict --mir` | 基于前面检查的结果做程序级检查，输出 `chN.mir` | 驱动要求 MIR 非空，且未生成附加公理清单 |

默认情况下，`verification/run.py` 在 `rCore/` 执行 `git archive main:tools`，从**子模块自己的本地 `main` 分支**一次取出已提交的转换器和驱动。章节自己的 `verification/proofs/Lib.antt` 优先于框架默认文件。第二章的 QEMU 差分回归读取本地 `ch2`，第三至九章读取各自的 `chN` 或 `origin/chN`。

- `RCORE_TOOLS` 可指向含 `rs2rt/` 和 `verification/` 的本地工具目录，便于联调尚未提交的改动。`RS2RT` 可直接指定已构建的转换器。
- `RATTLE` 默认使用 `PATH` 中的 `rattle`。`RATTLE_ROOT` 默认指向外层仓库的 `rattle/rattle/`。缺少预构建逻辑库时，驱动会在该目录执行 `bazel build //bazel:checked_linux_logic`。

## 证明与运行各能说明什么

- **正式证明**以输入满足前置条件、平台履行 HAL 契约为前提，覆盖共享代码发出的请求、模型中的状态变化以及明确写出的定理。真实的链接布局、可访问内存、CSR、汇编、SBI 和 MMIO 由部署环境负责。
- **反例检查**保留契约和证明，只在临时副本中改动共享 Rust 实现或平台模型。各章数量见[复现记录](01-reproduction.md)。每项要求 `contracts` 成功、`theorem` 在指定目标失败，并由求解器的反例或变异后宿主程序的失败提供见证。例如，第二章将游标推进量从 1 改成 2，必须违反 `returns-clause-step`。第三章还针对模型修改 SPIE 和 SIE 的传递、到期判断、中断投递资格或保存的用户 PC，检查相应后置条件能否排除错误。
- **运行检查**用宿主测试记录调用和边界输入，用 QEMU 观察实际输出、异常和退出命令，用 GDB 查看清零范围或恢复现场。第二至九章对照两个内核时使用相同的用户程序。第六至九章对每个内核提供同一磁盘镜像的独立副本。第三章允许因抢占而产生的跨任务输出交错。
- **结论范围**限于已写出的前提与观察量。两种编译器各自展开宏，临时值析构、指针与机器语义也可能不同。完整的 RV64 机器码等价性、硬件事件轨迹以及任意用户程序的终止性仍在证明范围之外。

## 接入下一章

1. 从对应 `chN` 的实际入口和失败分支梳理调用链，在 `chN-rattle` 中把可共享逻辑写入 `kernel/`，把硬件边界声明在 `hal/`。
2. 在两侧平台分别实现接口，为观察量定义模型。通过契约描述前提、可见效果和保持不变的资源，按需添加 AnTT 定义、不变量及组合性质。
3. 在 `verification/run.py` 注册章节名、提取模块和反例。用 `make mir` 快速迭代，再运行 `make dual`、`make run`、`make check` 及适用的现场检查。
4. 用[记录模板](templates/evidence.md)把每条结论对应到真实调用、证明目标和运行观察，在该分支的 `verification/README.md` 中写清覆盖范围与假设。
