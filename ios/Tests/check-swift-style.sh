#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

swiftlint lint --strict --config .swiftlint.yml Pawly Tests UITests IntegrationTests
swiftformat Pawly Tests UITests IntegrationTests --lint --cache ignore
