# CLAUDE.md — Avocado Rytm

Coding guidelines: @~/private-projects/claude-infra/global/guidelines/juce.md @~/private-projects/claude-infra/global/guidelines/hardware.md

JUCE 9 plug-in (VST3 / AU / Standalone, Apple Silicon) for Ableton Live 12 whose editor hosts the USB Instrument
Monitor's Swift AppKit Rytm panel (what Rytm.app shows). The panel is not rewritten here: it is compiled from the
monitor sources into `libAvocadoRytmUI.dylib`. Stack: C++ (JUCE 9.0.4), Swift, CMake + Ninja.

Team rules come from the global `CLAUDE.md`; this file only adds what is specific to this project.

## Branches

Default `main` is only the first commit and lags far behind. Most advanced: `rytm-sections-state` (d4cd6e4, on top of
`worktree-perf-mode` 770c9ba, on top of `worktree-vst3-conversion` db99674). All unmerged (the user merges); read
code and docs from there, not from `main`.

## Commands (quiet variants; on the branches above)

| Task | Command |
|---|---|
| Configure | `cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release` |
| Build all formats | `cmake --build build 2>&1 \| grep -E "error\|FAILED"` (~5 min cold, ~3 min after a Swift change) |
| Install for this user | `scripts/install.sh` (VST3, AU, `~/Applications/Avocado Rytm.app`; ad-hoc signs) |
| Validate | `scripts/validate.sh` (pluginval at `~/Applications/pluginval.app`, or set `PLUGINVAL=`) |
| Overbridge hosting probe | `cmake --build build --target AvocadoOverbridgeProbe` then `build/AvocadoOverbridgeProbe_artefacts/Release/obprobe` |
| Offscreen panel render | `xcrun swiftc -O tools/panelrender/main.swift -o build/panelrender && build/panelrender <dylib> <folder>` |

## Architecture (one line)

`PluginProcessor` (silent stereo, 25 params: 13 levels CC95 + 12 mutes CC94, host playhead and MIDI FIFOs) ⇄ C API
`Source/RytmBridge.h` ⇄ Swift `AvocadoRytmBridge.swift` hosting the monitor's panel in an `NSViewComponent`.

## Where things live

```
Source/    PluginProcessor, PluginEditor, RytmParameters, RytmBridge.h (C API, main-thread only)
Swift/     AvocadoRytmBridge.swift (panel host, scaling view, host hooks)
cmake/     RytmPanelLibrary.cmake (builds the dylib from the monitor sources)
scripts/   install.sh, validate.sh
tools/     obprobe (Overbridge), panelrender
docs/      OVERBRIDGE.md, PERFORMANCE_MODE.md
Fonts/     Elektron Pixel Font (CC BY-SA 3.0)
```

## Conventions specific to this project

- The panel lives in `~/Documents/ChatGPT/SNAPS חלונות/Deluge USB Monitor/*.swift` (not git, shared with Rytm.app).
  Fix panel behaviour there; host-only behaviour goes in `Swift/AvocadoRytmBridge.swift`. Never fork files here.
- Audio-thread code touches only atomics and the two FIFOs. New parameters must round-trip panel ⇄ host without echo.
- State = APVTS tree + panel JSON (`AvocadoRytmPanelHost.stateKeys`); add a key for settings worth recalling.
- Periodic panel drawing registers a `RytmUIClock.shared` ticker, never a bare `Timer`.
- `COPY_PLUGIN_AFTER_BUILD` stays off; bundles need the dylib and `Resources/Fonts` (post-build step + install.sh).
- State what was tested with the Rytm connected and what was not.

## Workflow

- Overbridge: run side by side, never embedded; rules in `docs/OVERBRIDGE.md`. Perf mode: `docs/PERFORMANCE_MODE.md`.
- Plan/decisions: docs/PLAN.md and docs/DECISIONS.md once created by /plan-project.

## Gotchas

- Never make `monitorDefaults` a stored global (Swift 6.4 SIL optimizer crash); keep it computed.
- Installed from `worktree-vst3-conversion`/perf-mode builds; NOT verified in Live 12 or with hardware connected.
- Panel settings domain inside hosts is `local.monitor.rytm` (shared with Rytm.app).
