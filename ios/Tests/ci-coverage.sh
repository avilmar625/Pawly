#!/bin/bash
set -euo pipefail
case "$1" in
  export)
    source="$RUNNER_TEMP/coverage-export"
    dest="$RUNNER_TEMP/results"
    mkdir -p "$dest"
    xcrun xcresulttool export object --legacy --path "$RUNNER_TEMP/PawlyTests.xcresult" --type coverage --output-path "$source"
    mv "$source/"*CoverageReport "$dest/$SUITE.xccovreport"
    mv "$source/"*CoverageArchive "$dest/$SUITE.xccovarchive"
    # Preserve the archive directory structure across runners, including hidden files.
    tar -C "$dest" -cf "$RUNNER_TEMP/$SUITE.tar" "$SUITE.xccovreport" "$SUITE.xccovarchive"
    ;;
  merge)
    dir="$RUNNER_TEMP/coverage"
    args=()
    for suite in "$@"; do
      [ "$suite" != merge ] || continue
      tar -xf "$dir/$suite.tar" -C "$dir"
      xcrun xccov view --json "$dir/$suite.xccovreport" > "$dir/$suite.json"
      args+=("$dir/$suite.json")
    done
    python3 ios/Tests/coverage-floor.py "${args[@]}" > "$dir/coverage.json"
    echo "Combined coverage lower bound by function"
    python3 ios/Tests/check-coverage.py "$dir/coverage.json" --minimum 45
    ;;
  *) exit 2 ;;
esac
