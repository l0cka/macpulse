# MacPulse

A small menu bar monitor for Apple silicon Macs. The menu bar shows one ring: it
fills with CPU load, and the number inside is the CPU temperature. Click it for
the exact load, 10-minute trends, GPU, memory, fans, power, battery, network,
disk and the apps using the most CPU and memory.

## Build and run

Needs the Xcode Command Line Tools.

```
./build.sh
open build/MacPulse.app
swift test
```

To keep it, copy `build/MacPulse.app` to `~/Applications`, open that copy, and
tick **Start at Login** in its menu.

## How it reads things

| Reading | Source |
| --- | --- |
| Temperatures, fans, total power | AppleSMC, read only |
| GPU load | `IOAccelerator` performance statistics |
| CPU, memory | Mach host statistics |
| Battery | `AppleSmartBattery` |
| Network | Interface counters for `en*` only, so VPN traffic is not counted twice |
| Processes and their memory | `/bin/ps`, which can see system processes without admin rights |

## Icon

`Icon/icon.swift` draws the icon. After changing it, run `./Icon/make.sh`, then
`./build.sh`. Notifications use the same icon.

## Alerts

Each alert suggests what to do. Clicking it opens Activity Monitor.

| Alert | Condition |
| --- | --- |
| Fans off while hot | CPU or GPU at 85° or more with every fan stopped, for 1 minute |
| Slowing down | macOS thermal state Serious or Critical, for 30 seconds |
| Hot without much running | 75° or more with CPU and GPU both under 20%, for 5 minutes |
| Very hot | CPU or GPU at 90° or more, for 5 minutes |
| Battery hot | 45° or more, for 5 minutes |
| Memory nearly full | macOS memory pressure Critical, for 1 minute |

- The same alert repeats at most once an hour. After a chip heat alert, those
  lower in the table stay quiet for an hour, but a more serious one still shows.
- Dips under 30 seconds do not restart the clock.
- Alerts do not suggest quitting processes they recognise as part of macOS,
  because quitting some of them logs you out.
- `open build/MacPulse.app --args --test-alert` sends a sample alert. Quit
  MacPulse first.

## Design notes

- With the panel closed, MacPulse samples every 5 seconds, or every 15 while the
  screens are asleep. With it open, it samples every 2 seconds.
- With the panel closed, readings that only alerts need are taken only when they
  can matter. GPU temperature is read about every 15 seconds, or on every sample
  once the CPU or GPU reaches 65°. GPU load is read from 75° and fans from 85°.
  Battery temperature is read about every 30 seconds.
- With the panel open, processes refresh about every 4 seconds, battery charge
  every 10 and disk space every 30, because those are the slowest to read.
- The menu bar ring is drawn into a layer, not set as the button's title or image.
  Each change to those made macOS lay out the menu bar item again, which cost more
  than taking all the readings. `MenuBarRing` redraws it when the reading,
  appearance or screen scale changes.
- Temperatures are averages across the CPU (`Tp*`) or GPU (`Tg*`) sensors. Apple
  does not document these names. They were chosen by load testing on an M5 Pro
  (Mac17,8), where they rose most under CPU and GPU load. Other chips may differ.
- Temperatures turn yellow at 75° and red at 90°. The limits are in
  `Level.temperature` in `Sources/MacPulseKit/Snapshot.swift`.
- The ring turns yellow or red with the temperature. Its unfilled part is tinted
  too, so heat shows even when the load is low. It is always the same width, so
  the items beside it do not shift.
- "Heat" is macOS's own thermal state. The ring also turns red
  when macOS reports Serious or Critical.
- An app's helper processes are added together and shown under the app's name.
  Other processes are added together when they share a name.
- App memory is the total resident memory of its processes. Memory they share is
  counted more than once, so it is approximate and can exceed Activity Monitor's
  figure.
- The memory alert names the biggest app using 1 GB or more, but never a process
  it recognises as part of macOS.
- The trends cover the last 10 minutes. They are kept in memory only, so they
  clear when MacPulse quits. Load is drawn from 0 to 100% and temperature from
  30° to 100°. A gap means there were no readings for over 20 seconds, usually
  because the Mac was asleep.
- Process percentages are per core, as in Activity Monitor, so they can pass 100%.
- Battery health is nominal charge capacity divided by design capacity. It can
  differ by a point or so from System Settings.
- The panel is one hand-drawn AppKit view in a standard menu, to avoid loading
  SwiftUI.

## Licence

[MIT](LICENSE)
