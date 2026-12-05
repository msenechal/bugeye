#!/usr/bin/env bash
# Self-test for scripts/ownership.sh (Wave 1 contracts spec §3, K16, K24, K25; Wave 2 contracts §6, A5, N16): builds a throwaway git repository
# and checks which branches and paths pass or fail, and with which owner.
set -euo pipefail

check="$(cd "$(dirname "$0")" && pwd)/ownership.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
failures=0

git_quiet() { git -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false "$@" >/dev/null 2>&1; }

# A repository whose main has one file per interesting folder.
base_repo() {
    local r="$1"
    mkdir -p "$r"
    (
        cd "$r"
        git_quiet init -b main
        mkdir -p Sources/Core/CaptureCore Sources/Core/EditorCore Sources/BugeyeCore docs/ledgers \
            Sources/Core/RecordingCore Sources/Core/AICore
        echo a > Sources/Core/CaptureCore/A.swift
        echo t > Sources/Core/RecordingCore/MediaTime.swift
        echo w > Sources/Core/AICore/AnthropicWire.swift
        echo e > Sources/Core/EditorCore/E.swift
        echo c > Sources/BugeyeCore/C.swift
        echo b > docs/backlog.md
        echo m > CLAUDE.md
        git_quiet add -A
        git_quiet commit -m base
    )
}

# expect <name> <branch> <pass|fail> <expected output fragment or ""> <change commands…>
expect() {
    local name="$1" branch="$2" want="$3" fragment="$4"
    shift 4
    local r="$work/$name"
    base_repo "$r"
    local out status=0
    out=$(
        cd "$r"
        git_quiet checkout -b "$branch"
        eval "$*"
        git_quiet add -A
        git_quiet commit -m change --allow-empty
        OWNERSHIP_BRANCH="$branch" GITHUB_HEAD_REF="" "$check" main 2>&1
    ) || status=$?
    if [ "$want" = pass ] && [ $status -ne 0 ]; then
        echo "FAIL $name: expected pass, got: $out"
        failures=$((failures + 1))
    elif [ "$want" = fail ] && [ $status -eq 0 ]; then
        echo "FAIL $name: expected failure, got: $out"
        failures=$((failures + 1))
    elif [ -n "$fragment" ] && ! grep -qF -- "$fragment" <<<"$out"; then
        echo "FAIL $name: expected '$fragment' in: $out"
        failures=$((failures + 1))
    fi
    return 0
}

cap=feat/wave1-capture-x
expect owned "$cap" pass "" "echo b > Sources/Core/CaptureCore/B.swift"
expect owned-brace feat/wave1-recording-x pass "" \
    "mkdir -p Tests/BugeyeCoreTests/Timeline && echo t > Tests/BugeyeCoreTests/Timeline/T.swift"
expect other-epic "$cap" fail "ownership capture: Sources/Core/EditorCore/E.swift belongs to editor" \
    "echo x >> Sources/Core/EditorCore/E.swift"
expect contract-file "$cap" fail \
    "ownership capture: Sources/BugeyeCore/C.swift belongs to contract (needs a contract amendment, K2)" \
    "echo x >> Sources/BugeyeCore/C.swift"
expect rename-out "$cap" fail "ownership capture: Sources/BugeyeCore/A.swift belongs to contract" \
    "git mv Sources/Core/CaptureCore/A.swift Sources/BugeyeCore/A.swift"
expect ledger "$cap" pass "" "echo l > docs/ledgers/wave-1-capture.md"
expect plan "$cap" pass "" "mkdir -p docs/plans && echo p > docs/plans/2026-11-28-wave-1-capture.md"
expect checklist "$cap" pass "" "mkdir -p docs/checklists && echo c > docs/checklists/wave-1-capture.md"
expect other-ledger "$cap" fail "ownership capture: docs/ledgers/wave-1-editor.md belongs to editor" \
    "echo l > docs/ledgers/wave-1-editor.md"
expect backlog "$cap" fail "ownership capture: docs/backlog.md belongs to contract" "echo x >> docs/backlog.md"
expect claude-md "$cap" fail "ownership capture: CLAUDE.md belongs to contract" "echo x >> CLAUDE.md"
expect not-epic feat/something pass "ownership: feat/something is not an epic branch, skipped" \
    "echo x >> Sources/BugeyeCore/C.swift"
expect contracts-branch feat/wave1-contracts-claude-md pass "is not an epic branch, skipped" \
    "echo x >> CLAUDE.md"
expect dashed-wave feat/wave-1-capture-x fail \
    "ownership: feat/wave-1-capture-x looks like a Wave 1 branch but has no known prefix" "true"
expect misspelt feat/wave1-captur-x fail \
    "ownership: feat/wave1-captur-x looks like a Wave 1 branch but has no known prefix" "true"
expect quick-access feat/wave1-quick-access-x pass "" \
    "mkdir -p Sources/BugeyeApp/QuickAccess && echo q > Sources/BugeyeApp/QuickAccess/Q.swift"
expect wiring-other "$cap" fail "belongs to editor" \
    "mkdir -p Sources/BugeyeApp/Wiring && echo w > Sources/BugeyeApp/Wiring/EditorWiring.swift"

