#!/bin/bash
# Manual, local-only screenshot run. Debug on two disposable simulators.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
cd "$root"
export PAWLY_STORE_ROOT="$root"
export PAWLY_STORE_TEMP
PAWLY_STORE_TEMP=$(mktemp -d)
trap 'rm -rf "$PAWLY_STORE_TEMP"' EXIT
export PAWLY_STORE_OUTPUT="$root/build/AppStore-$(date +%Y%m%d-%H%M%S)"
if [ "$#" -eq 0 ]; then set -- es en; fi
if [ "$1" = all ]; then set -- es en ca de eu fr pt; fi
for lang in "$@"; do
  case "$lang" in es|en|ca|de|eu|fr|pt) ;; *) echo "Unsupported language: $lang" >&2; exit 2 ;; esac
done
export PAWLY_STORE_LANGS="$*"
xcodegen generate --spec ios/project.yml
# Keep Firebase logs away from tracked workspace files.
cp firebase.ios-tests.json firestore.rules "$PAWLY_STORE_TEMP/"
cd "$PAWLY_STORE_TEMP"
firebase emulators:exec --config firebase.ios-tests.json --only auth,firestore --project demo-pawly \
  'bash "$PAWLY_STORE_ROOT/ios/Tests/capture-store-devices.sh"'
echo "$PAWLY_STORE_OUTPUT"
