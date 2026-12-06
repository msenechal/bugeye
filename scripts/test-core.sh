#!/usr/bin/env bash
# `make test-core` and CI's `linux` job: builds and tests the portable targets only (what Linux can build).
# Extra arguments go to `swift test`. No make here, so CI's Linux image needs nothing from apt.
set -euo pipefail
cd "$(dirname "$0")/.."

portable_tests=(BugeyeCoreTests BugeyeFeaturesTests BugeyeTestSupportTests
    CaptureCoreTests QuickAccessCoreTests EditorCoreTests RecordingCoreTests MotionCoreTests
    TextCoreTests ProvenanceCoreTests SearchCoreTests CollectionsCoreTests GuideCoreTests AICoreTests)
filter="^($(IFS='|'; echo "${portable_tests[*]}"))\."
echo "swift test --filter '$filter' $*"
exec swift test --filter "$filter" "$@"
