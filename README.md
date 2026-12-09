# WCH BLE Analyzer Pro — macOS Port

macOS port of the reverse-engineered **Linux** libusb-1.0 driver for the
**WCH BLE Analyzer Pro** — a $30 USB BLE 5.1 sniffer built around three CH582F
RISC-V MCUs and a CH334 hub.  Each MCU gets its own advertising channel
(37 / 38 / 39), so you capture the entire BLE advertising spectrum
simultaneously.  Output is a standard pcap that Wireshark opens without plugins.

> Upstream: [xecaz/BLE-Analyzer-pro-linux-capture](https://github.com/xecaz/BLE-Analyzer-pro-linux-capture)
> — WinChipHead forgot to ship a Linux driver; someone reverse-engineered one
> because they forgot to ask permission.  This repository takes that driver and
> makes it build and run on macOS, without changing the protocol handling.

The port is **build-level only** — no USB stack rewrite, no kext, no root.
The Linux path keeps working unchanged from the same sources.  What changed and
why is documented in [`PORTING.md`](PORTING.md); the reverse-engineering notes
from upstream are in [`RE_PROCESS.md`](RE_PROCESS.md).

---

## What this port changes

| Area | Upstream (Linux) | Here |
|---|---|---|
| libusb header | `<libusb-1.0/libusb.h>` | `<libusb.h>` via `__has_include`, old path as fallback |
| kernel driver detach | `libusb_set_auto_detach_kernel_driver()` | wrapped in `#ifdef __linux__` (no such concept on macOS) |
| build output | `./wch_capture` in the source dir | `build/wch_capture` |
| `make install` | GNU `install -Dm755` + udev rule | `install -d` + `install -m`; udev rule on Linux only |
| device-not-found hint | "check udev rules" | on macOS: cable / hub power / device busy |
| line endings | CRLF | LF |

Everything else — command protocol, frame decoding, PDU reconstruction, PCAP
writer, CLI options — is untouched.

---

## Hardware

```
┌─────────────────────────────────────┐
│         WCH BLE Analyzer Pro        │
│                                     │
│  [CH582F ch37]  VID 0x1A86          │
│  [CH582F ch38]  PID 0x8009  × 3     │
│  [CH582F ch39]                      │
│  [CH334 hub  ]  PID 0x8091          │
└─────────────────────────────────────┘
```

The device shows up as three independent USB devices through the hub.  The
Windows app knows this.  Now macOS and Linux do too.

---

## Requirements

Linux (Debian/Ubuntu):

```bash
sudo apt install libusb-1.0-0-dev   # that's it
```

macOS (Homebrew, Intel or Apple Silicon):

```bash
brew install libusb pkg-config      # needs macOS 10.12+ (clock_gettime)
```

---

## Build & install

```bash
make                       # same command on Linux and macOS → build/wch_capture
sudo make install          # Linux: binary + udev rule; macOS: binary only
sudo udevadm control --reload-rules && sudo udevadm trigger   # Linux only
```

On macOS no root privileges and no udev equivalent are needed: the CH582F
interfaces are vendor-specific and unclaimed, so IOUSBFamily exposes them to
user space directly.  Run the tool as your normal user.

If you copy a prebuilt binary to another Mac, drop the quarantine attribute
(`xattr -d com.apple.quarantine wch_capture`) or sign it, otherwise Gatekeeper
refuses to execute it.

---

## Usage

macOS — no `sudo`:

```bash
./build/wch_capture -v -w capture.pcap
```

Linux — `sudo` only until the udev rule is installed:

```bash
sudo ./build/wch_capture -v -w capture.pcap
```

```bash
# Open in Wireshark
wireshark capture.pcap

# Pin all MCUs to channel 37 (why though)
./build/wch_capture -w capture.pcap -c 37

# 2M PHY
./build/wch_capture -w capture.pcap -p 2
```

```
Options:
  -v            Print packets to stdout
  -w FILE.pcap  Write PCAP (DLT 256, BLE LL + phdr)
  -p PHY        PHY: 1=1M (default), 2=2M, 3=CodedS8, 4=CodedS2
  -i ADDR       Initiator MAC filter  (AA:BB:CC:DD:EE:FF)
  -a ADDR       Advertiser MAC filter (AA:BB:CC:DD:EE:FF)
  -k KEY        LTK, 32 hex chars
  -K PASSKEY    BLE passkey (6-digit decimal)
  -2            Custom 2.4G mode
  -c CHAN       Channel: BLE adv 37/38/39 or 0=all (auto per MCU); 2.4G 0-39
  -h            Show this help
```

---

## How it works

The CH582F speaks a simple vendor protocol over USB bulk transfers:

```
Host  →  AA 84 ...          identify / check firmware
Device → 33 32              firmware present, let's go
Host  →  AA 81 ... ch ...   BLE monitor config (PHY + channel)
Host  →  AA A1              start scan
Device → 55 10 ...          BLE packets, forever
```

Packets arrive as `[0x55][0x10][len16][payload]` frames.  The driver decodes them,
reconstructs the BLE LL PDU, and writes a `LINKTYPE_BLUETOOTH_LE_LL_WITH_PHDR` pcap
record.  Wireshark takes it from there.

**CRC note:** The CH582F hardware validates and strips CRC bytes before USB delivery —
the actual on-air CRC is never available to the host.  Rather than faking a computed
CRC-24 that could be mistaken for a real capture, we write `00 00 00` and set the
`CHECKSUM_INSPECTED | CHECKSUM_VALID` PHDR flags so Wireshark still decodes everything
correctly.

---

## Status

**Working.** All three MCUs capture simultaneously on ch37/38/39.
Wireshark decodes ADV_IND, ADV_NONCONN_IND, ADV_SCAN_IND, SCAN_REQ, SCAN_RSP,
CONNECT_IND, OUI lookups, the works.

On macOS the build is verified with Xcode Command Line Tools + Homebrew libusb;
see [`PORTING.md`](PORTING.md) for the tested steps and the remaining
platform differences (device enumeration order, no hot-plug).

Some `[Malformed Packet]` warnings appear for BLE 5.0 devices sending >37-byte payloads
in legacy PDU types — the data is correct, Wireshark is just strict about the BLE 4.x
length limit.

---

## License

See [`LICENSE`](LICENSE).

Short version, inherited verbatim from the upstream Linux driver by Xecaz (2026),
[xecaz/BLE-Analyzer-pro-linux-capture](https://github.com/xecaz/BLE-Analyzer-pro-linux-capture):

> Do whatever you want, i am happy if anyone get any use for it.

The macOS port changes in this tree are released under the same terms.  No
warranty of any kind; use at your own risk.  libusb-1.0 is dynamically linked
from your system, not bundled.
