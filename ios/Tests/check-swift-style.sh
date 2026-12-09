#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

swiftlint lint --strict --config .swiftlint.yml Pawly
swiftformat --lint Pawly/PawlyCalendarView.swift Pawly/PawlyHomeCareSection.swift Pawly/PawlyLocationProvider.swift
# Check the recent music and voice controls without reformatting older screens.
file=Pawly/PawlyFeatureViews.swift
first=$(awk '/^private struct PawlySong:/ { print NR; exit }' "$file")
test -n "$first"
swiftformat --lint --line-range "$first,$(wc -l < "$file" | tr -d ' ')" "$file"
