# Builds the monitor's Swift Rytm panel (the code Rytm.app runs) plus the plug-in bridge into libAvocadoRytmUI.dylib.
# The sources stay where the app keeps them; nothing is copied or forked. Override the paths with -D when they move.
set(RYTM_MONITOR_DIR "$ENV{HOME}/Documents/ChatGPT/SNAPS חלונות/Deluge USB Monitor"
    CACHE PATH "USB Instrument Monitor sources (the Rytm panel)")
set(SLICER_CORE_DIR "$ENV{HOME}/Music/Music Production/Hardware/Octatrack Slicer/Sources/Core"
    CACHE PATH "Octatrack Slicer core (the SOUND view's chain exporter)")

foreach(required_dir RYTM_MONITOR_DIR SLICER_CORE_DIR)
    if(NOT EXISTS "${${required_dir}}")
        message(FATAL_ERROR "${required_dir} not found at ${${required_dir}}. Pass -D${required_dir}=<path>.")
    endif()
endforeach()

# Every panel source except the app's entry point (MonitorMain.swift: command-line tools, self-test, NSApplication).
file(GLOB RYTM_PANEL_SOURCES CONFIGURE_DEPENDS "${RYTM_MONITOR_DIR}/*.swift")
list(FILTER RYTM_PANEL_SOURCES EXCLUDE REGEX "/MonitorMain\\.swift$")

set(SLICER_SOURCES)
foreach(unit WAV Slices OTFile Resampler OctatrackExport Onsets)
    list(APPEND SLICER_SOURCES "${SLICER_CORE_DIR}/${unit}.swift")
endforeach()

# libanalogrytm (MIT): the Rytm kit / settings / global dump codecs the mixer uses, as in the app's build.sh.
file(GLOB RYTM_SDK_SOURCES "${RYTM_MONITOR_DIR}/SDK/*.c")
add_library(avocado_rytm_sdk STATIC ${RYTM_SDK_SOURCES})
set_target_properties(avocado_rytm_sdk PROPERTIES C_STANDARD 11)
target_compile_options(avocado_rytm_sdk PRIVATE -O2 -w)

set(AVOCADO_RYTM_BRIDGE_SOURCES "${CMAKE_CURRENT_SOURCE_DIR}/Swift/AvocadoRytmBridge.swift")
set(AVOCADO_RYTM_UI_DYLIB "${CMAKE_BINARY_DIR}/libAvocadoRytmUI.dylib")

add_custom_command(OUTPUT "${AVOCADO_RYTM_UI_DYLIB}"
    COMMAND xcrun swiftc -O -module-name AvocadoRytmUI -emit-library -o "${AVOCADO_RYTM_UI_DYLIB}"
            -target arm64-apple-macosx13.0
            -import-objc-header "${RYTM_MONITOR_DIR}/RytmBridge.h"
            -Xlinker -install_name -Xlinker "@loader_path/libAvocadoRytmUI.dylib"
            -framework Cocoa -framework AVFoundation -framework AudioToolbox
            -framework CoreMIDI -framework CoreAudio -framework Accelerate
            -module-cache-path "${CMAKE_BINARY_DIR}/swift-module-cache"
            -suppress-warnings
            ${RYTM_PANEL_SOURCES} ${SLICER_SOURCES} ${AVOCADO_RYTM_BRIDGE_SOURCES}
            "$<TARGET_FILE:avocado_rytm_sdk>"
    DEPENDS ${RYTM_PANEL_SOURCES} ${SLICER_SOURCES} ${AVOCADO_RYTM_BRIDGE_SOURCES}
            avocado_rytm_sdk "${RYTM_MONITOR_DIR}/RytmBridge.h"
    COMMENT "Compiling the Rytm panel (Swift) into libAvocadoRytmUI.dylib"
    VERBATIM)

add_custom_target(AvocadoRytmUI DEPENDS "${AVOCADO_RYTM_UI_DYLIB}")
