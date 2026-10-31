#pragma once

// C surface of libAvocadoRytmUI.dylib (Swift/AvocadoRytmBridge.swift): one Analog Rytm panel per handle, the same
// `LaneControls` Rytm.app shows in its popover. Every call runs on the main thread. Strings returned as char* are
// released with avocado_rytm_free.

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct AvocadoRytmPanel AvocadoRytmPanel;

/// The panel's native size changed (view switch); the host keeps its window at the same aspect ratio.
typedef void (*AvocadoRytmSizeCallback)(void* context, double width, double height);
/// A channel-voice MIDI message the panel sent to the Rytm (or would have, with no USB port), for the host's MIDI out.
typedef void (*AvocadoRytmMidiCallback)(void* context, const uint8_t* bytes, int32_t count);

AvocadoRytmPanel* avocado_rytm_create(void* context, AvocadoRytmSizeCallback sizeChanged, AvocadoRytmMidiCallback midiOut);
void avocado_rytm_destroy(AvocadoRytmPanel* panel);

/// NSView* that draws the whole panel scaled to its frame (aspect kept, panel colour in any margin).
void* avocado_rytm_view(AvocadoRytmPanel* panel);
void avocado_rytm_native_size(AvocadoRytmPanel* panel, double* width, double* height);

/// Everything the panel remembers (finish, pad mode, SOUND page, keyboard preset, clock, SYNC…) as JSON.
char* avocado_rytm_copy_state(AvocadoRytmPanel* panel);
void avocado_rytm_apply_state(AvocadoRytmPanel* panel, const char* json);
void avocado_rytm_free(char* text);

/// Host tempo and transport; followed only while the panel's SYNC key is on. `valid` = 0 when the host gave no position.
void avocado_rytm_host_transport(AvocadoRytmPanel* panel, double bpm, int32_t playing, int32_t valid);
/// MIDI from the host's track: note-ons flash the matching pad, everything is forwarded to the Rytm over USB (never mirrored back).
void avocado_rytm_host_midi(AvocadoRytmPanel* panel, const uint8_t* bytes, int32_t count);
/// 1 while the Rytm's MIDI port is present.
int32_t avocado_rytm_device_connected(AvocadoRytmPanel* panel);

/// Kit levels (index 0–11 = tracks, 12 = FX) and track mutes as the mixer knows them; the setters send CC 95 / CC 94.
void avocado_rytm_set_level(AvocadoRytmPanel* panel, int32_t index, int32_t value);
int32_t avocado_rytm_level(AvocadoRytmPanel* panel, int32_t index);
void avocado_rytm_set_mute(AvocadoRytmPanel* panel, int32_t track, int32_t muted);
int32_t avocado_rytm_mute(AvocadoRytmPanel* panel, int32_t track);

#ifdef __cplusplus
}
#endif
