#include "PluginProcessor.h"

#include "PluginEditor.h"

using namespace avocado::rytm;

namespace
{
constexpr int kTimerHz = 20;
constexpr int kStateVersion = 1;
const juce::Identifier kRootType{"AvocadoRytm"};
const juce::Identifier kVersionProperty{"version"};
const juce::Identifier kPanelProperty{"panel"};
} // namespace

AvocadoRytmProcessor::AvocadoRytmProcessor()
    : AudioProcessor(BusesProperties().withOutput("Output", juce::AudioChannelSet::stereo(), true)),
      parameters(*this, nullptr, "PARAMETERS", createParameterLayout())
{
    for (int index = 0; index < kLevelCount; ++index)
    {
        const auto id = levelParameterID(index);
        levelParameters[static_cast<size_t>(index)] = dynamic_cast<juce::AudioParameterInt*>(parameters.getParameter(id));
        panelLevels[static_cast<size_t>(index)] = kLevelDefault;
        parameters.addParameterListener(id, this);
    }
    for (int track = 0; track < kTrackCount; ++track)
    {
        const auto id = muteParameterID(track);
        muteParameters[static_cast<size_t>(track)] = dynamic_cast<juce::AudioParameterBool*>(parameters.getParameter(id));
        parameters.addParameterListener(id, this);
    }
    startTimerHz(kTimerHz);
}

AvocadoRytmProcessor::~AvocadoRytmProcessor()
{
    stopTimer();
    for (int index = 0; index < kLevelCount; ++index)
        parameters.removeParameterListener(levelParameterID(index), this);
    for (int track = 0; track < kTrackCount; ++track)
        parameters.removeParameterListener(muteParameterID(track), this);
    if (panel_ != nullptr)
        avocado_rytm_destroy(panel_);
}

// MARK: - Panel

AvocadoRytmPanel* AvocadoRytmProcessor::panel()
{
    JUCE_ASSERT_MESSAGE_THREAD
    if (panel_ == nullptr)
    {
        panel_ = avocado_rytm_create(this, &AvocadoRytmProcessor::panelSizeChanged, &AvocadoRytmProcessor::panelMidiOut);
        applyPendingPanelState();
    }
    return panel_;
}

void AvocadoRytmProcessor::panelSizeChanged(void* context, double width, double height)
{
    auto& self = *static_cast<AvocadoRytmProcessor*>(context);
    if (self.onPanelSizeChanged)
        self.onPanelSizeChanged(width, height);
}

void AvocadoRytmProcessor::panelMidiOut(void* context, const uint8_t* bytes, int32_t count)
{
    static_cast<AvocadoRytmProcessor*>(context)->pushOutgoingMidi(bytes, count);
}

/// The panel may hand over several messages in one array (an NRPN is four CCs); each becomes its own event.
void AvocadoRytmProcessor::pushOutgoingMidi(const uint8_t* bytes, int count)
{
    int position = 0;
    while (position < count)
    {
        const auto status = bytes[position];
        if (status < 0x80 || status >= 0xF0)
            return;
        const auto length = juce::MidiMessage::getMessageLengthFromFirstByte(status);
        if (position + length > count || toHostFifo.getFreeSpace() < 1)
            return;
        const auto scope = toHostFifo.write(1);
        auto& event = toHostEvents[static_cast<size_t>(scope.startIndex1)];
        event.size = static_cast<uint8_t>(length);
        for (int i = 0; i < length; ++i)
            event.bytes[static_cast<size_t>(i)] = bytes[position + i];
        position += length;
    }
}

// MARK: - Timer (message thread)

void AvocadoRytmProcessor::timerCallback()
{
    auto* current = panel();
    if (current == nullptr)
        return;
    if (panelStateDirty)
        applyPendingPanelState();
    pushParametersToPanel();
    pullParametersFromPanel();
    forwardIncomingMidi();
    avocado_rytm_host_transport(current, hostBPM.load(), hostPlaying.load() ? 1 : 0, hostValid.load() ? 1 : 0);
}

void AvocadoRytmProcessor::applyPendingPanelState()
{
    panelStateDirty = false;
    if (panel_ != nullptr && pendingPanelState.isNotEmpty())
        avocado_rytm_apply_state(panel_, pendingPanelState.toRawUTF8());
}

void AvocadoRytmProcessor::parameterChanged(const juce::String& parameterID, float)
{
    if (updatingFromPanel)
        return;
    for (int index = 0; index < kLevelCount; ++index)
        if (parameterID == levelParameterID(index))
            levelDirty[static_cast<size_t>(index)] = true;
    for (int track = 0; track < kTrackCount; ++track)
        if (parameterID == muteParameterID(track))
            muteDirty[static_cast<size_t>(track)] = true;
}

/// Host → panel: automation and recalled values reach the mixer (and the Rytm, when its MIDI port is present).
void AvocadoRytmProcessor::pushParametersToPanel()
{
    for (int index = 0; index < kLevelCount; ++index)
    {
        auto& dirty = levelDirty[static_cast<size_t>(index)];
        if (!dirty.exchange(false))
            continue;
        const int value = levelParameters[static_cast<size_t>(index)]->get();
        panelLevels[static_cast<size_t>(index)] = value;
        if (avocado_rytm_level(panel_, index) != value)
            avocado_rytm_set_level(panel_, index, value);
    }
    for (int track = 0; track < kTrackCount; ++track)
    {
        auto& dirty = muteDirty[static_cast<size_t>(track)];
        if (!dirty.exchange(false))
            continue;
        const bool muted = muteParameters[static_cast<size_t>(track)]->get();
        panelMutes[static_cast<size_t>(track)] = muted;
        if ((avocado_rytm_mute(panel_, track) != 0) != muted)
            avocado_rytm_set_mute(panel_, track, muted ? 1 : 0);
    }
}

