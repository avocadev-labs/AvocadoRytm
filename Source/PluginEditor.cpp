#include "PluginEditor.h"

namespace
{
constexpr int kMinimumWidth = 360;
constexpr int kMaximumWidth = 2880;
// GREY finish panel base (#909195): shows for the instant before the panel view covers the window.
const juce::Colour kPanelGrey{0xff909195};
} // namespace

AvocadoRytmEditor::AvocadoRytmEditor(AvocadoRytmProcessor& owner) : AudioProcessorEditor(owner), processor(owner)
{
    auto* panel = processor.panel();
    avocado_rytm_native_size(panel, &nativeWidth, &nativeHeight);
    panelView.setView(avocado_rytm_view(panel));
    addAndMakeVisible(panelView);

    const int savedWidth = processor.editorWidth;
    setResizable(true, true);
    const double ratio = nativeWidth / nativeHeight;
    setResizeLimits(kMinimumWidth, juce::roundToInt(kMinimumWidth / ratio), kMaximumWidth, juce::roundToInt(kMaximumWidth / ratio));
    getConstrainer()->setFixedAspectRatio(ratio);
    const int width = savedWidth > 0 ? savedWidth : juce::roundToInt(nativeWidth);
    constructed = true;
    setSize(width, juce::roundToInt(width / ratio));

    processor.onPanelSizeChanged = [this](double width, double height) { nativeSizeChanged(width, height); };
}

AvocadoRytmEditor::~AvocadoRytmEditor()
{
    processor.onPanelSizeChanged = nullptr;
    panelView.setView(nullptr);
}

void AvocadoRytmEditor::paint(juce::Graphics& g) { g.fillAll(kPanelGrey); }

void AvocadoRytmEditor::resized()
{
    panelView.setBounds(getLocalBounds());
    // setResizeLimits in the constructor first constrains the empty editor to its minimum; that is not a user choice.
    if (constructed)
        processor.editorWidth = getWidth();
}

/// Keeps the current width and gives the window the panel's new height at that scale.
void AvocadoRytmEditor::nativeSizeChanged(double width, double height)
{
    if (width <= 0 || height <= 0)
        return;
    nativeWidth = width;
    nativeHeight = height;
    const double ratio = width / height;
    setResizeLimits(kMinimumWidth, juce::roundToInt(kMinimumWidth / ratio), kMaximumWidth, juce::roundToInt(kMaximumWidth / ratio));
    getConstrainer()->setFixedAspectRatio(ratio);
    setSize(getWidth(), juce::roundToInt(getWidth() / ratio));
}
