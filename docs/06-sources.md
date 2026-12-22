# 06　源码与资料索引

[项目交接](handoff.md) · [构建与复现](01-reproduction.md) · [双编译框架](02-dual-build.md) · [规格目录](03-specs.md)

## 当前工程

外层仓库的 [.gitmodules](../.gitmodules) 登记两个子模块。以下分支均属于 [rCore](https://github.com/leeehh/rCore-rattle)。章节源码按分支查看，切回 `main` 后仍可用 `git show` 读取。

| 要找的内容 | 入口 |
| --- | --- |
| 公用工具 | [main 的 README](https://github.com/leeehh/rCore-rattle/blob/main/README.md) · [标注转换器](https://github.com/leeehh/rCore-rattle/tree/main/tools/rs2rt) · [验证驱动](https://github.com/leeehh/rCore-rattle/blob/main/tools/verification/driver.py) |
| 第一章 | [参考实现 ch1](https://github.com/leeehh/rCore-rattle/tree/ch1/os) · [共享启动逻辑](https://github.com/leeehh/rCore-rattle/blob/ch1-rattle/os/src/kernel/boot.rs) · [验证说明](https://github.com/leeehh/rCore-rattle/blob/ch1-rattle/verification/README.md) |
| 第二章 | [参考实现 ch2](https://github.com/leeehh/rCore-rattle/tree/ch2/os) · [批处理实现](https://github.com/leeehh/rCore-rattle/blob/ch2-rattle/os/src/kernel/batch.rs) · [验证说明](https://github.com/leeehh/rCore-rattle/blob/ch2-rattle/verification/README.md) |
| 第二章的迁移与证明 | [状态与迁移](https://github.com/leeehh/rCore-rattle/blob/ch2-rattle/verification/specs/Lib.antt) · [精化和归纳](https://github.com/leeehh/rCore-rattle/blob/ch2-rattle/verification/proofs/Lib.antt) · [组合场景](https://github.com/leeehh/rCore-rattle/blob/ch2-rattle/verification/properties/batch.rt) |
| 第三章 | [参考实现 ch3](https://github.com/leeehh/rCore-rattle/tree/ch3/os) · `ch3-rattle:os/src/kernel/dispatch.rs` · `ch3-rattle:verification/README.md` |
| 第三章的现场和调度 | `ch3-rattle:verification/platform/` 下的 `trap.rt`、`switch.rt`、`timer.rt` · `verification/specs/` 与 `verification/proofs/` 中的 `Machine.antt`、`Scheduler.antt` · [S2](04-system.md) |
| 第四章 | [地址空间模型](07-ch4-design.md) · `ch4-rattle:os/src/kernel/mm/` · `ch4-rattle:verification/proofs/Isolation.antt` |
| 第五章 | [进程模型与证明](08-ch5-design.md) · `ch5-rattle:os/src/kernel/process.rs` · `ch5-rattle:os/src/kernel/task.rs` · `ch5-rattle:verification/proofs/System.antt` |
| 第六章 | [文件系统模型与证明](09-ch6-design.md) · `ch6-rattle:os/src/kernel/fs/` · `ch6-rattle:easy-fs/src/verified/` · `ch6-rattle:verification/proofs/IoSystem.antt` |
| 第六章的设备与存储 | `ch6-rattle:os/src/kernel/block.rs` · `verification/proofs/` 下的 `Device.antt`、`Storage.antt`、`Directory.antt` 和 `Files.antt` · `verification/block_gdb.py` |
| 第七章 | [通信与信号](10-ch7-design.md) · `ch7-rattle:os/src/kernel/` 下的 `argv.rs`、`fs/pipe.rs`、`record.rs`、`signal.rs` 和 `trap.rs` · `verification/proofs/` 下的 `Pipe.antt`、`Recipients.antt` 和 `Signal.antt` |
| 第八章 | [线程与同步](11-ch8-design.md) · `ch8-rattle:os/src/kernel/` 下的 `task.rs`、`trap.rs`、`timer.rs`、`sync.rs` 和 `deadlock.rs` · `verification/proofs/` 下的 `Switch.antt`、`Threads.antt`、`Sync.antt` 和 `Deadlock.antt` |
| 第八章的组合检查 | `ch8-rattle:verification/properties/` 下的 `thread.rt`、`sync.rt` 和 `deadlock.rt` · 同一页表下的线程现场对照见 `verification/trap_gdb.py` |
| 第九章 | [中断与设备](12-ch9-design.md) · `ch9-rattle:os/src/kernel/` 下的 `trap.rs`、`interrupt.rs`、`block.rs`、`dma.rs`、`input.rs`、`gpu.rs` 和 `net/mod.rs` |
| 第九章系统性质 | `ch9-rattle:verification/proofs/` 下的 `Trap.antt`、`Block.antt`、`Input.antt` 和 `Net.antt`。场景对照见 `verification/qemu.py`。 |
| 用户程序 | [外部测试仓库](https://github.com/LearningOS/rCore-Tutorial-Test) · 第 2 至 8 章在 `rCore/` 执行 `./scripts/setup-user.sh`。第九章使用 `user-ch9/` |
| 运行证据 | [各章复现与实测结果](01-reproduction.md) · [按性质查证据](data/specs.json) · [后续章节记录模板](templates/evidence.md) |

从外层仓库根目录查看本地代码。若尚未创建某个本地分支，查看时可使用带 `origin/` 前缀的远程跟踪引用。

```bash
git -C rCore show main:tools/verification/driver.py
git -C rCore show ch1-rattle:os/src/main.rs
git -C rCore show ch1-rattle:verification/main.rt
git -C rCore show ch1-rattle:verification/proofs/Invariants.antt
git -C rCore show ch2-rattle:os/src/platform/trap/mod.rs
git -C rCore show ch2-rattle:verification/properties/batch.rt
git -C rCore show ch2-rattle:verification/qemu.py
git -C rCore show ch3-rattle:os/src/kernel/dispatch.rs
git -C rCore show ch3-rattle:verification/platform/switch.rt
git -C rCore show ch3-rattle:verification/proofs/Machine.antt
git -C rCore show ch3-rattle:verification/proofs/Scheduler.antt
git -C rCore show ch4-rattle:verification/README.md
git -C rCore show ch4-rattle:verification/proofs/Isolation.antt
git -C rCore show ch5-rattle:verification/README.md
git -C rCore show ch5-rattle:verification/proofs/System.antt
git -C rCore show ch6-rattle:easy-fs/src/verified/inode.rs
git -C rCore show ch6-rattle:verification/specs/Files.antt
git -C rCore show ch6-rattle:verification/proofs/IoSystem.antt
git -C rCore show ch6-rattle:verification/proofs/Device.antt
git -C rCore show ch7-rattle:verification/proofs/Pipe.antt
git -C rCore show ch7-rattle:verification/proofs/Signal.antt
git -C rCore show ch8-rattle:verification/properties/thread.rt
git -C rCore show ch8-rattle:verification/proofs/Threads.antt
git -C rCore show ch8-rattle:verification/proofs/Sync.antt
git -C rCore show ch8-rattle:os/src/kernel/deadlock.rs
git -C rCore show ch8-rattle:verification/proofs/Deadlock.antt
git -C rCore show ch9-rattle:verification/README.md
git -C rCore show ch9-rattle:verification/proofs/Block.antt
git -C rCore show ch9-rattle:verification/properties/walk.rt
```

## Rattle、AnTT 和 Rust

[Rattle 仓库](https://github.com/anthropics/rattle)包含编译器、程序逻辑和 AnTT。下面的本地链接以已初始化的 `rattle/` 子模块为准。

- [AnTT 入门](../rattle/antt/docs/primer.md) · [语法](../rattle/antt/docs/surface-syntax.md) · [标准库](../rattle/antt/lib/README.md) · [检查结论的含义](../rattle/antt/docs/what-accepted-says.md)
- [构建与硬件需求](../rattle/rattle/README.md)
- [项目布局与证明方式](../rattle/rattle/docs/GUIDE.md)
- [方言、条件编译与 edition](../rattle/rattle/tests/dialect/README.md)
- [契约、缺失语言特性及原子语义](../rattle/rattle/docs/REFERENCE.md)
- [手写指针证明](../rattle/rattle/docs/BY_HAND.md)
- [程序逻辑与平台假设](../rattle/rattle/logic/README.md)
- [MIR 的指针和未建模行为](../rattle/rattle/logic/semantics/README.md)
- [CLI 参数与证明阶段](../rattle/rattle/compiler/cli/src/arguments.rt)
- [先检查再决定导出 MIR 或机器码](../rattle/rattle/compiler/cli/rattle/src/proofs.rt)
- [MIR 文件限制](../rattle/rattle/compiler/cli/rattle/src/proved.rt)
- [整程序 verdict 的平台](../rattle/rattle/compiler/proving/prover/src/verdict.rt)
- [已知信任边界](../rattle/rattle/docs/THREAT_MODEL.md)
- [裸内存分配器示例](../rattle/rattle/library/arena/README.md)
- [Rust 未定义行为](https://doc.rust-lang.org/reference/behavior-considered-undefined.html) · [指针加法](https://doc.rust-lang.org/core/primitive.pointer.html#method.add) · [原子内存序](https://doc.rust-lang.org/core/sync/atomic/enum.Ordering.html) · [Cargo profile](https://doc.rust-lang.org/cargo/reference/profiles.html)

## 历史课程源码

下列链接指向 [LearningOS 原版课程仓库](https://github.com/LearningOS/rCore-Tutorial-Code-2026A)和[教程](https://learningos.cn/rCore-Tutorial-Guide/)，供对照最早的实现与规格来源。当前构建和回归直接使用 `rCore` 子模块中的章节分支。第 9 章可从 [ch9](https://github.com/leeehh/rCore-rattle/tree/ch9) 查看设备、网络与 `user-ch9/`。

[原始调研记录](data/upstream.lock.json)与[最初交接包的文件清单](data/SHA256SUMS.original)仅作历史存档。它们描述早期材料，不参与当前构建、测试或校验。

<details>
<summary>展开第 1 至 9 章的课程资料与逐文件链接</summary>

### ch1　裸机启动

[原版源码](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/tree/476dce52b6850fa4439b42f179a5ef5e6c2549aa) · [Guide](https://learningos.cn/rCore-Tutorial-Guide/chapter1/index.html) · [Makefile](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/476dce52b6850fa4439b42f179a5ef5e6c2549aa/os/Makefile) · [Cargo](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/476dce52b6850fa4439b42f179a5ef5e6c2549aa/os/Cargo.toml) · [Rust 版本](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/476dce52b6850fa4439b42f179a5ef5e6c2549aa/rust-toolchain.toml) · [目标与链接](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/476dce52b6850fa4439b42f179a5ef5e6c2549aa/os/.cargo/config.toml)

[`boards/qemu.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/476dce52b6850fa4439b42f179a5ef5e6c2549aa/os/src/boards/qemu.rs) · [`console.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/476dce52b6850fa4439b42f179a5ef5e6c2549aa/os/src/console.rs) · [`entry.asm`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/476dce52b6850fa4439b42f179a5ef5e6c2549aa/os/src/entry.asm) · [`linker.ld`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/476dce52b6850fa4439b42f179a5ef5e6c2549aa/os/src/linker.ld) · [`logging.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/476dce52b6850fa4439b42f179a5ef5e6c2549aa/os/src/logging.rs) · [`main.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/476dce52b6850fa4439b42f179a5ef5e6c2549aa/os/src/main.rs) · [`sbi.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/476dce52b6850fa4439b42f179a5ef5e6c2549aa/os/src/sbi.rs)

### ch2　批处理

[原版源码](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/tree/d3beecc25e6b860ddcad15b90d1c7b46eff60ed6) · [Guide](https://learningos.cn/rCore-Tutorial-Guide/chapter2/index.html) · [Makefile](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/d3beecc25e6b860ddcad15b90d1c7b46eff60ed6/os/Makefile) · [Cargo](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/d3beecc25e6b860ddcad15b90d1c7b46eff60ed6/os/Cargo.toml) · [Rust 版本](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/d3beecc25e6b860ddcad15b90d1c7b46eff60ed6/rust-toolchain.toml) · [目标与链接](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/d3beecc25e6b860ddcad15b90d1c7b46eff60ed6/os/.cargo/config.toml)

[`os/build.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/d3beecc25e6b860ddcad15b90d1c7b46eff60ed6/os/build.rs) · [`batch.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/d3beecc25e6b860ddcad15b90d1c7b46eff60ed6/os/src/batch.rs) · [`main.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/d3beecc25e6b860ddcad15b90d1c7b46eff60ed6/os/src/main.rs) · [`syscall/fs.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/d3beecc25e6b860ddcad15b90d1c7b46eff60ed6/os/src/syscall/fs.rs) · [`syscall/mod.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/d3beecc25e6b860ddcad15b90d1c7b46eff60ed6/os/src/syscall/mod.rs) · [`syscall/process.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/d3beecc25e6b860ddcad15b90d1c7b46eff60ed6/os/src/syscall/process.rs) · [`trap/context.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/d3beecc25e6b860ddcad15b90d1c7b46eff60ed6/os/src/trap/context.rs) · [`trap/mod.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/d3beecc25e6b860ddcad15b90d1c7b46eff60ed6/os/src/trap/mod.rs)

### ch3　多任务

[原版源码](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/tree/ff7c51b96973ff36cb5c34a8008e3a2c88137f50) · [Guide](https://learningos.cn/rCore-Tutorial-Guide/chapter3/index.html) · [Makefile](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/ff7c51b96973ff36cb5c34a8008e3a2c88137f50/os/Makefile) · [Cargo](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/ff7c51b96973ff36cb5c34a8008e3a2c88137f50/os/Cargo.toml) · [Rust 版本](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/ff7c51b96973ff36cb5c34a8008e3a2c88137f50/rust-toolchain.toml) · [目标与链接](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/ff7c51b96973ff36cb5c34a8008e3a2c88137f50/os/.cargo/config.toml)

[`os/build.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/ff7c51b96973ff36cb5c34a8008e3a2c88137f50/os/build.rs) · [`config.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/ff7c51b96973ff36cb5c34a8008e3a2c88137f50/os/src/config.rs) · [`entry.asm`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/ff7c51b96973ff36cb5c34a8008e3a2c88137f50/os/src/entry.asm) · [`lang_items.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/ff7c51b96973ff36cb5c34a8008e3a2c88137f50/os/src/lang_items.rs) · [`loader.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/ff7c51b96973ff36cb5c34a8008e3a2c88137f50/os/src/loader.rs) · [`main.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/ff7c51b96973ff36cb5c34a8008e3a2c88137f50/os/src/main.rs) · [`syscall/mod.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/ff7c51b96973ff36cb5c34a8008e3a2c88137f50/os/src/syscall/mod.rs) · [`syscall/process.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/ff7c51b96973ff36cb5c34a8008e3a2c88137f50/os/src/syscall/process.rs) · [`task/mod.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/ff7c51b96973ff36cb5c34a8008e3a2c88137f50/os/src/task/mod.rs) · [`task/task.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/ff7c51b96973ff36cb5c34a8008e3a2c88137f50/os/src/task/task.rs) · [`timer.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/ff7c51b96973ff36cb5c34a8008e3a2c88137f50/os/src/timer.rs) · [`trap/mod.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/ff7c51b96973ff36cb5c34a8008e3a2c88137f50/os/src/trap/mod.rs)

### ch4　地址空间

[原版源码](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/tree/a76f106153b95fd7c0ad85f1e6b9f2da0472b104) · [Guide](https://learningos.cn/rCore-Tutorial-Guide/chapter4/index.html) · [Makefile](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a76f106153b95fd7c0ad85f1e6b9f2da0472b104/os/Makefile) · [Cargo](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a76f106153b95fd7c0ad85f1e6b9f2da0472b104/os/Cargo.toml) · [Rust 版本](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a76f106153b95fd7c0ad85f1e6b9f2da0472b104/rust-toolchain.toml) · [目标与链接](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a76f106153b95fd7c0ad85f1e6b9f2da0472b104/os/.cargo/config.toml)

[`os/build.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a76f106153b95fd7c0ad85f1e6b9f2da0472b104/os/build.rs) · [`config.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a76f106153b95fd7c0ad85f1e6b9f2da0472b104/os/src/config.rs) · [`main.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a76f106153b95fd7c0ad85f1e6b9f2da0472b104/os/src/main.rs) · [`mm/address.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a76f106153b95fd7c0ad85f1e6b9f2da0472b104/os/src/mm/address.rs) · [`mm/frame_allocator.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a76f106153b95fd7c0ad85f1e6b9f2da0472b104/os/src/mm/frame_allocator.rs) · [`mm/memory_set.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a76f106153b95fd7c0ad85f1e6b9f2da0472b104/os/src/mm/memory_set.rs) · [`mm/page_table.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a76f106153b95fd7c0ad85f1e6b9f2da0472b104/os/src/mm/page_table.rs) · [`syscall/mod.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a76f106153b95fd7c0ad85f1e6b9f2da0472b104/os/src/syscall/mod.rs) · [`syscall/process.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a76f106153b95fd7c0ad85f1e6b9f2da0472b104/os/src/syscall/process.rs) · [`task/mod.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a76f106153b95fd7c0ad85f1e6b9f2da0472b104/os/src/task/mod.rs) · [`task/task.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a76f106153b95fd7c0ad85f1e6b9f2da0472b104/os/src/task/task.rs) · [`trap/mod.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a76f106153b95fd7c0ad85f1e6b9f2da0472b104/os/src/trap/mod.rs)

### ch5　进程

[原版源码](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/tree/a6cba0264286daffb91e07d4bb7af5a6dfba1ac3) · [Guide](https://learningos.cn/rCore-Tutorial-Guide/chapter5/index.html) · [Makefile](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a6cba0264286daffb91e07d4bb7af5a6dfba1ac3/os/Makefile) · [Cargo](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a6cba0264286daffb91e07d4bb7af5a6dfba1ac3/os/Cargo.toml) · [Rust 版本](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a6cba0264286daffb91e07d4bb7af5a6dfba1ac3/rust-toolchain.toml) · [目标与链接](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a6cba0264286daffb91e07d4bb7af5a6dfba1ac3/os/.cargo/config.toml)

[`os/build.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a6cba0264286daffb91e07d4bb7af5a6dfba1ac3/os/build.rs) · [`config.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a6cba0264286daffb91e07d4bb7af5a6dfba1ac3/os/src/config.rs) · [`main.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a6cba0264286daffb91e07d4bb7af5a6dfba1ac3/os/src/main.rs) · [`mm/memory_set.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a6cba0264286daffb91e07d4bb7af5a6dfba1ac3/os/src/mm/memory_set.rs) · [`syscall/fs.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a6cba0264286daffb91e07d4bb7af5a6dfba1ac3/os/src/syscall/fs.rs) · [`syscall/mod.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a6cba0264286daffb91e07d4bb7af5a6dfba1ac3/os/src/syscall/mod.rs) · [`syscall/process.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a6cba0264286daffb91e07d4bb7af5a6dfba1ac3/os/src/syscall/process.rs) · [`task/manager.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a6cba0264286daffb91e07d4bb7af5a6dfba1ac3/os/src/task/manager.rs) · [`task/mod.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a6cba0264286daffb91e07d4bb7af5a6dfba1ac3/os/src/task/mod.rs) · [`task/processor.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a6cba0264286daffb91e07d4bb7af5a6dfba1ac3/os/src/task/processor.rs) · [`task/task.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/a6cba0264286daffb91e07d4bb7af5a6dfba1ac3/os/src/task/task.rs)

### ch6　文件系统

[原版源码](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/tree/02b58b76918d1da3dbda9edec411e8bda48d282d) · [Guide](https://learningos.cn/rCore-Tutorial-Guide/chapter6/index.html) · [Makefile](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/02b58b76918d1da3dbda9edec411e8bda48d282d/os/Makefile) · [Cargo](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/02b58b76918d1da3dbda9edec411e8bda48d282d/os/Cargo.toml) · [Rust 版本](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/02b58b76918d1da3dbda9edec411e8bda48d282d/rust-toolchain.toml) · [目标与链接](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/02b58b76918d1da3dbda9edec411e8bda48d282d/os/.cargo/config.toml)

[`easy-fs/src/bitmap.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/02b58b76918d1da3dbda9edec411e8bda48d282d/easy-fs/src/bitmap.rs) · [`easy-fs/src/block_cache.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/02b58b76918d1da3dbda9edec411e8bda48d282d/easy-fs/src/block_cache.rs) · [`easy-fs/src/efs.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/02b58b76918d1da3dbda9edec411e8bda48d282d/easy-fs/src/efs.rs) · [`easy-fs/src/layout.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/02b58b76918d1da3dbda9edec411e8bda48d282d/easy-fs/src/layout.rs) · [`easy-fs/src/vfs.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/02b58b76918d1da3dbda9edec411e8bda48d282d/easy-fs/src/vfs.rs) · [`fs/inode.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/02b58b76918d1da3dbda9edec411e8bda48d282d/os/src/fs/inode.rs) · [`main.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/02b58b76918d1da3dbda9edec411e8bda48d282d/os/src/main.rs) · [`syscall/fs.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/02b58b76918d1da3dbda9edec411e8bda48d282d/os/src/syscall/fs.rs) · [`syscall/mod.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/02b58b76918d1da3dbda9edec411e8bda48d282d/os/src/syscall/mod.rs) · [`syscall/process.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/02b58b76918d1da3dbda9edec411e8bda48d282d/os/src/syscall/process.rs) · [`task/manager.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/02b58b76918d1da3dbda9edec411e8bda48d282d/os/src/task/manager.rs) · [`task/mod.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/02b58b76918d1da3dbda9edec411e8bda48d282d/os/src/task/mod.rs) · [`task/task.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/02b58b76918d1da3dbda9edec411e8bda48d282d/os/src/task/task.rs)

### ch7　进程间通信

[原版源码](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/tree/438c78ca687e52efb4ad585ceda4520ba64cddab) · [Guide](https://learningos.cn/rCore-Tutorial-Guide/chapter7/index.html) · [Makefile](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/438c78ca687e52efb4ad585ceda4520ba64cddab/os/Makefile) · [Cargo](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/438c78ca687e52efb4ad585ceda4520ba64cddab/os/Cargo.toml) · [Rust 版本](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/438c78ca687e52efb4ad585ceda4520ba64cddab/rust-toolchain.toml) · [目标与链接](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/438c78ca687e52efb4ad585ceda4520ba64cddab/os/.cargo/config.toml)

[`fs/pipe.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/438c78ca687e52efb4ad585ceda4520ba64cddab/os/src/fs/pipe.rs) · [`syscall/fs.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/438c78ca687e52efb4ad585ceda4520ba64cddab/os/src/syscall/fs.rs) · [`syscall/mod.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/438c78ca687e52efb4ad585ceda4520ba64cddab/os/src/syscall/mod.rs) · [`syscall/process.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/438c78ca687e52efb4ad585ceda4520ba64cddab/os/src/syscall/process.rs) · [`task/manager.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/438c78ca687e52efb4ad585ceda4520ba64cddab/os/src/task/manager.rs) · [`task/mod.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/438c78ca687e52efb4ad585ceda4520ba64cddab/os/src/task/mod.rs) · [`trap/mod.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/438c78ca687e52efb4ad585ceda4520ba64cddab/os/src/trap/mod.rs)

### ch8　线程与并发

[原版源码](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/tree/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530) · [Guide](https://learningos.cn/rCore-Tutorial-Guide/chapter8/index.html) · [Makefile](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/Makefile) · [Cargo](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/Cargo.toml) · [Rust 版本](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/rust-toolchain.toml) · [目标与链接](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/.cargo/config.toml)

[`boards/qemu.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/src/boards/qemu.rs) · [`fs/pipe.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/src/fs/pipe.rs) · [`main.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/src/main.rs) · [`sync/condvar.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/src/sync/condvar.rs) · [`sync/deadlock.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/src/sync/deadlock.rs) · [`sync/mod.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/src/sync/mod.rs) · [`sync/mutex.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/src/sync/mutex.rs) · [`sync/semaphore.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/src/sync/semaphore.rs) · [`syscall/fs.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/src/syscall/fs.rs) · [`syscall/mod.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/src/syscall/mod.rs) · [`syscall/process.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/src/syscall/process.rs) · [`syscall/sync.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/src/syscall/sync.rs) · [`syscall/thread.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/src/syscall/thread.rs) · [`task/manager.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/src/task/manager.rs) · [`task/mod.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/src/task/mod.rs) · [`task/process.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/src/task/process.rs) · [`timer.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/src/timer.rs) · [`trap/mod.rs`](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/blob/f2ec273a9dbc82b21f2c65b4c0a61d3e93e48530/os/src/trap/mod.rs)

### ch9　中断与设备

[原版源码](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/tree/1e2b177c96fc48b900df8234dfba22c066b78fbb) · [Trap](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/tree/1e2b177c96fc48b900df8234dfba22c066b78fbb/os/src/trap) · [驱动](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/tree/1e2b177c96fc48b900df8234dfba22c066b78fbb/os/src/drivers) · [网络](https://github.com/LearningOS/rCore-Tutorial-Code-2026A/tree/1e2b177c96fc48b900df8234dfba22c066b78fbb/os/src/net) · [本地参考修正及验证](12-ch9-design.md)

</details>
