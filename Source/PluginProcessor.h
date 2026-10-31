#pragma once

#include <juce_audio_processors/juce_audio_processors.h>

#include "RytmBridge.h"
#include "RytmParameters.h"

#include <array>
#include <atomic>
#include <functional>

/// Avocado Rytm: the monitor's Analog Rytm MKII panel as an instrument plug-in. No audio is produced (the output stays
/// silent); the plug-in talks to the Rytm over USB MIDI like Rytm.app, mirrors what it sends to the host's MIDI out,
/// follows the host's tempo and transport on request, and exposes the kit levels and mutes as automatable parameters.
class AvocadoRytmProcessor final : public juce::AudioProcessor,
                                   private juce::Timer,
                                   private juce::AudioProcessorValueTreeState::Listener
{
public:
    AvocadoRytmProcessor();
    ~AvocadoRytmProcessor() override;

    void prepareToPlay(double sampleRate, int samplesPerBlock) override;
    void releaseResources() override {}
    bool isBusesLayoutSupported(const BusesLayout& layouts) const override;
    void processBlock(juce::AudioBuffer<float>& buffer, juce::MidiBuffer& midi) override;

    juce::AudioProcessorEditor* createEditor() override;
    bool hasEditor() const override { return true; }

    const juce::String getName() const override { return JucePlugin_Name; }
    bool acceptsMidi() const override { return true; }
    bool producesMidi() const override { return true; }
    bool isMidiEffect() const override { return false; }
    double getTailLengthSeconds() const override { return 0.0; }

    int getNumPrograms() override { return 1; }
    int getCurrentProgram() override { return 0; }
    void setCurrentProgram(int) override {}
    const juce::String getProgramName(int) override { return {}; }
    void changeProgramName(int, const juce::String&) override {}

    void getStateInformation(juce::MemoryBlock& destData) override;
    void setStateInformation(const void* data, int sizeInBytes) override;

    /// The Swift panel. Made on the message thread on first use and kept while the plug-in lives, so MIDI, clock,
    /// mutes and the keyboard state survive closing the window, like the app's popover. Message thread only.
    AvocadoRytmPanel* panel();
    /// Editor hook: the panel's native size changed (view switch).
    std::function<void(double width, double height)> onPanelSizeChanged;
    /// Editor width the user last chose, so reopening the window keeps the scale.
    int editorWidth = 0;

private:
    struct MidiEvent
    {
        std::array<uint8_t, 3> bytes{};
        uint8_t size = 0;
    };
    static constexpr int kFifoSize = 512;

    void timerCallback() override;
    void parameterChanged(const juce::String& parameterID, float newValue) override;

    void applyPendingPanelState();
    void pushParametersToPanel();
    void pullParametersFromPanel();
    void forwardIncomingMidi();
    void pushOutgoingMidi(const uint8_t* bytes, int count);

    static void panelSizeChanged(void* context, double width, double height);
    static void panelMidiOut(void* context, const uint8_t* bytes, int32_t count);

    juce::AudioProcessorValueTreeState parameters;
    std::array<juce::AudioParameterInt*, avocado::rytm::kLevelCount> levelParameters{};
    std::array<juce::AudioParameterBool*, avocado::rytm::kTrackCount> muteParameters{};
    std::array<std::atomic<bool>, avocado::rytm::kLevelCount> levelDirty{};
    std::array<std::atomic<bool>, avocado::rytm::kTrackCount> muteDirty{};
    std::array<int, avocado::rytm::kLevelCount> panelLevels{};
    std::array<bool, avocado::rytm::kTrackCount> panelMutes{};
    bool updatingFromPanel = false;

    AvocadoRytmPanel* panel_ = nullptr;
    juce::String pendingPanelState;
    bool panelStateDirty = false;

    std::atomic<double> hostBPM{120.0};
    std::atomic<bool> hostPlaying{false};
    std::atomic<bool> hostValid{false};

    juce::AbstractFifo toHostFifo{kFifoSize};
    std::array<MidiEvent, kFifoSize> toHostEvents{};
    juce::AbstractFifo fromHostFifo{kFifoSize};
    std::array<MidiEvent, kFifoSize> fromHostEvents{};

    JUCE_DECLARE_NON_COPYABLE_WITH_LEAK_DETECTOR(AvocadoRytmProcessor)
};