# Wave 2 (contracts spec 2026-12-05 §6, A5, N16).
add() { echo "mkdir -p \"\$(dirname '$1')\" && echo x > '$1'"; }
expect w2-motion feat/wave2-motion-x pass "" "$(add Sources/Core/MotionCore/Planner.swift)"
expect w2-motion-tests feat/wave2-motion-x pass "" "$(add Tests/MotionCoreTests/PlannerTests.swift)"
expect w2-captions feat/wave2-captions-x pass "" "$(add Sources/Core/AICore/Captions/Pipeline.swift)"
expect w2-captions-port feat/wave2-captions-x pass "" "$(add Sources/BugeyeCore/Ports/Captions/SpeechTranscribing.swift)"
expect w2-captions-speech feat/wave2-captions-x pass "" "$(add Sources/Mac/MacAdapters/Speech/Apple.swift)"
expect w2-captions-wiring feat/wave2-captions-x pass "" "$(add Sources/BugeyeApp/Wiring/CaptionsWiring.swift)"
expect w2-export feat/wave2-export-x pass "" "$(add Sources/Core/RecordingCore/Export/Budget.swift)"
expect w2-export-app feat/wave2-export-x pass "" "$(add Sources/BugeyeApp/Export/MediaExporter.swift)"
expect w2-timeline feat/wave2-timeline-x pass "" "$(add Sources/Core/RecordingCore/Timeline/X.swift)"
expect w2-timeline-wiring feat/wave2-timeline-x pass "" "$(add Sources/BugeyeApp/Wiring/TimelineWiring.swift)"
expect w2-timeline-fixtures feat/wave2-timeline-x pass "" "$(add Tests/RecordingCoreTests/Fixtures/Timeline/a.json)"
expect w2-cross-epic feat/wave2-export-x fail \
    "ownership export: Sources/Core/RecordingCore/Timeline/X.swift belongs to timeline" \
    "$(add Sources/Core/RecordingCore/Timeline/X.swift)"
expect w2-from-wave1 feat/wave1-recording-x fail \
    "ownership recording: Sources/Core/RecordingCore/Timeline/X.swift belongs to timeline" \
    "$(add Sources/Core/RecordingCore/Timeline/X.swift)"
expect w1-late-fix feat/wave1-recording-x pass "" "echo x >> Sources/Core/RecordingCore/MediaTime.swift"
expect w2-contract-media-time feat/wave2-timeline-x fail \
    "ownership timeline: Sources/Core/RecordingCore/MediaTime.swift belongs to contract (needs a contract amendment, K2)" \
    "echo x >> Sources/Core/RecordingCore/MediaTime.swift"
expect w2-contract-wire feat/wave2-captions-x fail \
    "ownership captions: Sources/Core/AICore/AnthropicWire.swift belongs to contract" \
    "echo x >> Sources/Core/AICore/AnthropicWire.swift"
expect w2-contract-motion-folder feat/wave2-motion-x fail \
    "ownership motion: Sources/BugeyeCore/Motion/RecordingEdit.swift belongs to contract" \
    "$(add Sources/BugeyeCore/Motion/RecordingEdit.swift)"
expect w2-ledger feat/wave2-motion-x pass "" "echo l > docs/ledgers/wave-2-motion.md"
expect w2-plan feat/wave2-timeline-x pass "" "mkdir -p docs/plans && echo p > docs/plans/2026-12-06-wave-2-timeline.md"
expect w2-other-ledger feat/wave2-motion-x fail "ownership motion: docs/ledgers/wave-2-export.md belongs to export" \
    "echo l > docs/ledgers/wave-2-export.md"
expect w2-doc-from-wave1 feat/wave1-capture-x fail \
    "ownership capture: docs/ledgers/wave-2-captions.md belongs to captions" "echo l > docs/ledgers/wave-2-captions.md"
expect w1-ledger-from-wave2 feat/wave2-motion-x fail \
    "ownership motion: docs/ledgers/wave-1-capture.md belongs to contract" "echo l > docs/ledgers/wave-1-capture.md"
expect w2-claude-md feat/wave2-timeline-x fail "ownership timeline: CLAUDE.md belongs to contract" "echo x >> CLAUDE.md"
expect w2-dashed feat/wave-2-motion-x fail \
    "ownership: feat/wave-2-motion-x looks like a Wave 2 branch but has no known prefix" "true"
expect w2-misspelt feat/wave2-moton-x fail \
    "ownership: feat/wave2-moton-x looks like a Wave 2 branch but has no known prefix" "true"
expect w2-contracts feat/wave2-contracts pass "is not an epic branch, skipped" "echo x >> CLAUDE.md"
expect w2-amendment feat/wave2-contracts-claude-md pass "is not an epic branch" "echo x >> docs/backlog.md"
# Final review M2: a Wave 2 epic's path fails on every other branch, amendment and non-epic branches included; only
# the contracts PR itself (exactly feat/wave2-contracts) creates them.
expect w2-amendment-epic-path feat/wave2-contracts-fix fail \
    "ownership feat/wave2-contracts-fix: Sources/BugeyeCore/Ports/Captions/X.swift belongs to captions" \
    "$(add Sources/BugeyeCore/Ports/Captions/X.swift)"
expect w2-other-branch-epic-path fix/something fail \
    "ownership fix/something: Sources/Core/MotionCore/A.swift belongs to motion" "$(add Sources/Core/MotionCore/A.swift)"
expect w2-contracts-creates-epic-paths feat/wave2-contracts pass "" "$(add Sources/BugeyeApp/Wiring/CaptionsWiring.swift)"
expect w2-contracts-typo feat/wave2-contractsX fail \
    "ownership: feat/wave2-contractsX looks like a Wave 2 branch but has no known prefix" "true"
expect w2-export-tests feat/wave2-export-x pass "" "$(add Tests/RecordingCoreTests/Export/T.swift)"
expect w2-speech-tests feat/wave2-captions-x pass "" "$(add Tests/MacAdaptersTests/Speech/T.swift)"
expect w2-captions-app-tests feat/wave2-captions-x pass "" "$(add Tests/BugeyeAppTests/Captions/T.swift)"

if [ "$failures" -gt 0 ]; then
    echo "test-ownership: $failures failure(s)"
    exit 1
fi
echo "test-ownership: ok"
