# Mac Pulse

**English** · [ไทย](README.th.md) · [简体中文](README.zh-CN.md)

A live view of how your Mac is working: CPU, GPU, memory, fans, disk, network, battery and temperatures.
A native SwiftUI app with no third-party libraries and no sudo, in English, Thai and Simplified Chinese. It comes in two colour themes, Celadon and Asanoha, each in light and dark.

![Mac Pulse in English](screenshots/en-dark.png)

## Themes

| Celadon, light | Celadon, dark |
| --- | --- |
| ![Celadon, light](screenshots/en-light.png) | ![Celadon, dark](screenshots/en-dark.png) |
| **Asanoha, light** | **Asanoha, dark** |
| ![Asanoha, light](screenshots/en-asanoha-light.png) | ![Asanoha, dark](screenshots/en-asanoha-dark.png) |

- **Celadon** (the default): green glaze with fine crackle, and copper traces.
- **Asanoha:** a pink kimono with the traditional Japanese hemp-leaf pattern, green cords and a dark brown robe. A red and white check marks anything close to its limit.

**To switch:** choose Celadon or Asanoha in the menu bar panel or in Settings (⌘,). Light and dark are in the View menu. Changes apply at once and are remembered.

## Menu bar panel

<img src="screenshots/en-panel.png" width="414" alt="Mac Pulse menu bar panel">

## On other Macs

The same app on other Macs, with **simulated data**: a 32-core Ultra and an Intel Mac with two GPUs, at the smallest window size.

| ![](screenshots/simulated/ultra.png) | ![](screenshots/simulated/intel.png) |
| --- | --- |

## Requirements

- macOS 13 or later, on Apple silicon or Intel (see [what has really been tested](#which-macs-it-supports))
- To build: the Xcode Command Line Tools with Swift 6

There is no ready-made download. You build it from the source.

## Build from source

```sh
./build.sh
```

This makes `dist/Mac Pulse.app`, which runs on both Apple silicon and Intel.

## Open and quit

- **Open:** double-click `dist/Mac Pulse.app`, or run `open "dist/Mac Pulse.app"`
- **Close only the window:** the red button or ⌘W. The app stays in the menu bar; click the figure there for a compact view or to open the window again.
- **Quit:** ⌘Q, or Quit in the menu bar panel
- **Language:** Settings (⌘,) or the menu bar panel. The first launch is in English. A change applies at once and is remembered. Right-click menus that belong to macOS follow at the next launch.
- **Theme:** Settings (⌘,) or the menu bar panel. See [Themes](#themes).
- **Light or dark:** the View menu. It matches the system by default.

### If macOS blocks the app

The app is signed ad hoc: it has no Apple developer certificate and is not notarised. A copy you build yourself opens normally. A copy that came from another computer may be blocked the first time:

- **macOS 15 or later:** try to open it once, then go to System Settings > Privacy & Security and choose Open Anyway.
- **macOS 13 or 14:** Control-click the app, choose Open, then Open again.

Do this only if you trust where the copy came from.

## Reading the screen

All motion comes from real readings: slow or still when idle, faster and denser under load.

| Part | Meaning |
| --- | --- |
| CPU tubes | One tube is one core. Above 60% the colour moves from green to copper and red. |
| GPU tiles | One tile is 1% of the whole GPU: 100 tiles in 10 groups of 10%. Several GPUs each get their own 100. |
| Memory cells | 16 cells share all the memory equally (on a 16 GB Mac, 1 GB each). |
| Fan | % is the current speed against the maximum the hardware reports. The picture turns 60 times slower than the real fan. 0% means the fan is stopped, which is normal when the Mac is cool. |
| Beads on the copper traces | Their speed follows the load of the part the trace surrounds. Disk, network and memory use a logarithmic scale. |

The colours above are those of Celadon. In Asanoha the CPU tubes are black with an orange end and the traces are green cords. From 85% load, the CPU cores, GPU and memory also show a red and white check.

- Disk % is the space used in the whole container, system and swap included, so it can be about 1% above `df`.
- Memory is counted like "Memory Used" in Activity Monitor.
- Network counts physical ports only (Wi-Fi, Ethernet), so VPN traffic is not counted twice.
- CPU and GPU temperatures come from sensors Apple does not document. The app uses only sensor names it knows; on a chip without them it says unavailable.
- On a Mac without fans or a battery, that part disappears and its neighbours take the space.
- What cannot be read is shown as "Unavailable". No figure is guessed.

## Privacy

- Mac Pulse connects to the internet only when you press Send in Report a Problem. It has no analytics, accounts or update check.
- Readings stay on your Mac. Only your settings are saved: language, theme, appearance and window position.
- A report contains what you typed and, unless you switch them off, these details: app version, Mac model identifier, chip, macOS version, language, and which sensors could not be read.
- It never adds the serial number, user name, computer name, file paths or IP address. Like any internet connection, sending does show your IP address to the server; the report service uses it in memory to limit abuse and does not store it.
- **Reports are posted publicly** as GitHub issues. A contact you add is not: only the developer sees it, and it is deleted with the stored report 30 days after the issue is made.

## Reporting a problem

Choose Help > Report a Problem, or the button in the menu bar panel. You do not need a GitHub account.

Sending is not switched on yet. Until it is, the window offers Copy Report, and you can paste the text into a [new issue](https://github.com/chayanutTh/mac-pulse/issues/new), which does need a GitHub account.

The service that receives reports is in [`report-relay`](report-relay/README.md). Builds made with `REPORT_LIVE=yes ./build.sh` can send.

## Checking the raw values

```sh
"dist/Mac Pulse.app/Contents/MacOS/MacPulse" --dump 10
```

Prints ten seconds of raw readings to compare with `top`, `vm_stat`, `df`, `iostat`, `ioreg` and `pmset`.

## Adding a language

Add a case to `Language` in `Sources/Strings.swift` and a table in `Sources/Languages/`. A table with a missing entry does not compile, and `probe/checks/run.sh` looks for empty, untranslated or undrawable text.

## Which Macs it supports

| Tested how | Macs |
| --- | --- |
| On a real Mac | MacBook Pro with M5 (macOS 26), and the Intel version of the program under Rosetta on the same Mac |
| With simulated data only | MacBook Air without a fan, Mac mini, MacBook Pro with two fans, 32-core Ultra, Intel MacBook Pro with two GPUs |
| Never tried | A real Intel Mac, macOS 13 to 15, other Apple chips |

## Contributing

Problem reports and ideas are very welcome: use the app's report window or [open an issue](https://github.com/chayanutTh/mac-pulse/issues). Code contributions (pull requests) are not being accepted for now. Thank you for understanding.

## Licence

Copyright (C) 2027 chayanutTh

Mac Pulse is free software under the [GNU General Public License, version 3 only](LICENSE) (`GPL-3.0-only`). You may use, study, change and share it; if you share it or a changed version, pass on the source under the same licence. It comes with no warranty.
