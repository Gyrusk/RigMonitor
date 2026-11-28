<p align="center">
  <img src="docs/icon-512.png" width="96" alt="Rig Monitor icon: an open dial with an ice-blue arc">
</p>

<h1 align="center">Rig Monitor</h1>

<p align="center">
  Your Android phone as a live temperature and performance display for your Windows PC.<br>
  Everything stays on your own Wi-Fi: no cloud, no account.
</p>

![Rig Monitor on a phone in landscape: CPU 55°, GPU 47°, load, clock, power and memory for each, a two-minute temperature graph, per-thread load and network speed](docs/screenshots/phone-landscape.png)

## What you're looking at

This is the phone sitting on a stand beside the monitor, in landscape. It's live, updated every second, and fills the whole screen edge to edge.

**Top bar.** The PC's name, then the link status: a blue *Live* dot while readings are arriving. It turns amber for *Delayed*, red for *Can't reach* (it retries automatically), and red with the part's name when a temperature goes over its limit. The sliders icon on the right opens the settings.

**The two big numbers** are the CPU and GPU temperatures in °C. The thin bar under each is a thermal scale from 20° to 105°:

- the blue fill is the current temperature
- the small grey tick is the highest reading this session
- the red tick is your alert limit

While a reading is comfortable, the fill and the degree sign stay blue. Within 8° of the limit they turn amber, and over the limit the number itself turns red. Colour on this screen always means something.

**Under each temperature** is a short spec sheet:

| CPU | GPU |
| --- | --- |
| Load (%) | Load (%) |
| Clock (GHz) | Power (W), or clock if power isn't reported |
| Package power (W) | Hot spot (°C), or fan speed |
| System memory used / total (GB) | Video memory used / total (GB) |

**Last 2 minutes** is a rolling graph of both temperatures. The white line is the CPU and the blue line is the GPU, each labelled where it ends. The dashed red lines are your two alert limits. The graph scrolls smoothly every frame instead of jumping once a second.

**Along the bottom**, each small bar is one CPU thread. Its height is that thread's load, and it turns amber above 90%. On the right is the PC's network traffic, download ↓ and upload ↑.

A reading the PC can't provide shows as `–`, never as a fake zero.

### Settings

![Settings: temperature alerts on, GPU limit 85°, CPU limit 90°, landscape full screen on](docs/screenshots/phone-settings.png)

- **Temperature alerts**: when a reading stays over its limit, a red line runs across the top edge of the screen and the phone buzzes twice. It fires after two seconds over the limit and clears once the reading drops 3° below, so a value hovering at the limit doesn't flicker.
- **GPU limit / CPU limit** (60–100 °C) set where the red ticks and dashed lines sit, and when alerts fire.
- **Landscape, full screen** locks the phone sideways and hides the system bars, for a phone stand. Turn it off to use the phone in portrait.

Further down the same page are the paired PC's address and identity, and **Forget this PC**.

## The PC side

<table>
  <tr>
    <td width="50%"><img src="docs/screenshots/windows-host.png" alt="Rig Monitor on Windows: CPU 62°, GPU 47°, Pair a phone with the PC's address, paired phones, and three live sensor sources"></td>
    <td width="50%"><img src="docs/screenshots/windows-pairing.png" alt="Rig Monitor on Windows showing a nine-character pairing code with a countdown and the PC's identity"></td>
  </tr>
  <tr>
    <td><b>Hosting.</b> The PC's own CPU and GPU temperatures and load, its network address, the phones paired with it, and which sensor sources are live.</td>
    <td><b>Pairing.</b> After <i>Pair phone</i>, a one-time code shows for three minutes. The <i>PC identity</i> is what the phone will check on every connection.</td>
  </tr>
</table>

The window has four parts:

- **Readings**: the same temperature scales as the phone, so you can check the PC on its own screen.
- **Pair a phone**: the address phones can type in if automatic discovery doesn't find the PC, and the *Pair phone* button.
- **Phones**: every paired phone, whether it's *Streaming now* or when it was last seen, and *Forget* to revoke it straight away.
- **Sensors**: each source with a *Live* or *Off* status (see below). If CPU temperature is missing, the window explains how to turn it on and offers a button that starts LibreHardwareMonitor as administrator.

