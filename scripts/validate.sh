#!/bin/zsh
# Validates the installed bundles the way a host does: pluginval for the VST3 (load, editor, state, automation,
# threading) and Apple's auval for the Audio Unit. Needs the bundles installed (scripts/install.sh).
# PLUGINVAL=/path/to/pluginval overrides the tool location (default: the copy in the job tmp folder, else PATH).
set -uo pipefail
vst3="$HOME/Library/Audio/Plug-Ins/VST3/Avocado Rytm.vst3"
pluginval=${PLUGINVAL:-$(command -v pluginval || true)}
[[ -z "$pluginval" && -x "$HOME/Applications/pluginval.app/Contents/MacOS/pluginval" ]] && pluginval="$HOME/Applications/pluginval.app/Contents/MacOS/pluginval"

result=0
if [[ -n "$pluginval" ]]; then
  echo "== pluginval (strictness ${STRICTNESS:-5}) =="
  "$pluginval" --strictness-level "${STRICTNESS:-5}" --timeout-ms 120000 --validate "$vst3" 2>&1 | tail -n 25
  (( result |= ${pipestatus[1]} ))
else
  echo "pluginval not found: set PLUGINVAL=/path/to/pluginval"; result=1
fi

echo "== auval =="
auval -v aumu AvRy Avoc 2>&1 | tail -n 12
(( result |= ${pipestatus[1]} ))
exit $result
