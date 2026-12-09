# macOS 移植说明

结论：**可以移植，而且代价很小**。协议解析、PCAP 生成、主循环全部与平台无关；
Linux 耦合只有「头文件路径、udev 权限规则、GNU install 的 `-D`」这几处构建/安装层面的东西。
没有 ioctl、没有 usbfs/sysfs、没有内核模块，所有 USB I/O 都走 libusb-1.0 同步 API，
macOS 上由 libusb 的 IOKit 后端（IOUSBHost）实现，语义一致。

---

## 1. 依赖扫描

| 用到的东西 | 平台性 |
|---|---|
| `libusb_init / get_device_list / open / claim_interface / bulk_transfer` | 跨平台（Linux usbfs / macOS IOKit） |
| `getopt`、`sigaction`、`clock_gettime` | POSIX，macOS 10.12+ 都有 |
| `#pragma pack(push,1)`、`__attribute__` 未使用 | clang 支持 |
| udev 规则 `99-wch-ble-analyzer.rules` | 仅影响「非 root 也能开设备」的权限，macOS 无对应物，也不需要 |

`_POSIX_C_SOURCE 200112L` 在 macOS 上要保留：`-std=c11` 会定义 `__STRICT_ANSI__`，
Apple 的 `<time.h>` 靠 `__DARWIN_C_LEVEL >= _POSIX_C_SOURCE` 才暴露 `clock_gettime`，
把这个宏删掉反而会编译失败。

## 2. 改动清单

| # | 问题 | macOS 上的表现 | 修法 |
|---|---|---|---|
| 1 | `#include <libusb-1.0/libusb.h>` | Homebrew 的 pkg-config 给的是 `-I.../include/libusb-1.0`，再拼一层 `libusb-1.0/` 就找不到头文件，clang 直接报错 | 优先 `<libusb.h>`（`__has_include` 判断），否则回退到旧路径 |
| 2 | `libusb_set_auto_detach_kernel_driver()` | darwin 没有「内核驱动」概念，返回 `LIBUSB_ERROR_NOT_SUPPORTED`；原代码忽略返回值所以不会崩，但语义不对 | 用 `#ifdef __linux__` 包起来 |
| 3 | `install -Dm755` | `-D` 是 GNU coreutils 扩展，BSD install 不认，报 `No such file or directory` | 拆成 `install -d` + `install -m`（GNU/BSD 通用） |
| 4 | 写死装 `/etc/udev/rules.d` | macOS 无 udev，装不上也没用 | Makefile 按 `uname -s` 分支，Darwin 只装二进制 |
| 5 | pkg-config 缺失时无回退 | 只装了 libusb 没装 pkg-config 时链接参数为空 | 回退到 `brew --prefix libusb` 的 include/lib |
| 6 | 源码是 CRLF | 不是 macOS 独有，但 Unix 上 make 的 recipe 结尾会带 `\r`，表现为 `/bin/sh: ...\r: command not found` | 全部转 LF |

**不需要**做的事：不要 root、不要 kext、不要禁用 SIP、不要 entitlement（除非做沙盒 App Store 版本）、
不需要为 IOKit 重写读写层。

## 3. 验证步骤（请自己执行）

```bash
make
./build/wch_capture -v          # 不带 -w 也能跑，-v 会把包打到 stdout
```

期望输出：

```
Found 3 MCU device(s).
Opened bus=... addr=...
[wch bus=... addr=...] AA84 response[0]=0x33 (firmware present, state=3)
  MCU 0 (...): BLE ch37
Capturing… press Ctrl+C to stop.
```

设备识别可以用系统工具交叉确认：

```bash
system_profiler SPUSBDataType | grep -B2 -A8 '1a86'
```

应该看到 3 个 `Product ID: 0x8009` 挂在 `0x8091` 的 CH334 hub 下面。
如果 `Found 0`，先确认线是数据线、hub 已供电，再确认没有别的进程占着接口。
没插设备时报 `Found 0` 是正常的；此时 macOS 版本打印的是「检查线缆/供电/占用」，
不会像 Linux 那样提示 udev——macOS 上根本没有 udev。

## 4. macOS 上仍然存在的差异 / 风险

1. **枚举顺序不保证**。`wch_capture.c` 用发现顺序 `i` 给三颗 MCU 分配 37/38/39。
   macOS 的端口枚举顺序可能和 Linux 不同，日志里的「MCU 0/1/2」可能与物理顺序对不上；
   三个信道仍然都被覆盖，抓包内容不受影响。要固定映射，得用 USB 端口路径（topology）而不是序号。
2. **长度恰好是 64 整数倍的帧会等到超时**。bulk IN 传输只有收到短包（<64B）才提前完成，
   这是 libusb/两个平台的共同行为，不是移植引入的。
3. **没有热插拔**。拔线后 `libusb_bulk_transfer` 返回 `LIBUSB_ERROR_NO_DEVICE`，
   主循环不会退出（会空转），需要 Ctrl+C 后重跑。
4. **睡眠/唤醒**。合盖休眠后 IOKit 句柄失效，唤醒后要重新插拔并重开。
5. **时间戳**仍是 `CLOCK_REALTIME`，跨 MCU 可比；与 Linux 行为一致。
6. **pcap 字节序**按主机写，Apple Silicon 也是小端，Wireshark 正常打开。

## 5. 后续可选

- 通用二进制：`CFLAGS="-arch arm64 -arch x86_64" make`（libusb 也要是 universal，或用 `lipo` 合并）。
- 分发给别人：需要 `codesign` + notarize，否则对方要 `xattr -d com.apple.quarantine`。
- 做 GUI（菜单栏抓包工具）：沙盒下需要在 entitlements 里声明 USB 设备访问；
  非沙盒则沿用当前逻辑即可。
