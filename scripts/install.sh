#!/bin/zsh
# Installs the built Avocado Rytm bundles for the current user and re-signs them (ad hoc).
#   VST3  → ~/Library/Audio/Plug-Ins/VST3/Avocado Rytm.vst3
#   AU    → ~/Library/Audio/Plug-Ins/Components/Avocado Rytm.component
#   App   → ~/Applications/Avocado Rytm.app   (the standalone; Rytm.app in /Applications is untouched)
# Build first: cmake --build build
set -euo pipefail
repo=${0:A:h:h}
artefacts="$repo/build/AvocadoRytm_artefacts"
[[ -d "$artefacts/Release" ]] && artefacts="$artefacts/Release"

install_bundle() {
  local source=$1 target=$2
  [[ -d "$source" ]] || { echo "missing $source (build first)"; return 1; }
  mkdir -p "${target:h}"
  rm -rf "$target"
  cp -R "$source" "$target"
  codesign --force --deep --sign - "$target"
  echo "installed $target"
}

install_bundle "$artefacts/VST3/Avocado Rytm.vst3" "$HOME/Library/Audio/Plug-Ins/VST3/Avocado Rytm.vst3"
install_bundle "$artefacts/AU/Avocado Rytm.component" "$HOME/Library/Audio/Plug-Ins/Components/Avocado Rytm.component"
install_bundle "$artefacts/Standalone/Avocado Rytm.app" "$HOME/Applications/Avocado Rytm.app"

# The AU registry caches components; a reset makes the new build visible without logging out.
killall -9 AudioComponentRegistrar 2>/dev/null || true
echo "Ableton Live: Preferences → Plug-Ins → Rescan (hold ⌥ for a full rescan) to pick up a new VST3."
