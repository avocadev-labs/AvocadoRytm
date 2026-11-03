# Avocado Rytm

The Analog Rytm MKII panel of the USB Instrument Monitor as a native plug-in (VST3, Audio Unit, Standalone) for
Ableton Live 12 on Apple Silicon. The editor hosts the monitor's own Swift AppKit panel, compiled into
`libAvocadoRytmUI.dylib`; JUCE 9 provides the processor (levels/mutes as parameters, host tempo/transport, MIDI in/out).

**Status:** milestone 1 built, pluginval and auval pass. Not yet verified in Live or with the Rytm connected.
The full work is on branch `rytm-sections-state` (the default `main` holds only the first commit); nothing is merged yet.

## Build and install

    cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release
    cmake --build build
    scripts/install.sh        # VST3, AU and ~/Applications/Avocado Rytm.app, ad-hoc signed
    scripts/validate.sh       # pluginval

## Requirements

- macOS on Apple Silicon, Command Line Tools (clang, swiftc), CMake, Ninja.
- JUCE 9.0.4 at `~/Developer/JUCE` (override with `-DJUCE_DIR=`).
- The monitor's Swift sources at `~/Documents/ChatGPT/SNAPS חלונות/Deluge USB Monitor` (not in this repo).
- Analog Rytm MKII over USB for real use; Overbridge, if used, runs side by side (`docs/OVERBRIDGE.md`).
