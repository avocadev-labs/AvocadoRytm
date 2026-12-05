cmake_minimum_required(VERSION 3.22)

# Apple Silicon native build. Must precede project().
set(CMAKE_OSX_ARCHITECTURES "arm64" CACHE STRING "" FORCE)
set(CMAKE_OSX_DEPLOYMENT_TARGET "13.0" CACHE STRING "" FORCE)

project(AvocadoRytm VERSION 0.1.0 LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

if(NOT CMAKE_BUILD_TYPE)
    set(CMAKE_BUILD_TYPE Release CACHE STRING "" FORCE)
endif()

# JUCE: the local checkout shared with DorculaFX. Pass -DJUCE_DIR=<path> to override.
set(JUCE_DIR "$ENV{HOME}/Developer/JUCE" CACHE PATH "Path to the JUCE framework")
if(NOT EXISTS "${JUCE_DIR}/CMakeLists.txt")
    message(FATAL_ERROR "JUCE not found at ${JUCE_DIR}. Pass -DJUCE_DIR=<path>.")
endif()
add_subdirectory("${JUCE_DIR}" JUCE EXCLUDE_FROM_ALL)

# The Rytm panel itself: the monitor's Swift sources, compiled unchanged into libAvocadoRytmUI.dylib.
include(cmake/RytmPanelLibrary.cmake)

juce_add_plugin(AvocadoRytm
    PRODUCT_NAME "Avocado Rytm"
    COMPANY_NAME "Avocado"
    BUNDLE_ID "com.avocado.rytm"
    PLUGIN_MANUFACTURER_CODE Avoc
    PLUGIN_CODE AvRy
    FORMATS VST3 AU Standalone
    IS_SYNTH TRUE
    NEEDS_MIDI_INPUT TRUE
    NEEDS_MIDI_OUTPUT TRUE
    IS_MIDI_EFFECT FALSE
    EDITOR_WANTS_KEYBOARD_FOCUS TRUE
    AU_MAIN_TYPE kAudioUnitType_MusicDevice
    VST3_CATEGORIES Instrument External
    # The bundles need libAvocadoRytmUI.dylib copied in first; scripts/install.sh does the copy + signing.
    COPY_PLUGIN_AFTER_BUILD FALSE
    # The manifest helper loads the binary before the dylib is in the bundle; hosts load VST3s without moduleinfo.json.
    VST3_AUTO_MANIFEST FALSE
    MICROPHONE_PERMISSION_ENABLED TRUE
    MICROPHONE_PERMISSION_TEXT "Play selected Analog Rytm USB audio through your Mac output and record Overbridge stems to this Mac. Nothing is uploaded.")

juce_generate_juce_header(AvocadoRytm)

target_sources(AvocadoRytm PRIVATE
    Source/PluginProcessor.cpp
    Source/PluginEditor.cpp
    Source/RytmParameters.cpp)

target_include_directories(AvocadoRytm PRIVATE Source)

target_compile_definitions(AvocadoRytm PUBLIC
    JUCE_WEB_BROWSER=0
    JUCE_USE_CURL=0
    JUCE_VST3_CAN_REPLACE_VST2=0
    JUCE_REPORT_APP_USAGE=0)

target_link_libraries(AvocadoRytm
    PRIVATE
        juce::juce_audio_utils
        juce::juce_gui_extra
        "${AVOCADO_RYTM_UI_DYLIB}"
    PUBLIC
        juce::juce_recommended_config_flags
        juce::juce_recommended_lto_flags
        juce::juce_recommended_warning_flags)

add_dependencies(AvocadoRytm AvocadoRytmUI)

# Every format bundle carries the Swift panel next to its own binary (install_name @loader_path) and the Elektron
# pixel font with its licence under Resources/Fonts (where the panel looks for it), then is re-signed.
foreach(format VST3 AU Standalone)
    set(bundle_target AvocadoRytm_${format})
    if(TARGET ${bundle_target})
        add_custom_command(TARGET ${bundle_target} POST_BUILD
            COMMAND ${CMAKE_COMMAND} -E copy_if_different "${AVOCADO_RYTM_UI_DYLIB}"
                    "$<TARGET_BUNDLE_CONTENT_DIR:${bundle_target}>/MacOS/libAvocadoRytmUI.dylib"
            COMMAND ${CMAKE_COMMAND} -E copy_directory "${CMAKE_CURRENT_SOURCE_DIR}/Fonts"
                    "$<TARGET_BUNDLE_CONTENT_DIR:${bundle_target}>/Resources/Fonts"
            COMMAND codesign --force --deep --sign - "$<TARGET_BUNDLE_DIR:${bundle_target}>"
            COMMENT "Embedding libAvocadoRytmUI.dylib and Fonts in ${bundle_target}"
            VERBATIM)
    endif()
endforeach()

# Overbridge hosting probe (tools/obprobe): built on request with `cmake --build build --target AvocadoOverbridgeProbe`.
option(AVOCADO_BUILD_OVERBRIDGE_PROBE "Configure the Overbridge hosting probe" ON)
if(AVOCADO_BUILD_OVERBRIDGE_PROBE)
    juce_add_console_app(AvocadoOverbridgeProbe PRODUCT_NAME "obprobe")
    target_sources(AvocadoOverbridgeProbe PRIVATE tools/obprobe/OverbridgeProbe.cpp)
    target_compile_definitions(AvocadoOverbridgeProbe PRIVATE
        JUCE_PLUGINHOST_VST3=1
        JUCE_PLUGINHOST_AU=1
        JUCE_MODAL_LOOPS_PERMITTED=1
        JUCE_WEB_BROWSER=0
        JUCE_USE_CURL=0
        JUCE_REPORT_APP_USAGE=0)
    target_link_libraries(AvocadoOverbridgeProbe
        PRIVATE juce::juce_audio_processors juce::juce_audio_utils juce::juce_gui_extra
        PUBLIC juce::juce_recommended_config_flags juce::juce_recommended_warning_flags)
    set_target_properties(AvocadoOverbridgeProbe PROPERTIES EXCLUDE_FROM_ALL TRUE)
endif()
