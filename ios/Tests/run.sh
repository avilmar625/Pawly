#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
artifacts=$(mktemp -d)
trap 'rm -rf "$artifacts"' EXIT
run_test() {
    local name=$1
    shift
    swiftc -swift-version 6 -strict-concurrency=complete "$@" "Tests/${name}Tests.swift" -o "$artifacts/$name"
    "$artifacts/$name"
}
run_test UploadContract Pawly/PawlyUploadContract.swift
run_test UploadRetry Pawly/PawlyUploadContract.swift Pawly/PawlyUploadCache.swift
run_test AgendaCache Pawly/PawlyAgendaCache.swift
run_test BackupPolicy Pawly/PawlyBackupPolicy.swift
run_test MapPoint Pawly/PawlyMapPoint.swift
run_test CareRecurrence Pawly/PawlyPetModels.swift

run_test MusicContract Pawly/PawlyMusicSearchService.swift
run_test MusicSearch Pawly/PawlyMusicSearchService.swift
run_test Weight Pawly/PawlyWeight.swift
run_test SetupReport Pawly/PawlySetupReport.swift
python3 Tests/check-localizations.py
python3 -B -m unittest discover -s ../tools/staging
