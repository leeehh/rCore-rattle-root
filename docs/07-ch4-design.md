# 07　第四章的地址空间模型与契约设计

[交接说明](handoff.md) · [局部规格 C4.1–C4.7](03-specs.md) · [系统性质 S2、S3](04-system.md) · [双编译框架](02-dual-build.md)

第四章在 `ch4-rattle` 上把两个问题接起来。CPU 恢复了哪个任务？这个任务或内核代它访问一个虚拟地址时，会触及哪个物理帧的哪些字节？前者扩展第三章的 S2，后者构成 S3 的第四章实例。下文实现路径相对 `rCore/`。

## 1　从一次真实切换开始

在 `ch4` 扩展组上用 GDB 停在 `__alltraps` 第一条指令和 `trap_handler` 入口，读取 `satp`，从物理内存逐级读取三个 PTE。取到的部分样本如下。表内数字均为十六进制页号。

| 停点与活动根 | 根 PPN | `0xffff_ffff_ffff_e000` 的 PPN | `0xffff_ffff_ffff_f000` 的 PPN |
| --- | --- | --- | --- |
| 跳板入口，用户根 A | `822d4` | `822e4` | `80201` |
| Rust Trap 入口，内核根 | `82291` | `822e6` | `80201` |
| 跳板入口，用户根 B | `822e7` | `822f7` | `80201` |
| 跳板入口，用户根 C | `822fa` | `8230a` | `80201` |

三个用户根下的 `sscratch` 都是 `TRAP_CONTEXT_BASE`，对应各自独立的 S 态读写页。内核根下，同一虚拟地址落在任务 0 的内核栈中。Rust 通过 TCB 保存的 `trap_cx_ppn` 和内核物理直映访问真正的 Trap 现场。跳板则在各根下共享同一 S 态读执行页。样本数字只用于核对关系，证明中把页号作为变量。

参考分支的对应代码在 `ch4:os/src/`，本章部署代码在 `os/src/platform/task/task.rs` 和 `os/src/platform/mm/memory_set.rs`，栈顶公式在 `os/src/kernel/context.rs`。内核栈顶为 `TRAMPOLINE - i × (8192 + 4096)`，栈向下占两页，相邻栈之间留一页。初始空栈的 SP 可以等于栈顶。

## 2　入口和执行权

```text
main.rs / main.rt
    ├─ kernel::boot::run
    │    ├─ 清 BSS、日志、初始化堆和帧区间
    │    ├─ 建内核根 K，激活并同步，检查内核段权限
    │    └─ 设置内核异常入口，读取应用数
    └─ platform::start
         ├─ kernel::timer::init
         ├─ kernel::boot::prepare → 逐个安装任务 → 同步内核栈映射
         └─ 首次 __switch → trap_return → __restore → U(0)

U(i) → TrapIn(i) → K(i) ── 直接返回 ──────────────────┐
                     └── 调度 → Switch(i,j) → K(j) ──┤
                                                       ▼
                                             TrapOut(current)
                                                       ↓
                                                  U(current)
```

验证入口按上述启动顺序建立初态。后续事件由独立的 Trap 入口契约接入，量化任意满足前置条件的现场与事件。`verification/properties/` 调用共享处理函数，AnTT 把单步结果组合成有限次执行。无须在 `main.rt` 里手工排列应用、系统调用和中断。

| 阶段 | 需要建立或保持的条件 |
| --- | --- |
| `U(i)` | 唯一运行任务为 i，CPU 在 U 态，`satp = token(root[i])`，`sscratch = TRAP_CONTEXT_BASE`，`stvec = TRAMPOLINE`，地址翻译已同步。当前根下的 Trap 页等于 TCB 保存的页且归 i 所有。 |
| `TrapIn(i)` | 进入 S 态后仍用用户根。按 `os/src/platform/trap/trap.S` 保存约定的寄存器、`sepc` 和 `sstatus`，跳过 x0 和 tp。37 个字的现场最后三个字段 `kernel_satp / kernel_sp / trap_handler` 保持不变。取出这三项，再切到 K 并执行 `sfence.vma`。 |
| `K(i)` | 内核根激活，SP 属于 i 的内核栈，按物理页号取得 i 的 Trap 现场。用户缓冲区查询显式使用 i 的用户根。 |
| `Switch(i,j)` | 调度器先更新 `current`，再由 `__switch` 保存与恢复 14 个字的内核续点，全程保持 K。此过渡期允许源栈与新 `current` 不同。首次续点为 `trap_return`，挂起任务从保存处继续。 |
| `TrapOut(j)` | 设跳板入口，执行 `fence.i` 并跳到共享页内的 `__restore`。写目标用户根，执行 `sfence.vma`，设置 `sscratch`，恢复 j 的现场并 `sret`。 |

