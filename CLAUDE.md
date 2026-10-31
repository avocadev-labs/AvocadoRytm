# Avocado Rytm — working notes

JUCE 9 plug-in (VST3 / AU / Standalone) whose editor hosts the USB Instrument Monitor's Swift Rytm panel. Read
`README.md` for the architecture and `docs/OVERBRIDGE.md` for the Overbridge rules before changing anything.

## Commands

| Task | Command |
|---|---|
| configure | `cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release` |
| build all formats | `cmake --build build 2>&1 \| grep -E "error\|FAILED"` (quiet; ~5 min cold, ~3 min after a Swift change) |
| install for this user | `scripts/install.sh` |
| validate | `scripts/validate.sh` (set `PLUGINVAL=` to the pluginval binary) |
| render the hosted panel offscreen | `xcrun swiftc -O tools/panelrender/main.swift -o build/panelrender && build/panelrender <libAvocadoRytmUI.dylib> <folder>` |
| Overbridge hosting probe | `cmake --build build --target AvocadoOverbridgeProbe && build/AvocadoOverbridgeProbe_artefacts/Release/obprobe` |

## Rules of this repo

- **The panel is not here.** UI, MIDI and state live in `~/Documents/ChatGPT/SNAPS חלונות/Deluge USB Monitor` (not git,
  shared with Rytm.app, other sessions edit it). Fix panel behaviour there, keep it building with `./build.sh` and its
  `--self-test`, and never fork files into this repo. Host-only behaviour goes in `Swift/AvocadoRytmBridge.swift`.
- **Host-neutral hooks in the app** are `MonitorHost` (`isPlugin`, `resourceBundle`, `midiOut`, `defaults`) and the
  `monitorDefaults` accessor. A stored global `var monitorDefaults` crashes the Swift 6.4 optimizer: keep it computed.
- **C API** (`Source/RytmBridge.h`) is the only contract between C++ and Swift; every call is main-thread. Audio-thread
  code touches only atomics and the two FIFOs in `PluginProcessor`.
- **Parameters** are the mixer's levels and mutes only. Anything new must round-trip panel ⇄ host without echo
  (see `pushParametersToPanel` / `pullParametersFromPanel`).
- **State** = APVTS tree + the panel's JSON (`AvocadoRytmPanelHost.stateKeys`). Add a key there when the panel grows a
  setting worth recalling with a Live set.
- Bundles must carry `libAvocadoRytmUI.dylib` next to the binary and `Resources/Fonts`; the CMake post-build step does
  both and re-signs ad hoc. `COPY_PLUGIN_AFTER_BUILD` stays off for that reason; `scripts/install.sh` installs.
- **Periodic drawing** in the panel goes through `RytmUIClock.shared` (RytmPerformance.swift in the monitor sources), never a
  bare `Timer`: register a ticker with its channel and let the performance mode pace it. Engine polls (transport, kit,
  CUE) stay on their own timers. Measure with `RYTM_PERF_BENCH=<seconds>` (see `docs/PERFORMANCE_MODE.md`).
- No hardware claims without the machine: note what was tested with the Rytm connected and what was not.
