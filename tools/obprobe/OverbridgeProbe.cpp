// Overbridge hosting probe: loads Elektron's official "Analog Rytm" plug-in through JUCE's plug-in hosting the way
// Avocado Rytm would if it embedded it, and reports what a host sees: description, buses, parameters, whether an
// editor can be made, whether the audio callback runs cleanly, and a state round trip. Read-only; it never changes
// the machine. Usage: obprobe [path-to-plugin] [seconds-to-run]   (default: the VST3 in /Library/Audio/Plug-Ins)

#include <juce_audio_processors/juce_audio_processors.h>
#include <juce_events/juce_events.h>
#include <juce_gui_extra/juce_gui_extra.h>

#include <cmath>
#include <iostream>

namespace
{
void say(const juce::String& text) { std::cout << text << std::endl; }

juce::String busSummary(juce::AudioProcessor& processor, bool input)
{
    juce::StringArray lines;
    for (int bus = 0; bus < processor.getBusCount(input); ++bus)
    {
        auto* description = processor.getBus(input, bus);
        lines.add(description->getName() + " (" + juce::String(description->getNumberOfChannels()) + " ch"
                  + (description->isEnabled() ? "" : ", disabled") + ")");
    }
    return lines.isEmpty() ? "none" : lines.joinIntoString("; ");
}

/// Processes `blocks` blocks of silence with no MIDI. Returns the peak absolute sample and whether any value was not finite.
std::pair<float, bool> runAudio(juce::AudioProcessor& processor, int blocks, int blockSize)
{
    const int channels = juce::jmax(processor.getTotalNumInputChannels(), processor.getTotalNumOutputChannels(), 1);
    juce::AudioBuffer<float> buffer(channels, blockSize);
    juce::MidiBuffer midi;
    float peak = 0;
    bool broken = false;
    for (int block = 0; block < blocks; ++block)
    {
        buffer.clear();
        midi.clear();
        processor.processBlock(buffer, midi);
        for (int channel = 0; channel < buffer.getNumChannels(); ++channel)
        {
            const auto range = buffer.findMinMax(channel, 0, blockSize);
            peak = juce::jmax(peak, std::abs(range.getStart()), std::abs(range.getEnd()));
            if (!std::isfinite(range.getStart()) || !std::isfinite(range.getEnd()))
                broken = true;
        }
    }
    return {peak, broken};
}
} // namespace

int main(int argc, char** argv)
{
    juce::ScopedJuceInitialiser_GUI initialiser;
    const juce::String path = argc > 1 ? juce::String(argv[1]) : juce::String("/Library/Audio/Plug-Ins/VST3/Elektron/Analog Rytm.vst3");
    const int seconds = argc > 2 ? juce::String(argv[2]).getIntValue() : 3;

    juce::AudioPluginFormatManager manager;
    manager.addFormat(std::make_unique<juce::VST3PluginFormat>());
    manager.addFormat(std::make_unique<juce::AudioUnitPluginFormat>());
    juce::KnownPluginList known;
    juce::OwnedArray<juce::PluginDescription> found;
    for (auto* format : manager.getFormats())
        if (format->fileMightContainThisPluginType(path))
            known.scanAndAddFile(path, true, found, *format);
    if (found.isEmpty())
    {
        say("FAIL: no plug-in at " + path);
        return 1;
    }
    const auto& description = *found[0];
    say("plug-in:      " + description.name + " " + description.version + " by " + description.manufacturerName + " ("
        + description.pluginFormatName + ")");
    say("category:     " + description.category + (description.isInstrument ? " · instrument" : ""));
    say("io (desc):    " + juce::String(description.numInputChannels) + " in / " + juce::String(description.numOutputChannels) + " out");

    juce::String error;
    auto instance = manager.createPluginInstance(description, 48000.0, 512, error);
    if (instance == nullptr)
    {
        say("FAIL: instantiate: " + error);
        return 1;
    }
    say("instantiated: yes");
    say("midi:         in " + juce::String(instance->acceptsMidi() ? "yes" : "no") + " / out "
        + juce::String(instance->producesMidi() ? "yes" : "no"));
    say("input buses:  " + busSummary(*instance, true));
    say("output buses: " + busSummary(*instance, false));
    say("parameters:   " + juce::String(instance->getParameters().size()));
    for (auto* parameter : instance->getParameters())
        if (parameter->getParameterIndex() < 12)
            say("  · " + parameter->getName(64) + " = " + parameter->getCurrentValueAsText());
    say("programs:     " + juce::String(instance->getNumPrograms()));
    say("editor:       " + juce::String(instance->hasEditor() ? "available" : "none"));

    instance->enableAllBuses();
    instance->setPlayConfigDetails(instance->getTotalNumInputChannels(), instance->getTotalNumOutputChannels(), 48000.0, 512);
    instance->prepareToPlay(48000.0, 512);
    say("prepared:     " + juce::String(instance->getTotalNumInputChannels()) + " in / "
        + juce::String(instance->getTotalNumOutputChannels()) + " out @ 48 kHz, 512");

    // Let the plug-in connect to its engine (Overbridge talks to a separate daemon) before measuring.
    juce::MessageManager::getInstance()->runDispatchLoopUntil(seconds * 1000);
    const auto started = juce::Time::getMillisecondCounterHiRes();
    const auto [peak, broken] = runAudio(*instance, 200, 512);
    const auto elapsed = juce::Time::getMillisecondCounterHiRes() - started;
    say("audio:        200 blocks in " + juce::String(elapsed, 1) + " ms, peak " + juce::String(peak, 4)
        + (broken ? " — NON-FINITE SAMPLES" : ""));

    std::unique_ptr<juce::AudioProcessorEditor> editor;
    if (instance->hasEditor())
    {
        editor.reset(instance->createEditorAndMakeActive());
        if (editor != nullptr)
        {
            say("editor made:  " + juce::String(editor->getWidth()) + "×" + juce::String(editor->getHeight())
                + (editor->isResizable() ? " resizable" : " fixed"));
            juce::MessageManager::getInstance()->runDispatchLoopUntil(1000);
        }
        else
        {
            say("editor made:  no (createEditorAndMakeActive returned null)");
        }
    }

    juce::MemoryBlock state;
    instance->getStateInformation(state);
    say("state:        " + juce::String(static_cast<int>(state.getSize())) + " bytes");
    instance->setStateInformation(state.getData(), static_cast<int>(state.getSize()));
    juce::MemoryBlock again;
    instance->getStateInformation(again);
    say("state again:  " + juce::String(static_cast<int>(again.getSize())) + " bytes" + (again == state ? " (identical)" : " (differs)"));

    if (editor != nullptr)
        instance->editorBeingDeleted(editor.get());
    editor.reset();
    instance->releaseResources();
    instance.reset();
    say("released:     yes");
    say("RESULT: the official plug-in instantiates in-process; docs/OVERBRIDGE.md says what that does and does not give.");
    return 0;
}