## Getting started

1. Build and run the Windows host (`.\build.ps1 -Target Windows`), then open `build\windows\x64\runner\Release\rig_monitor.exe`.
2. Install the app on the phone (`.\build.ps1 -Target Android -Install`). Keep the phone on the same Wi-Fi as the PC.
3. On the PC, click **Pair phone**.
4. On the phone, pick your PC from the list (or type its address) and enter the code.

The phone remembers the PC. Next time it connects by itself, and it finds the PC again if the PC's address changes.

For CPU temperature, also run LibreHardwareMonitor (see the next section).

## Sensor sources (Windows)

| Source | Provides | Needs |
| --- | --- | --- |
| Windows counters (PDH, native runner code) | CPU load, effective clock, per-thread load, RAM, network throughput | Nothing extra |
| `nvidia-smi` (NVIDIA driver) | GPU temperature, load, core and memory clock, fan %, VRAM, power | NVIDIA driver |
| LibreHardwareMonitor web server | CPU temperature and package power, GPU hot spot, motherboard fans | LHM running **as administrator** with *Options › Remote Web Server › Run* (port 8085) |

LibreHardwareMonitor (MPL-2.0) is not bundled. A copy of v0.9.6 sits in `.tooling/lhm/` (ignored by Git), and the host's **Start LibreHardwareMonitor** button launches it with a UAC prompt. Rig Monitor reads LHM only at `127.0.0.1`, so you can refuse LHM network access when Windows asks.

## Pairing and security

1. On the PC, **Pair phone** shows a one-time code (`XXX-XXX-XXX`, 45 bits) for 3 minutes.
2. The phone finds the PC by UDP broadcast on port 37271, or you can type its IP address.
3. The phone reads the PC's self-signed certificate and sends `HMAC(code, fingerprint | deviceId)`. The PC checks this proof and replies with `HMAC(code, fingerprint | deviceId | token)`. Each side proves it knows the code, and the proof is bound to the certificate, so a relay presenting another certificate fails. Five wrong attempts close the pairing window.
4. After pairing, every connection (TLS on port 37270) is pinned to that certificate. The phone keeps its token encrypted with an Android Keystore key. The PC stores only a hash of the token, and its TLS private key is protected with DPAPI. Both files live outside the repository: `%APPDATA%\RigMonitor\host.json` on the PC and the app's no-backup directory on the phone.

Only private IPv4 peers are accepted. The pairing approach is adapted from Gyrusk's local sync.

## Display notes

- **Edge to edge.** In landscape the app draws under the camera punch-hole, so the whole panel is used.
- **Screen stays on** while the monitor screen is open, and goes back to normal when you leave it.
- **120 Hz.** The app asks for the display's fastest mode, and the graph animates every frame. Some OxygenOS and ColorOS phones in automatic refresh mode still run idle apps at 60 Hz. Set *Settings › Display › Screen refresh rate* to **High** to keep it at 120 Hz.

## Design

The look is called "Coolant": true black (which costs nothing on an OLED screen) with a single ice-blue accent that means *cool*. Amber and red appear only as a reading approaches its limit, so the accent fades away exactly when something needs your attention. There are no cards or boxes: hierarchy comes from size, very light large numerals with quiet sentence-case labels, and alignment. Pages slide in opaquely with no cross-fade.

The icon is the same open dial in miniature. `tool/make_icons.ps1` regenerates the Android launcher icons, the adaptive-icon layers, the Windows `.ico` and `docs/icon-512.png`.

## Build

Uses the toolchain in `W:\Form365\.tooling`:

```powershell
.\build.ps1                                   # Windows + Android
```

```powershell
.\build.ps1 -Target Android -Install -Device 6df52b3a
```

## Tests

```powershell
W:\Form365\.tooling\flutter\bin\flutter.bat test
```

The tests cover loopback pairing and streaming, wrong-code lockout, revocation, host restart persistence, nvidia-smi and LHM parsing, and alarm hysteresis.