`os/src/kernel/task.rs` 用 64 位位图记录退出任务，接纳 1 至 64 个应用。调度从当前任务的下一个槽开始查找，最后允许选中自己。编号 64 代表完成，此时保留 `All applications completed!` panic。退出后本章不会立即回收任务的全部物理页。

`verification/platform/mod.rt` 的 `start` 使用一组示例地址演示首切。部署内核在首次访问任务管理器时逐个装入真实 ELF。后续的 Trap 进入和返回分别由 `verification/properties/switch.rt` 的 `delivered` 和 `checked_restore` 组合检查。读写故障、读写缺页与非法指令淘汰当前任务，取指缺页仍按参考分支进入未支持异常。时钟与 yield 触发轮转。

## 3　从页表到用户字节

部署和验证共用 `os/src/kernel/mm/walk.rs`。下面的函数在两个入口下使用同一份 Rust 源码。`P-PhysMem.words mem.now` 是 HAL 在调用时提供的页表观察函数，参数为物理页号和槽号。

```rust
//@ #[total]
pub fn translate_user<P: PhysMem>(mem: &P, root: u64, va: u64, need: u8) -> (bool, u64)
//@ ensures address { result ≡ specs.walk.translate (P-PhysMem.words mem.now) root va need }
//@ ensures offset { result.0 ≡ true → result.1 % 4096 ≡ va % 4096 }
//@ ensures bound { result.1 < 2 ^ 56 }
{
    if !canonical(va) {
        return (false, 0);
    }
    let slot = lookup(mem, root, va);
    if !slot.0 || !soft_leaf(slot.1, need) {
        return (false, 0);
    }
    (true, ppn(slot.1) * 4096 + va % 4096)
}
```

C4.1 和 C4.3 分开处理三件事。`lookup` 只表示经两级中间表到达末级槽，存在的槽可能是空的。`translate_user` 检查规范地址、V、U 和请求的全部权限位。成功时物理地址由 PPN 和原页内偏移组成。`verification/specs/Vm.antt` 的 `UserAccess` 使用 `hardware` 另行检查 CPU 的叶项条件。模型限于单 hart、Sv39、4 KiB 页、ASID 0、关闭 MXR、硬件管理 A/D 位，并要求中间表格式与归属合法。

