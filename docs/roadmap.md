# Roadmap

Ideas in suggested order. Nothing here is built yet. Each one should keep
MacPulse under 100 million instructions a minute with the panel closed (see
[performance.md](performance.md)). Running costs are estimates.

## Next

| Feature | Why | Size | Running cost |
| --- | --- | --- | --- |
| Battery time left | "66%, on battery" does not say how long you have | Small | None when closed |
| Recent alerts in the panel | A missed notification is easy to lose. Show the last three, with the time and the app named | Small | None |
| Quiet for an hour | Alerts are unwelcome during planned heavy work | Small | None |
| Low disk alert | Nothing warns about a nearly full disk now | Small | One 7 ms read an hour |

## Then

| Feature | Why | Size | Running cost |
| --- | --- | --- | --- |
| Runaway app alert | Catches an app stuck on high CPU before the Mac gets hot | Medium | Runs `ps` once a minute, only while load is high |
| Choose the menu bar reading | CPU, temperature, memory or a mix | Medium | None |
| Click an app to act on it | Show it, or quit it, never for macOS processes | Medium | None when closed |
| Slower sampling in Low Power Mode | Use less when battery matters most | Small | Lowers it |

## Improvements

- Check the sensor names on other Apple chips. They have only been load tested on
  an M5 Pro.
- Run the tests on every pull request. The repository has no CI workflow.
- Add a benchmark script, so a slow change is caught before it merges.

## Not planned

- Fan control: MacPulse only reads from the SMC, and a mistake could overheat the
  Mac.
- Saved long-term history: it means regular disk writes.
- SwiftUI or widgets: both load more than the one hand-drawn view.
