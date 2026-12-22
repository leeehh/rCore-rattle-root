# 09　第六章文件系统与块设备

[交接说明](handoff.md) · [C6.1 至 C6.5](03-specs.md) · [系统性质 S5](04-system.md) · [第五章](08-ch5-design.md)

`rCore` 的 `ch6-rattle` 分支在 RV64 与 Rattle 两条路径共用内核、HAL 和 easy-fs 算法。源码路径相对 `rCore/`，`specs/` 和 `proofs/` 均位于 `verification/` 中。运行命令和实测结果见[构建与复现](01-reproduction.md)。

## 1　从启动到文件系统调用

`os/Makefile` 默认使用 `CHAPTER=6 TEST=6 BASE=1`，一次构建只编译一次用户程序。`make run` 会重新打包磁盘，连续测试文件状态要在同一次 QEMU 会话中执行。

```text
宿主机  user/ 构建 ELF → easy-fs-fuse → fs.img
                                          │
RV64    rust_main → kernel::boot::run      │
          ├─ 清 BSS、问候、日志、内存和 remap_test
          ├─ 安装 Trap 向量、启动时钟
          ├─ mount → fs::list_apps        │
          │    └─ ROOT → EasyFileSystem::open → VirtIO
          ├─ create_init → image("ch6b_initproc") → ELF → PID 0
          └─ 同步页表 → start → idle → initproc → fork → exec

ECALL → trap::arguments → syscall::operation
          └─ read/write → FD 表 → 打开对象 → inode → 逻辑文件块
                                               → 块缓存 → 物理扇区
```

`initproc`、`exec` 和 `spawn` 按文件名取得 ELF 快照。`MemorySet::visit_elf` 在建映射前检查 ELF64 小端 RV64 头、程序表边界、可装载段和入口。exec 成功时更换用户根、重置堆并保留 FD 表。PID 0 退出仍沿用原有 panic 路径。

`verification/main.rt` 从 `Model::at_boot` 进入同一份 `boot::run`。模型的 `mount` 调用共享设备读路径观察超级块的一个字节，并检查镜像分区。验证入口走到首次用户态恢复。后续系统调用和设备请求由函数契约、`verification/properties/` 的组合调用和 AnTT 迁移关系验证。

## 2　硬件模型

`os/src/platform/drivers/block.rs` 使用 QEMU virt 的 legacy VirtIO MMIO 设备，基址 `0x10001000`。队列 0 有 16 个槽，同时只有一条请求在途。驱动设置抑制中断标志，通知设备后轮询 used ring。时间片仍由时钟中断驱动。

| 内核常驻区 | 内容 | 约束 |
| --- | --- | --- |
| 第 0 页 | 描述符和 available ring | CPU 发布后在完成之前不复用 |
| 第 1 页 | used ring | 检查设备返回的索引和链头 |
| 第 2 页 | 偏移 0 的 16 字节请求头、偏移 16 的状态字节、偏移 512 的 512 字节数据 | 三段互不重叠，一次只传一个扇区 |

三页位于按页对齐的 BSS 中，连续且常驻。内核页表对这三页和 MMIO 使用 supervisor R/W 恒等映射。驱动先将写入数据复制到中转页，读取时在完成后才复制给调用方。读、写两种描述符链的 flags 分别为 `1,3,2` 和 `1,1,2`。

`os/src/kernel/block.rs` 检查地址布局、权限、链方向、长度、扇区范围和 16 位环索引回绕。`Queue` 的契约约束 `Idle → Submitted → Completed → Idle`。完成条件为 used 索引恰好前进一位、链头为零、设备状态为零。`proofs/Device.antt` 给出整盘逐字节模型，证明单个扇区的效果与任意请求前缀的设备写入范围。初态保留 MMIO 和 DMA 页、页表满足帧归属时，S3 排除设备写入用户可访问帧。`make check-block` 在 GDB 中核对一次真实读和写。

## 3　哪些源码提取成 .rt

`verification/run.py` 在临时目录组织三个源码根。`make mir` 输出位于 `os/target/verification/preview/src/`，`make verify` 输出位于 `os/target/verification/verified/src/`。两种构建均从 40 个 Rust 文件生成对应模块，其中 `kernel` 24 个、`hal` 9 个、`verified` 7 个，计入各层 `mod.rs`。转换时 `verified/mod.rs` 成为 `src/verified.rt`，其余 6 个文件位于 `src/verified/`。手写平台模型和性质随构建加入。

| Rust 源码目录 | 转换并参与验证的内容 |
| --- | --- |
| `os/src/kernel/` | 启动、Trap、进程、Sv39 和块设备逻辑。`fs/fd.rs` 管理 FD，`open.rs` 处理路径和标志，`inode.rs` 处理权限、偏移和传输，`stat.rs` 编码写回，`stdio.rs` 控制标准流。 |
| `os/src/hal/` | `fs.rs`、`block.rs`、`walk.rs` 给出 FD、队列、页表和内存的端口契约。 |
| `easy-fs/src/verified/` | `bitmap.rs`、`layout.rs`、`inode.rs`、`cache.rs`、`directory.rs`、`vfs.rs` 分别负责位图、布局、块遍历与传输、缓存、目录扫描和目录操作顺序。 |

