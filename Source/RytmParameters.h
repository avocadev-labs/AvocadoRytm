#pragma once

#include <juce_audio_processors/juce_audio_processors.h>

#include <array>
#include <string_view>

// Host-automatable parameters: the kit levels and mutes the panel's MIXER view edits (CC 95 / CC 94 per track).
// Everything else on the panel (pads, SOUND pages, scenes, performance macros) is driven from the UI and MIDI.
namespace avocado::rytm
{
inline constexpr int kTrackCount = 12;
/// Levels: 12 tracks + the FX track.
inline constexpr int kLevelCount = 13;
inline constexpr int kLevelDefault = 100;
inline constexpr std::array<std::string_view, kLevelCount> kLevelNames{"BD", "SD", "RS", "CP", "BT", "LT", "MT",
                                                                       "HT", "CH", "OH", "CY", "CB", "FX"};

juce::String levelParameterID(int index);
juce::String muteParameterID(int track);

/// All parameters, in a layout for an AudioProcessorValueTreeState.
juce::AudioProcessorValueTreeState::ParameterLayout createParameterLayout();
} // namespace avocado::rytm
