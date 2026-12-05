# Avocado Rytm

The Analog Rytm MKII panel of the USB Instrument Monitor (what `/Applications/Rytm.app` shows) as a native plug-in for
Ableton Live 12 on Apple Silicon: **VST3**, **Audio Unit** and a **Standalone** app, all built from the app's own Swift
sources. Nothing was rewritten: the plug-in editor hosts the existing AppKit panel, so the matte-grey design, the pads,
keys, knobs, tabs, pixel-font screen, LED states and the keyboard control are the app's.

## How it fits together

```
Ableton Live ── VST3 / AU ── AvocadoRytm (JUCE, C++)            libAvocadoRytmUI.dylib (Swift)
                              │ PluginProcessor: parameters,      │ the monitor's sources, unchanged:
                              │   host tempo/transport, MIDI      │   LaneControls + RytmPanel, RytmMixer,
                              │   in/out FIFOs, state blob        │   SOUND / REC / MIXR views, keyboard,
                              │ PluginEditor: NSViewComponent ────┤   +Drive, macros, fonts…
                              │   (resizable, aspect kept)        │ AvocadoRytmBridge.swift: C API, scaling view,
                              └── Source/RytmBridge.h ◄───────────┘   host hooks (MIDI mirror, SYNC, state JSON)
```

| Path | Job |
|---|---|
| `Source/PluginProcessor.*` | `AudioProcessor`: silent stereo instrument; level/mute parameters ⇄ panel; host playhead → panel; MIDI in → panel (flash + forward to USB), panel → MIDI out; state = parameters + panel JSON |
| `Source/PluginEditor.*` | `AudioProcessorEditor` holding the panel's `NSView`; resizable at the panel's aspect ratio, height follows view switches |
| `Source/RytmParameters.*` | the 13 kit levels (BD…CB, FX) and 12 mutes as `AudioParameterInt` / `AudioParameterBool` |
| `Source/RytmBridge.h` | the C surface of the Swift library |
| `Swift/AvocadoRytmBridge.swift` | `AvocadoRytmPanelHost` (one per plug-in instance), `RytmScaledView`, the `@_cdecl` functions |
| `cmake/RytmPanelLibrary.cmake` | compiles the monitor's Swift sources + the Octatrack Slicer core + libanalogrytm into the dylib |
| `Fonts/` | Elektron Pixel Font (CC BY-SA 3.0) with its licence, copied into every bundle's `Resources/Fonts` |
| `tools/panelrender/` | offscreen render + state round trip through the C API, no DAW needed |
| `tools/obprobe/` | hosts Elektron's official Overbridge plug-in in-process and reports what a host sees (see `docs/OVERBRIDGE.md`) |
| `scripts/install.sh`, `scripts/validate.sh` | install to `~/Library/Audio/Plug-Ins` + `~/Applications`; pluginval + auval |

The panel sources stay in the app's folder (`~/Documents/ChatGPT/SNAPS חלונות/Deluge USB Monitor`, not git) and are
read from there at build time; `cmake/RytmPanelLibrary.cmake` names the path (`-DRYTM_MONITOR_DIR=` to move it). The
only changes made to the app for this were host-neutral: `MonitorHost.swift` (where settings and fonts come from, the
MIDI mirror), `MonitorMain.swift` (the app entry split out of `Monitor.swift`), and `monitorDefaults` in place of
`UserDefaults.standard`. Rytm.app builds and runs exactly as before (`./build.sh`, self-test 42 PASS).

## Build

```sh
cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release   # JUCE 9.0.4 from ~/Developer/JUCE (-DJUCE_DIR= to override)
cmake --build build                                   # VST3 + AU + Standalone, arm64, ~5 min cold
scripts/install.sh                                    # → ~/Library/Audio/Plug-Ins/{VST3,Components}, ~/Applications
scripts/validate.sh                                   # pluginval (strictness 5) + auval
cmake --build build --target AvocadoOverbridgeProbe && build/AvocadoOverbridgeProbe_artefacts/Release/obprobe
xcrun swiftc -O tools/panelrender/main.swift -o build/panelrender \
  && build/panelrender "build/AvocadoRytm_artefacts/Release/VST3/Avocado Rytm.vst3/Contents/MacOS/libAvocadoRytmUI.dylib" /tmp/render
```

