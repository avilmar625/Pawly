#!/bin/bash
set -euo pipefail
cd "$PAWLY_STORE_ROOT"
work="$PAWLY_STORE_TEMP"
read -r -a languages <<< "$PAWLY_STORE_LANGS"
filters=()
for lang in "${languages[@]}"; do
  filters+=("-only-testing:PawlyUITests/PawlyPetNavigationUITests/testAppStore_$lang")
done
sim=""
cleanup_device() {
  if [ -n "$sim" ]; then
    xcrun simctl shutdown "$sim" >/dev/null 2>&1 || true
    xcrun simctl delete "$sim"
    sim=""
  fi
}
trap cleanup_device EXIT
build=(-project ios/Pawly.xcodeproj -scheme Pawly -configuration Debug
       -derivedDataPath "${PAWLY_STORE_DERIVED_DATA:-$PAWLY_STORE_ROOT/build/StoreDerivedData}"
       -parallel-testing-enabled NO PAWLY_SCREENSHOT_FLAG=PAWLY_STORE_SCREENSHOTS)
if [ -n "${PAWLY_STORE_PACKAGES:-}" ]; then
  build+=(-clonedSourcePackagesDirPath "$PAWLY_STORE_PACKAGES")
fi
devices=(iphone ipad)
if [ "${PAWLY_STORE_IPAD_ONLY:-0}" = 1 ]; then devices=(ipad); fi
for device in "${devices[@]}"; do
  if [ "$device" = iphone ]; then
    model=iPhone-16-Pro-Max
  else
    model=iPad-Pro-13-inch-M4-8GB
  fi
  sim=$(xcrun simctl create "Pawly Store $device" "com.apple.CoreSimulator.SimDeviceType.$model")
  xcrun simctl bootstatus "$sim" -b
  xcrun simctl status_bar "$sim" override --time 09:41 --batteryState charged --batteryLevel 100
  result="$work/$device.xcresult"
  xcodebuild "${build[@]}" -destination "id=$sim" -resultBundlePath "$result" "${filters[@]}" test
  xcrun xcresulttool export attachments --path "$result" --output-path "$work/$device"
  python3 ios/Tests/export-store.py "$work/$device" "$PAWLY_STORE_OUTPUT" "$device" "${languages[@]}"
  cleanup_device
done