/// Panel → host: a fader move, a pad mute or a kit dump from the Rytm shows up on the host's parameter.
void AvocadoRytmProcessor::pullParametersFromPanel()
{
    const juce::ScopedValueSetter<bool> guard(updatingFromPanel, true);
    for (int index = 0; index < kLevelCount; ++index)
    {
        const int value = avocado_rytm_level(panel_, index);
        auto& known = panelLevels[static_cast<size_t>(index)];
        if (value == known)
            continue;
        known = value;
        *levelParameters[static_cast<size_t>(index)] = value;
    }
    for (int track = 0; track < kTrackCount; ++track)
    {
        const bool muted = avocado_rytm_mute(panel_, track) != 0;
        auto& known = panelMutes[static_cast<size_t>(track)];
        if (muted == known)
            continue;
        known = muted;
        *muteParameters[static_cast<size_t>(track)] = muted;
    }
}

void AvocadoRytmProcessor::forwardIncomingMidi()
{
    while (fromHostFifo.getNumReady() > 0)
    {
        const auto scope = fromHostFifo.read(1);
        const auto& event = fromHostEvents[static_cast<size_t>(scope.startIndex1)];
        avocado_rytm_host_midi(panel_, event.bytes.data(), event.size);
    }
}

// MARK: - Audio thread

void AvocadoRytmProcessor::prepareToPlay(double, int) {}

bool AvocadoRytmProcessor::isBusesLayoutSupported(const BusesLayout& layouts) const
{
    const auto& output = layouts.getMainOutputChannelSet();
    return output == juce::AudioChannelSet::stereo() || output == juce::AudioChannelSet::mono() || output.isDisabled();
}

void AvocadoRytmProcessor::processBlock(juce::AudioBuffer<float>& buffer, juce::MidiBuffer& midi)
{
    juce::ScopedNoDenormals noDenormals;
    buffer.clear();

    if (auto* playHead = getPlayHead())
    {
        if (const auto position = playHead->getPosition())
        {
            if (const auto bpm = position->getBpm())
                hostBPM.store(*bpm);
            hostPlaying.store(position->getIsPlaying());
            hostValid.store(true);
        }
        else
        {
            hostValid.store(false);
        }
    }
    else
    {
        hostValid.store(false);
    }

    // Host → panel: channel-voice messages only; they also stay in the buffer as the plug-in's MIDI thru.
    for (const auto metadata : midi)
    {
        const auto message = metadata.getMessage();
        const int size = message.getRawDataSize();
        if (size < 1 || size > 3 || message.getRawData()[0] >= 0xF0 || fromHostFifo.getFreeSpace() < 1)
            continue;
        const auto scope = fromHostFifo.write(1);
        auto& event = fromHostEvents[static_cast<size_t>(scope.startIndex1)];
        event.size = static_cast<uint8_t>(size);
        for (int i = 0; i < size; ++i)
            event.bytes[static_cast<size_t>(i)] = message.getRawData()[i];
    }

    // Panel → host: everything the panel sent since the last block, at the start of this one.
    while (toHostFifo.getNumReady() > 0)
    {
        const auto scope = toHostFifo.read(1);
        const auto& event = toHostEvents[static_cast<size_t>(scope.startIndex1)];
        midi.addEvent(event.bytes.data(), event.size, 0);
    }
}

// MARK: - State

void AvocadoRytmProcessor::getStateInformation(juce::MemoryBlock& destData)
{
    juce::ValueTree root(kRootType);
    root.setProperty(kVersionProperty, kStateVersion, nullptr);
    root.appendChild(parameters.copyState(), nullptr);
    juce::String panelState = pendingPanelState;
    if (panel_ != nullptr && juce::MessageManager::getInstance()->isThisTheMessageThread())
    {
        if (auto* json = avocado_rytm_copy_state(panel_))
        {
            panelState = juce::String::fromUTF8(json);
            avocado_rytm_free(json);
        }
    }
    root.setProperty(kPanelProperty, panelState, nullptr);
    if (const auto xml = root.createXml())
        copyXmlToBinary(*xml, destData);
}

void AvocadoRytmProcessor::setStateInformation(const void* data, int sizeInBytes)
{
    const auto xml = getXmlFromBinary(data, sizeInBytes);
    if (xml == nullptr)
        return;
    const auto root = juce::ValueTree::fromXml(*xml);
    if (!root.hasType(kRootType))
        return;
    const auto parameterState = root.getChildWithName(parameters.state.getType());
    if (parameterState.isValid())
        parameters.replaceState(parameterState);
    pendingPanelState = root.getProperty(kPanelProperty).toString();
    panelStateDirty = pendingPanelState.isNotEmpty();
}

juce::AudioProcessorEditor* AvocadoRytmProcessor::createEditor() { return new AvocadoRytmEditor(*this); }

juce::AudioProcessor* JUCE_CALLTYPE createPluginFilter() { return new AvocadoRytmProcessor(); }
