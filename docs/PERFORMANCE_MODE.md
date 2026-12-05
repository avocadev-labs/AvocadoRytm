# Performance mode (SETTINGS → PERFORMANCE)

ECO | BALANCED | FULL choose how often, and whether, the Rytm panel redraws. Nothing else changes: audio, MIDI in and
out, automation, SYNC (host tempo and transport), the clock generator, kit polling, CUE and the Overbridge plug-in next
door behave identically in every mode, and the machine never learns which mode is on.

The code lives with the panel (`RytmPerformance.swift`, `RytmPerformanceSwitch.swift` in the monitor sources, see
`CLAUDE.md`), so Rytm.app and the plug-in share it. The bridge's part is one state key and two tickers.

## What each mode does

Rates in Hz per UI channel (0 = suspended), then the policy flags.

| Mode | meters | screen / waveform | pad feedback | animation | status refresh | redraw only on change | hidden views skipped | Core Animation pad fade |
|---|--:|--:|--:|--:|--:|:-:|:-:|:-:|
| ECO | 10 | 8 | 15 | 0 | 10 | yes | yes | no (120 ms plain flash) |
| BALANCED | 30 | 24 | 60 | 30 | 20 | yes | yes | yes |
| FULL | 60 | 60 | 60 | 60 | 20 | no (every interval) | no | yes |

- ECO also shows the boot and power-off sequences as their resting look instead of animating them.
- Whatever the mode, a panel that is not on screen renders nothing: the plug-in editor closed (the host takes the view
  out of its window), the window miniaturised or hidden, the app's popover closed. The clock then idles at 1 Hz to
  notice the panel coming back. The processor, the panel object and its MIDI keep running.
- The 20 Hz transport poll stays on in every mode because `followMachine` (AUTO CUE) depends on it; it only redraws when
  a value changed.

## How it works

`RytmUIClock.shared` is the one clock behind every periodic redraw. Each job (the boot animator, the MIXR and REC meters,
the plug-in's waveform mark and finish check) registers a ticker with a channel; the active tier gives the rate and a
per-ticker gate paces it. Tiers of 30 Hz and more are driven by the panel view's display link (macOS 14+, main thread,
pauses by itself off screen; a CVDisplayLink on macOS 13), ECO and the off-screen probe by a plain `Timer`, so an idle
panel wakes the main thread 15 or 1 times a second. A ticker runs only after `notifyChanged()` in ECO and BALANCED; jobs
that pull their data (meter peaks, time-based frames) are registered with `polls: true`.

The choice is stored in `rytmPerformanceMode` (`local.monitor.rytm`, shared with Rytm.app) and travels in the plug-in
state (`AvocadoRytmPanelHost.stateKeys`), so a Live set or preset brings it back. BALANCED is the default. It is not an
automatable parameter on purpose.

## Measured

`RYTM_PERF_BENCH=<seconds>` in the environment makes the panel run ECO → BALANCED → FULL for that long each, then
miniaturise its window for the same time (HIDDEN), and write a table and a CSV to `~/Documents/Research/reports`.
`RYTM_PERF_BENCH_VIEW=MIXR` (or PADS / SOUND / REC) opens that view first. Example, the Standalone:

```sh
RYTM_PERF_BENCH=8 RYTM_PERF_BENCH_VIEW=MIXR "~/Applications/Avocado Rytm.app/Contents/MacOS/Avocado Rytm"
```

Columns: process CPU % (all threads, 100 = one core), main-thread CPU %, physical footprint, the clock's ticks and how
many ticker jobs ran / were skipped as not due (paced), hidden or unchanged (clean).

### Mac mini (Apple Silicon), macOS 26, Standalone, no Rytm connected, 8 s per mode, 2026-10-31

PADS view, panel idle (RYTM OFFLINE, no notes):

| mode | proc CPU % | UI CPU % | footprint MB | clock ticks | callbacks | paced | hidden | clean |
|---|--:|--:|--:|--:|--:|--:|--:|--:|
| ECO | 2.54 | 1.43 | 50.2 | 126 | 151 | 101 | 0 | 0 |
| BALANCED | 3.37 | 2.26 | 50.2 | 504 | 369 | 639 | 0 | 0 |
| FULL | 3.30 | 2.22 | 50.2 | 504 | 672 | 336 | 0 | 0 |
| HIDDEN (miniaturised) | 2.47 | 1.33 | 49.6 | 8 | 2 | 0 | 0 | 0 |

MIXR view (13 meter strips polled every interval; silent without a device, so nothing is redrawn):

| mode | proc CPU % | UI CPU % | footprint MB | clock ticks | callbacks | paced | hidden | clean |
|---|--:|--:|--:|--:|--:|--:|--:|--:|
| ECO | 2.60 | 1.46 | 75.3 | 126 | 236 | 142 | 0 | 0 |
| BALANCED | 3.40 | 2.28 | 72.7 | 503 | 621 | 888 | 0 | 0 |
| FULL | 3.53 | 2.41 | 72.7 | 504 | 1176 | 336 | 0 | 0 |
| HIDDEN (miniaturised) | 2.72 | 1.50 | 71.4 | 8 | 3 | 0 | 0 | 0 |

(The footprint is higher than in PADS because the MIXR view is built on first use; the ECO delta is that allocation settling.)

Reading the numbers: with nothing to show, the panel's drawing is a small share of the process (about 1 % of a core
between ECO and FULL); the rest is the engine the modes must not touch (the 20 Hz transport poll, MIDI clients, the
Standalone's audio device). The counters show the mechanism: FULL runs 4.5× the UI jobs of ECO, and HIDDEN runs none.
Memory is flat because nothing is allocated per frame. The differences grow with activity (pad hits, the boot
sequence's 12 animated pads, meters with signal); measure with the Rytm connected to see them. Those runs were not
possible here (machine absent).

## Not verified

- With the physical Rytm: pad flashes in ECO (plain 120 ms flash) and the boot / power-off resting look.
- Inside Ableton Live: the editor-closed suspension relies on the host removing the view from its window, which the
  JUCE VST3 wrapper does on close; checked in the Standalone only.
