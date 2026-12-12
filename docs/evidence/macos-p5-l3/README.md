# macOS P5 desktop services L3 evidence

This directory contains raw matching-host evidence for the macOS
`system_volume`, `display_info`, and `power_management` capability rows.
Evidence was captured on 2026-12-12 against implementation commit
`23a671f5817916c25ccade2968d20dfbeb06597b`.

## Host

- Apple M4, arm64
- macOS 26.3, build 25D125
- Real Aqua session (`launchctl managername=Aqua`)

Host facts are in `host.txt`.

## Commands

From the repository root:

```sh
moon test moui/backend/macos --target native
sh scripts/macos-p5-l3-evidence.sh
```

The evidence script records host identity, runs the native probe in standard,
volume-hold, and power-hold modes, and captures independent host observations:

```sh
moon run moui_tests/tester/macos_p5_l3 --target native
MOUI_P5_MODE=volume_hold moon run moui_tests/tester/macos_p5_l3 --target native
MOUI_P5_MODE=power_hold moon run moui_tests/tester/macos_p5_l3 --target native
osascript -e 'get volume settings'
system_profiler SPDisplaysDataType
pmset -g assertions
pmset -g batt
```

## Raw files

| File | Contents |
|---|---|
| `host.txt` | capture time, implementation commit, macOS version/build, architecture, CPU, Aqua session |
| `probe-standard.txt` | complete volume get/set/readback, display list, and power status/inhibit sequence |
| `probe-volume-hold.txt` | volume sequence plus an 8-second hold and readback |
| `volume-independent.txt` | independent `osascript` volume observation during the hold |
| `displays-independent.txt` | independent `system_profiler SPDisplaysDataType` display observation |
| `probe-power-hold.txt` | power sequence plus an 8-second inhibition hold and readback |
| `power-assertions.txt` | independent `pmset -g assertions` observation while inhibited |
| `power-battery.txt` | independent `pmset -g batt` AC/battery observation |

## Observations

- Volume: `40/true -> set-level 55/true -> set-muted false 55/false ->
  set-muted true 55/true`; the hold readback stayed `55/true`, and
  `osascript` independently reported output volume 55 with output muted true.
- Display: one active display, id
  `86238D1C-CB22-454D-B894-256DF75D0F85`, name `27E1N5500LB`, 3840x2160
  pixels, scale 200, refresh 100000 milliHz, work area `0,30,1920,986`.
  `system_profiler` independently reported 3840 x 2160, UI 1920 x 1080 at
  100.00Hz, and Main Display Yes.
- Power: `on_ac=true`, `battery_percent=null`, `sleep_inhibited=false -> true
  -> false`; the hold readback stayed true. `pmset -g batt` reported AC Power,
  and `pmset -g assertions` observed
  `NoIdleSleepAssertion named: "MoUI app sleep inhibition"`.

## Limitations

- This Apple M4 desktop has no battery, so `battery_percent=null` is truthful;
  notebook battery reporting remains unexercised.
- The host has a single display at origin, so negative virtual-desktop
  coordinates were not observable even though the shared validation accepts
  them.
- These files are real native output, not mocks.
