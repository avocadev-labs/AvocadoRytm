#include "RytmParameters.h"

namespace avocado::rytm
{
juce::String levelParameterID(int index) { return "level_" + juce::String(index + 1); }
juce::String muteParameterID(int track) { return "mute_" + juce::String(track + 1); }

juce::AudioProcessorValueTreeState::ParameterLayout createParameterLayout()
{
    juce::AudioProcessorValueTreeState::ParameterLayout layout;
    for (int index = 0; index < kLevelCount; ++index)
    {
        const auto name = juce::String(kLevelNames[static_cast<size_t>(index)].data()) + " Level";
        layout.add(std::make_unique<juce::AudioParameterInt>(juce::ParameterID{levelParameterID(index), 1}, name, 0, 127,
                                                             kLevelDefault));
    }
    for (int track = 0; track < kTrackCount; ++track)
    {
        const auto name = juce::String(kLevelNames[static_cast<size_t>(track)].data()) + " Mute";
        layout.add(std::make_unique<juce::AudioParameterBool>(juce::ParameterID{muteParameterID(track), 1}, name, false));
    }
    return layout;
}
} // namespace avocado::rytm
