#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

swiftlint lint --strict --config .swiftlint.yml Pawly Tests UITests IntegrationTests
swiftformat --lint Pawly/PawlyCalendarView.swift Pawly/PawlyHomeCareSection.swift Pawly/PawlyLocationProvider.swift Pawly/PawlyMusicSearchService.swift
swiftformat --lint Pawly/Screens/{PawlySongSearch,PawlySongCard,PawlyPostBody,PawlyAudioPlayback}.swift