`easy-fs/src/` 外层实现把磁盘块、锁、缓存和 inode 接到共享算法，宿主打包器和 RV64 内核都调用它。`os/src/platform/` 持有 `Arc`、真实页表和物理地址。两者的具体表示与 `easy-fs-fuse` 属于验证边界。`verification/platform/fs/` 和 `verification/platform/block/` 提供满足同一契约的模型。

### C6.1 至 C6.3

默认超级块为 `998244353, 32768, 1, 1024, 8, 31734`。镜像 16 MiB，每块 512 字节。

| 区域 | 闭区间块号 | 含义 |
| --- | --- | --- |
| 超级块 | 0 | 魔数及各区域块数 |
| inode 位图 | 1 | 4096 个 inode 编号，0 留给根目录 |
| inode 区 | 2 至 1025 | 每个 inode 128 字节，每块 4 个 |
| 数据位图 | 1026 至 1033 | 32768 个位置，只有前 31734 个有效 |
| 数据区 | 1034 至 32767 | 文件内容、目录内容及索引块 |

数据位图尾部 1034 位没有物理块。搜索只在有效位数内选首个空位，耗尽时返回界限。`proofs/Storage.antt` 证明合法分配和释放保持块归属。已引用的块均在界内且占用，两个文件或同一文件的不同位置不能拥有同一个块。缓存选择优先命中，再按队列顺序选可淘汰槽。装入、写回和干净淘汰保留逻辑字节。

每个 inode 有 27 个直接块、128 个一级间接数据块、128 × 128 个二级间接数据块。上限为 16539 个数据块，即 8467968 字节。数据块和索引块按扩容顺序统一编号。`inode::visit` 扩容时只访问新增后缀，清空时遍历全部位置，区间内每个位置恰好访问一次。`clear_size` 收集完所有块号才归还。第 284 个数据块需要第二个二级叶索引块，此时共占 288 块。

根目录每条记录 32 字节，inode 编号零表示空槽。`directory::scan` 查找首个匹配项或可复用空槽。`proofs/Directory.antt` 在有限无重复的名字集合上证明 `nlink` 等于有效目录项数。删除非末链接保留其他别名。最后一次删除先递增挂载期间的 inode 代次，再清空数据、归还编号。旧 FD 的 `read/write/fstat` 返回 -1，仍可 `close`。这修正了原 `ch6` 中旧 FD 可以访问新文件的问题，保持末链接删除时立即回收的时机，无须改变磁盘格式。

## 4　C6.4、C6.5 和 S5

```text
(存活进程, fd) ──→ 打开对象 ──→ (inode 编号, 代次) ──→ 文件字节、索引块
                    │                   ↑
                 权限、偏移          目录项名称
                                        │
                                 有效名称数 = nlink
```

- 19 项系统调用中，新增 `unlinkat(35)`、`linkat(37)`、`open(56)`、`close(57)` 和 `fstat(80)`。`trap::arguments` 从保存现场取出 a0 至 a3，`linkat` 的两个路径来自 a1 和 a3。
- 根目录名为 1 至 27 个 UTF-8 字节，用户串需以 NUL 终止，排除斜杠、`.`、`..`。按用户 ABI 的 u32 标志处理。0 为只读，含 WRONLY 时只写，其他合法非零组合可读写。未知标志被拒绝。CREATE 命中已有文件也截断内容，其他打开对象保留原偏移。
- `read` 要求用户缓冲区 U/W，`write` 要求 U/R。先检查整个请求区间，再按页传输。权限失败时没有部分写回或偏移推进。EOF 短读按实际字节数前进。`fstat` 写回 80 字节小端记录，含 56 字节零填充。
- 独立 `open` 获得新对象。`fork` 复制 FD 表、共享打开对象。`exec` 保留表。`spawn` 新建标准流。退出时清表，回收 PID 后重新建立的进程无法继承旧表。

`proofs/IoSystem.antt` 的 `Run` 将文件事件与第五章 `System.Event` 交错组合。`projections` 从同一条有限轨迹导出进程、调度、地址空间的 `Trace`、目录的 `Steps` 和 FD 表不变量。`accessible_byte` 将按页预检落实到任意字节。`io_byte` 对一次满足授权条件的成功传输给出当前 PID 及镜像的唯一性、用户帧归属、设备写入隔离、目标字节和共享偏移的变化。

`never_rebind` 证明末链接删除后，即使其间发生 fork、exec、重新打开和编号复用，旧打开对象也无法再次通过存活检查。`data_sector` 使用块分配轨迹和适配器提供的位置映射，证明传输字节落到合法数据槽，且相应扇区只属于该 inode 的该位置。

## 5　边界与回归

形式证明以合法初态、单 hart 串行调用、稳定页表、有效磁盘布局、内存和磁盘空间充足、设备按契约响应为条件。位图耗尽有验证，分配器上层仍有资源不足时的 panic。没有证明汇编和 RV64 适配器的每一步都符合模型，也没有覆盖并发写入、设备永久挂起、掉电一致性或崩溃恢复。

`make check` 比较同一新镜像的独立副本。基础组的 `ch4b_sbrk` 和扩展组的 `ch4b_sbrk`、`ch4_mmap1`、`ch4_mmap2` 预期为 -2，其余子测例均为 0。额外探针只装入用户仓库的临时副本，覆盖旧 FD、跨进程偏移、跨页传输、截断的 ELF、284 块模式读回与删除。删除后比较两张位图，检查本次执行是否遗留已分配的块。