Requirements: Command Line Tools (no Xcode needed), CMake ≥ 3.22, Ninja, Swift 6.4, JUCE 9.0.4, the monitor sources and
the Octatrack Slicer repo (`~/Music/Music Production/Hardware/Octatrack Slicer`). Identifiers: manufacturer `Avoc`,
plug-in `AvRy`, bundle `com.avocado.rytm`. Bundles are ad-hoc signed.

## In Ableton Live

1. Preferences → Plug-Ins → Rescan (⌥-click for a full rescan). Avocado Rytm appears under Avocado as a VST3 and an AU instrument.
2. Drop it on a MIDI track. It makes no sound: audio from the Rytm comes through USB audio (`CUE` on the panel, or
   Overbridge). The track's MIDI reaches the panel (note-ons flash the pad, everything is forwarded to the Rytm's USB
   MIDI port) and is passed through.
3. **Pads, keys, knobs, SOUND pages, SCNE / PERF, REC, MIXR, keyboard control:** as in Rytm.app. Keys count while the
   plug-in window is the key window and the panel's `KBD` capture is on; ⌘ shortcuts always work.
4. **MIDI out:** every note / CC / NRPN the panel sends to the Rytm is also emitted on the plug-in's MIDI output, so another
   MIDI track can take "Avocado Rytm" as its input (MIDI From → the track → the plug-in) to record what you play, or to
   drive the Rytm through Overbridge instead of USB MIDI. With no USB port present, the host output carries it alone.
5. **SYNC** (footer key): the panel's clock BPM follows Live's tempo and the Rytm gets MIDI Start / Stop with Live's
   transport. Leave the panel's own `CLOCK OUT` off when the Rytm is already clocked by Overbridge or by Live's MIDI sync.
6. **Automation:** 13 levels (BD…CB, FX) and 12 mutes. They are the mixer's CC 95 / CC 94; a fader move or a mute on the
   panel (or reported by the machine) updates the parameter, and automation reaches the machine when its port is present.
7. **State:** the Live set and presets store the parameters plus the panel's own settings (finish, pad mode, SOUND page,
   keyboard preset and capture, clock, SYNC, performance mode, open view). The panel keeps running while the window is closed.
8. **Resizing:** drag the window corner; the panel scales at its aspect ratio (vector + text, never blurred). Switching
   PADS / SOUND / REC / MIXR changes the height like the app's popover.
9. **Device status:** the virtual screen (RYTM OFFLINE → … → ONLINE) and the "Machine:" line are the app's; Refresh looks
   for the USB audio / MIDI again.
10. **SETTINGS → PERFORMANCE** (bottom row): ECO | BALANCED | FULL choose how often the panel redraws; a leaf marks ECO.
    Audio, MIDI, automation, SYNC and the machine link are identical in every mode, and with the window closed the panel
    draws nothing whatever the mode. Numbers and the tier table: `docs/PERFORMANCE_MODE.md`.

Auto CUE is never forced on inside a host (it is in the app); turn `CUE` on by hand to monitor USB audio from the plug-in.
Settings live in the `local.monitor.rytm` domain, shared with Rytm.app, never in Live's preferences.

## What is verified and what is not

- Verified here (2026-10-31): VST3 passes pluginval strictness 5 (open, editor, processing at 44.1/48/96 kHz, state,
  automation, threading); AU passes `auval`; the full panel renders through the bridge at 1×, 0.5× and 1.5×; the state
  JSON round-trips; the app still builds and self-tests.
- Not yet verified: loading in Ableton Live 12 itself (Live was running during the build; rescan and try), and anything
  with the physical Rytm (it was not connected). Hardware checks to do first: pad → sound, mutes, SYNC Start/Stop,
  host MIDI out into another track, keyboard capture in Live's plug-in window.
- Overbridge: see `docs/OVERBRIDGE.md`. This plug-in does not stream audio, record stems or do Total Recall; the official
  Overbridge plug-in stays the tool for that and runs next to this one.
