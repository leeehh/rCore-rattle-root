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

## 各参考分支的分发表

下表按 `ch2` 至 `ch8` 各自的 `os/src/syscall/mod.rs` 整理。✓ 表示存在分发臂，× 表示已分发但处理函数固定返回 `-1`，— 表示没有分发。符号描述参考内核支持的入口，各项的证明进度见[规格索引](03-specs.md)。仅声明常量而未分发的编号不计入。

| 编号 | 调用 | ch2 | ch3 | ch4 | ch5 | ch6 | ch7 | ch8 |
|---:|---|:---:|:---:|:---:|:---:|:---:|:---:|
| 24 | `dup` | — | — | — | — | — | ✓ | ✓ |
| 35 | `unlinkat` | — | — | — | — | ✓ | ✓ | × |
| 37 | `linkat` | — | — | — | — | ✓ | ✓ | × |
| 56 | `open / openat` | — | — | — | — | ✓ | ✓ | ✓ |
| 57 | `close` | — | — | — | — | ✓ | ✓ | ✓ |
| 59 | `pipe` | — | — | — | — | — | ✓ | ✓ |
| 63 | `read` | — | — | — | ✓ | ✓ | ✓ | ✓ |
| 64 | `write` | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| 80 | `fstat` | — | — | — | — | ✓ | ✓ | × |
| 93 | `exit` | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| 101 | `sleep` | — | — | — | — | — | — | ✓ |
| 124 | `yield` | — | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| 129 | `kill` | — | — | — | — | — | ✓ | ✓ |
| 134 | `sigaction` | — | — | — | — | — | ✓ | — |
| 135 | `sigprocmask` | — | — | — | — | — | ✓ | — |
| 139 | `sigreturn` | — | — | — | — | — | ✓ | — |
| 140 | `set_priority` | — | — | — | ✓ | ✓ | ✓ | × |
| 169 | `get_time / gettimeofday` | — | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| 172 | `getpid` | — | — | — | ✓ | ✓ | ✓ | ✓ |
| 178 | `gettid` | — | — | — | — | — | — | ✓ |
| 214 | `sbrk` | — | — | ✓ | ✓ | ✓ | ✓ | — |
| 215 | `munmap` | — | — | ✓ | ✓ | ✓ | ✓ | × |
| 220 | `fork` | — | — | — | ✓ | ✓ | ✓ | ✓ |
| 221 | `exec` | — | — | — | ✓ | ✓ | ✓ | ✓ |
| 222 | `mmap` | — | — | ✓ | ✓ | ✓ | ✓ | × |
| 260 | `waitpid` | — | — | — | ✓ | ✓ | ✓ | ✓ |
| 400 | `spawn` | — | — | — | ✓ | ✓ | ✓ | × |
| 410 | `trace` | — | ✓ | ✓ | — | — | — | — |
| 460 | `thread_create` | — | — | — | — | — | — | ✓ |
| 462 | `waittid` | — | — | — | — | — | — | ✓ |
| 463 | `mutex_create` | — | — | — | — | — | — | ✓ |
| 464 | `mutex_lock` | — | — | — | — | — | — | ✓ |
| 466 | `mutex_unlock` | — | — | — | — | — | — | ✓ |
| 467 | `semaphore_create` | — | — | — | — | — | — | ✓ |
| 468 | `semaphore_up` | — | — | — | — | — | — | ✓ |
| 469 | `enable_deadlock_detect` | — | — | — | — | — | — | ✓ |
| 470 | `semaphore_down` | — | — | — | — | — | — | ✓ |
| 471 | `condvar_create` | — | — | — | — | — | — | ✓ |
| 472 | `condvar_signal` | — | — | — | — | — | — | ✓ |
| 473 | `condvar_wait` | — | — | — | — | — | — | ✓ |

第 9 章另有设备与网络调用，线程和同步接口也采用另一组编号。例如 `thread_create` 在 `ch8` 中是 460，在 `ch9` 中是 1000。具体见 `git -C rCore show ch9:os/src/syscall/mod.rs`。

## 跨章复用时的差异

1. ch3 与 ch4 都有 `trace`。ch3 直接对数值地址做 volatile 访问，ch4 先按用户页表检查。ch5 起该分发消失。
2. ch5、ch6、ch7 用进程 stride。ch8 的线程队列改用 FIFO。`set_priority` 即使仍在分发表，也没有给 FIFO 增加优先级。
3. ch7 的 `kill` 参数表示信号编号，ch8 解释为掩码。核对两章的 [ch7 process.rs](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/438c78ca687e52efb4ad585ceda4520ba64cddab/os/src/syscall/process.rs) 和 [ch8 process.rs](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/src/syscall/process.rs)。ch8 也没有 ch7 的完整信号处理分发。
4. ch8 的七个 × 见 [process.rs](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/src/syscall/process.rs#L196-L249) 与 [fs.rs](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/src/syscall/fs.rs#L125-L151)。对这些入口，应复现失败行为并核对没有业务状态变更。此前的成功规格只在对应版本重放。
5. 测试一个接口至少记录调用号、有效参数范围、任务身份、返回值或不返回原因、可见状态差。QEMU 内只有总通过提示不足以断言分支覆盖。
