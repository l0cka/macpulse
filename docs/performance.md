# Performance

Measured on 1 January 2027 on an M5 Pro (18 cores, macOS 27.4), with version
0.3.0 and the changed build running side by side. Figures are per minute, for the
MacPulse process only unless stated. CPU time and energy vary between runs.
Instructions and wakeups are steadier, so compare those first.

| Panel closed | 0.3.0 | Now |
| --- | --- | --- |
| Instructions | 489–509 million | 73–92 million |
| Wakeups | 105–114 | 12–18 |
| CPU time | 95–126 ms | 24–33 ms |
| Energy | 75–156 mJ | 12–36 mJ |
| Memory footprint | 14 MB | 15 MB |

| Panel open | 0.3.0 | Now |
| --- | --- | --- |
| Instructions | 7,300–7,400 million | 950–1,300 million |
| Wakeups | 288–294 | 45–54 |
| CPU time | 680–766 ms | 116–151 ms |
| CPU time in `ps` | 927–1,050 ms | 436–447 ms |

The panel-open figures come from running the open-panel sampling without showing
the menu, so they leave out the cost of drawing it.

The menu bar showed text when these were taken. The ring that replaced it uses
about 8% more instructions with the panel closed: 95–102 million a minute, against
88–94 million for the text in the same runs.

## What made the difference

| Change | Before | After |
| --- | --- | --- |
| Menu bar reading drawn into a layer | 15.7 million instructions an update | 1.2 million |
| Interface names taken from the counter reply, not looked up | 550 µs a read | 52 µs |
| Alert-only sensors read when they can matter | 68 sensors a sample | 23 on most samples |
| Disk space read every 30 seconds, not 2 | 6.8 ms a read | same, 15 times less often |
| `ps` run every 4 seconds, not 2 | 28 ms a run | same, half as often |

## What is left

- Sensor reads are almost all kernel time, so only reading fewer of them helps.
- `ps` is the largest cost with the panel open. It stays because it can see
  system processes without admin rights.
- Memory did not improve.

## Measuring a change

Run the old and new builds at the same time for a minute with different bundle
identifiers, and compare `proc_pid_rusage` (`RUSAGE_INFO_V6`) for each. Timing
the sampler in a tight loop is misleading, because the slower readings are then
skipped.
