# Rig Monitor

Your Android phone as a live temperature and performance monitor for your Windows PC. Everything travels over your own network: there's no cloud and no account.

One Flutter codebase builds two apps:

- **Windows host** (`rig_monitor.exe`) reads the sensors once a second and serves them over TLS on port 37270. It also answers discovery requests on UDP 37271.
- **Android monitor** pairs with the PC and shows large CPU and GPU temperatures over thermal scales (limit and session peak marked), load, clock, power, hot spot, memory, per-thread load, network, a two-minute history graph, and temperature alerts. In landscape it runs full screen, edge to edge under the punch-hole. It keeps the screen on while monitoring and asks for the display's fastest refresh rate (120 Hz); some OxygenOS/ColorOS phones still pace idle apps at 60 Hz unless the system refresh rate is set to High.

## Sensor sources (Windows)

| Source | Provides | Needs |
| --- | --- | --- |
| Windows counters (PDH, native runner code) | CPU load, effective clock, per-thread load, RAM, network throughput | Nothing extra |
| `nvidia-smi` (NVIDIA driver) | GPU temp, load, core/memory clock, fan %, VRAM, power | NVIDIA driver |
| LibreHardwareMonitor web server | CPU temperature and package power, GPU hot spot, motherboard fans | LHM running **as administrator** with *Options › Remote Web Server › Run* (port 8085) |

LibreHardwareMonitor (MPL-2.0) is not bundled. A copy of v0.9.6 sits in `.tooling/lhm/` (ignored by Git). The host's **Start LibreHardwareMonitor** button launches it with a UAC prompt. Rig Monitor reads LHM only at `127.0.0.1`, so you can refuse LHM network access when Windows asks.

Sensors that aren't available are sent as null and shown as `--`, never as zero.

## Pairing and security

1. On the PC, click **Pair phone**. A one-time code (`XXX-XXX-XXX`, 45 bits) is shown for 3 minutes.
2. The phone finds the PC by UDP broadcast, or you can type its IP address.
3. The phone reads the PC's self-signed certificate and sends `HMAC(code, fingerprint | deviceId)`. The PC checks this proof and replies with `HMAC(code, fingerprint | deviceId | token)`. Each side proves it knows the code, and the proof is bound to the certificate, so a relay presenting another certificate fails. Five wrong attempts close the pairing window.
4. After pairing, every connection is pinned to that certificate. The phone keeps its token encrypted with an Android Keystore key. The PC stores only a hash of the token, and its TLS private key is protected with DPAPI. Both files sit outside the repository: `%APPDATA%\RigMonitor\host.json` on the PC and the app's no-backup directory on the phone.

The pairing approach is adapted from Gyrusk's local sync. Only private IPv4 peers are accepted.

## Build

Reuses the toolchain in `W:\Form365\.tooling`:

```powershell
.\build.ps1                 # Windows + Android
.\build.ps1 -Target Android -Install
```

## Tests

```powershell
W:\Form365\.tooling\flutter\bin\flutter.bat test
```

The tests cover loopback pairing and streaming, wrong-code lockout, revocation, host restart persistence, nvidia-smi and LHM parsing, and alarm hysteresis.
