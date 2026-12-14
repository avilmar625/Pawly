#!/bin/bash
set -euo pipefail

# New UI tests go to the main suite unless explicitly balanced into the other shard.
nav=PawlyUITests/PawlyPetNavigationUITests
flows=(testHomePhotoReturnsToToday testReopenDiaryWithMixedMedia
       testHealthLogSaveReturnsToHealth testAddPet testSaveReminder testPublishPhoto testSendChatMessage testBackupAndRestore
       testQueueAccountDeletion testLostMapAcceptsCoordinatesWithoutAddressOrLocationPermission
       testSwitchPetInCalendarAndChangeLanguageWithoutLosingSelection)
filters=()
case "$SUITE" in
  unit) filters=(-only-testing:PawlyIntegrationTests) ;;
  navigation)
    filters=(-only-testing:PawlyUITests)
    for name in "${flows[@]}"; do filters+=("-skip-testing:$nav/$name"); done ;;
  flows)
    for name in "${flows[@]}"; do filters+=("-only-testing:$nav/$name"); done ;;
  smoke)
    filters=(-only-testing:PawlyUITests/PawlyAuthenticationUITests)
    for name in "${flows[@]}" testMainNavigationAdaptsToDevice testLargeTypeSettingsInDarkMode testLargeTypeExplore; do
      filters+=("-only-testing:$nav/$name")
    done ;;
  *) exit 2 ;;
esac
xcodebuild -project ios/Pawly.xcodeproj -scheme Pawly \
  -destination "platform=iOS Simulator,id=$PAWLY_SIMULATOR_ID" -derivedDataPath build \
  -parallel-testing-enabled NO -enableCodeCoverage YES -resultBundlePath "$RUNNER_TEMP/PawlyTests.xcresult" \
  "${filters[@]}" test-without-building
