#pragma once

#include <juce_gui_extra/juce_gui_extra.h>

#include "PluginProcessor.h"

/// The plug-in window: the Swift panel view, scaled to the window at the panel's own aspect ratio. Resizing keeps the
/// ratio; a view switch on the panel (PADS → SOUND…) changes the ratio and the window height follows.
class AvocadoRytmEditor final : public juce::AudioProcessorEditor
{
public:
    explicit AvocadoRytmEditor(AvocadoRytmProcessor& processor);
    ~AvocadoRytmEditor() override;

    void paint(juce::Graphics& g) override;
    void resized() override;

private:
    void nativeSizeChanged(double width, double height);

    AvocadoRytmProcessor& processor;
    juce::NSViewComponent panelView;
    double nativeWidth = 720;
    double nativeHeight = 600;
    bool constructed = false;

    JUCE_DECLARE_NON_COPYABLE_WITH_LEAK_DETECTOR(AvocadoRytmEditor)
};