例如 `sys_mmap` 接受 `prot=2`，将 W 置位、R 清零。软件仅请求 W 时可以通过位检查，基础 Sv39 会将这种编码判为无效。`user/src/bin/ch4_mmap2.rs` 要求建立映射成功、随后用户读触发异常。保留这个行为，分开证明软件检查和 CPU 的访问结果。参见 [RISC-V 特权规范 §12.3.2](https://docs.riscv.org/reference/isa/v20250508/_attachments/riscv-privileged.pdf#page=144)。

### C4.6　跨页写回

`trace(0/1)` 用 R 或 W 检查一个字节。读返回零扩展后的值，写仅替换目标字节为参数低 8 位。拒绝返回 -1，用户内存保持。`trace(2)` 查询本任务计数，分发前已计入本次调用，越界编号返回零。

`get_time` 在 RV64 上写 16 字节。假设指针从一页的偏移 4090 开始，下一虚页映到另一个物理帧。对有效、稳定、互不重叠的目标片段，取一次时间样本 `us`。

```text
bytes = LE64(us / 1_000_000) ++ LE64(us % 1_000_000)

页 A [4090,4096)  ← bytes[0,6)
页 B [0,10)       ← bytes[6,16)
其余用户字节       保持原值
```

`time_plan` 在读取时间前检查两段，失败时 `get_time` 返回 -1，用户字节保持原值。`verification/properties/walk.rt` 的 `split_time` 和 `denied_tail` 分别检验成功和拒绝的情况。`verification/rv64_buffer.rs` 在实际 RV64 用户态重现这两条路径。

`write` 先预检每页的读权限，失败返回 -1 且不输出。预检通过后按页传给输出端，仍要求每段独立解码为 UTF-8。调用计数先于分发，因此拒绝也会计数。

## 4　创建、修改和撤销地址空间

| 局部规格 | 可核查的实现与结论 |
| --- | --- |
| C4.2 | `os/src/kernel/mm/frames.rs` 优先取回收栈顶，栈空才取游标，交付前清零。`verification/proofs/Frames.antt` 的 `not_reissued` 通过归纳排除已发放且尚未归还的帧被再次发放。 |
| C4.7 | `os/src/kernel/mm/elf.rs` 检查加载段的页对齐、顺序、文件范围和入口覆盖。逐页复制文件内容，页尾补零。最后一段向上取整后留一页保护间隔，再放两页用户栈。平台负责解析 ELF、提供段数据和分配资源。 |
| C4.4 | `frames::request` 处理对齐、权限 1 至 7、零长与算术边界。非空区间须在同一规范半区内，避开 Trap 页和跳板。`publish` 先检查全区间，发现冲突时保持原状态。`map` 返回首个未安装的 VPN，全部成功时返回区间末端。 |
| C4.5 | 非空 `munmap` 只允许撤销完整且成功建立的匿名段。`withdraw` 确认各叶项有效，逐页清叶后释放。`sbrk` 按有符号 32 位增量检查边界，比较向上取整后的页界，成功返回旧 break。 |
| C4.3 | `os/src/kernel/mm/pte.rs` 负责编码和写入检查。`verification/properties/walk.rt` 的 `map_read_revoke` 检查发布、读取、撤销和相邻槽保持。 |

**部分分配失败**　预检通过后可能在数据帧或中间表分配时耗尽。新匿名段记录保留请求范围，已装前缀和已经取得的帧可以留存。堆增长失败时旧 break 不变，再次增长会检查已有映射。`verification/properties/frames.rt` 和 `verification/proofs/Invariants.antt` 描述这些结果。这里没有证明失败回滚或内存最终全部回收。

**地址翻译同步**　内核根激活后还要安装内核栈。`boot::prepare` 在首次切栈前要求同步。返回用户态前核对用户根、内核根、两根下的跳板、用户根下的私有 Trap 页及现场中的内核元数据。模型区分取指同步和翻译同步，以已同步的根为观察边界。参见 [RISC-V 特权规范 §12.1.11、§12.2.1](https://docs.riscv.org/reference/isa/v20250508/_attachments/riscv-privileged.pdf#page=136)。

## 5　组合 S2 与 S3

`verification/specs/Switch.antt` 的 `Protected` 要求每个任务的用户根与内核根不同，跳板映到同一特权读执行页，Trap 页映到任务自己的特权读写页。`verification/proofs/Switch.antt` 的 `user_execution` 在有限次 `Switches` 后，结合内核续点和汇编恢复契约，证明实际恢复的栈、用户根和 Trap 页都属于被选中且未退出的任务。

`verification/specs/Vm.antt` 的 `Space` 按任务和虚页记录叶项，并按物理帧记录归属。`(0,0)` 表示空闲，`(0,1)` 表示保留，`(i+1,v)` 表示任务 i 的虚页 v。初态没有同时设置 V 和 U 的映射。`VmStep` 的五种规则可以在任意一步后停下。

```text
reserve    空闲帧登记给 (i,v)
install    归属匹配且旧槽为空时写入叶项
revoke     清空叶项
release    叶项为空且归属匹配时释放帧
retain     状态保持
```

`verification/proofs/Vm.antt` 的 `invariant` 对有限次 `VmSteps` 归纳。有效用户叶项的帧归属必须匹配任务和虚页。`unique_mapping` 由此排除不同用户槽同时映射同一个帧。

`verification/proofs/Isolation.antt` 的 `current_access` 把两段有限迁移接到同一个已同步的用户根。`Represents` 要求每个可达的末级槽与抽象叶项一致。在这些前提下，用户访问成功蕴含以下结论。

```text
当前任务 i 未退出，CPU 已恢复 i 的用户现场
owner(pa / 4096) = (i+1, vpn(va))
pa % 4096 = va % 4096
初态保留帧 p 满足 pa / 4096 ≠ p
```

`handler_access` 另行处理内核代用户执行软件查询时的归属与保留帧排除。软件检查通过和硬件访问成功分别使用各自的前提。

**证明边界**　验证模型按物理槽观察 PTE，按任意观察地址跟踪字节，另有帧归属和切换状态。没有将全部 RAM 的别名、Rust 动态容器和析构、ELF 解析器、裸指针、SBI 和汇编精化到一个机器模型。实际平台仍须兑现 HAL 读写、稳定页表、合法迁移、`Protected`、`Represents` 和同步前提。尚未证明每条真实 RV64 执行都满足这些前提。

## 6　复现与部署核对

在 `ch4-rattle` 的 `os/` 下运行，完整依赖见[构建与复现](01-reproduction.md)。

```bash
make run
make dual
make check RCORE_CHECK_JOBS=8
make check-bss
make check-trap
```

`make dual` 生成部署内核和 `target/verification/verified/ch4.mir`。`make check` 包含正式验证、38 个指定目标的变异检查、27 项宿主测试和 QEMU 运行。三组用户程序分别为 8、11、21 个，按相同 ELF 与 `ch4` 对照。8 个应用的组另测 TRACE。独立的 RV64 应用检查读写拒绝、跨页写回、自身切换和帧复用清零。两个 GDB 检查分别观察 BSS 清零边界及三个用户根下的 Trap 页、栈和跳板。
