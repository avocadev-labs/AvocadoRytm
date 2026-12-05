# Avocado Rytm

Avocado Rytm is a JUCE instrument plug-in (VST3, AU, Standalone; macOS arm64) that hosts the Analog Rytm MKII panel
from the USB Instrument Monitor app (Rytm.app) inside a DAW. It produces no audio: the panel talks to the Rytm over
USB MIDI, mirrors what it sends to the host's MIDI out, follows host tempo/transport, and exposes kit levels and mutes
as automatable parameters.

## Commands

| Task | Command |
|---|---|
| Configure | `cmake -B build` (Release by default) |
| Build | `cmake --build build` |
| Install (VST3, AU, app; ad hoc signed) | `scripts/install.sh` |
| Validate installed bundles | `scripts/validate.sh` (pluginval for VST3, `auval` for AU; set `PLUGINVAL=` if not on PATH) |

There are no unit tests, no CI and no formatter config in the repo yet. Build artefacts land in
`build/AvocadoRytm_artefacts/`; `COPY_PLUGIN_AFTER_BUILD` is off, so always install via `scripts/install.sh`.

## External dependencies (not in the repo)

Configure fails fast if any is missing; override each with `-D<VAR>=<path>`:
- `JUCE_DIR`: default `~/Developer/JUCE` (shared with DorculaFX).
- `RYTM_MONITOR_DIR`: the monitor app's Swift sources (the Rytm panel) and its `SDK/*.c` (libanalogrytm, MIT).
- `SLICER_CORE_DIR`: Octatrack Slicer core (`WAV`, `Slices`, `OTFile`, `Resampler`, `OctatrackExport`, `Onsets`).

The monitor sources are compiled unchanged, never copied or forked into this repo.

## Structure

- `CMakeLists.txt`: the JUCE plug-in target; embeds `libAvocadoRytmUI.dylib` in each bundle and re-signs it.
- `cmake/RytmPanelLibrary.cmake`: builds `libAvocadoRytmUI.dylib` with `swiftc` from the monitor sources (minus
  `MonitorMain.swift`), the slicer core and `Swift/AvocadoRytmBridge.swift`.
- `Swift/AvocadoRytmBridge.swift`: the only code that knows it runs in a host; `@_cdecl` C API at the bottom.
- `Source/RytmBridge.h`: C declaration of that API. Keep it and the `@_cdecl` functions in sync.
- `Source/PluginProcessor.*`: processor; MIDI FIFOs between audio and message threads, 20 Hz timer, state.
- `Source/PluginEditor.*`: window holding the Swift `NSView`, kept at the panel's aspect ratio.
- `Source/RytmParameters.*`: parameter layout (13 levels incl. FX, 12 mutes) and IDs (`level_N`, `mute_N`).
- `Fonts/`: Elektron pixel font, bundled as a resource (keep `license.txt`/`readme.txt` with it).

## Conventions

- C++20, 4-space indent, braces on their own line, lines up to ~120 columns.
- Project code lives in `namespace avocado::rytm`; constants are `inline constexpr` with a `k` prefix.
- Classes are `final`; JUCE classes end with `JUCE_DECLARE_NON_COPYABLE_WITH_LEAK_DETECTOR`.
- `///` doc comments on declarations; comments explain why. `// MARK: - Section` splits files (C++ and Swift).
- Threading: panel calls are message-thread only (`JUCE_ASSERT_MESSAGE_THREAD`); the audio thread only touches
  atomics and `juce::AbstractFifo` queues.
- Explicit `static_cast<size_t>` when indexing `std::array` with `int`.
- State is versioned (`kStateVersion` in C++, `stateVersion` in Swift); bump it when the saved format changes.
- Panel settings saved with the plug-in are listed in `AvocadoRytmPanelHost.stateKeys`; add new keys there.
