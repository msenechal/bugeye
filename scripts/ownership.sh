#!/usr/bin/env bash
# Folder ownership per wave (Wave 1 contracts spec §3, K16, K24, K25; Wave 2 contracts spec §6, A5, N16).
# Usage: scripts/ownership.sh [base] (default origin/main). The branch comes from OWNERSHIP_BRANCH, else
# GITHUB_HEAD_REF, else the current branch. An epic branch (feat/wave<w>-<epic>-<slice>) may change only the
# paths its epic owns in its wave's table; every path not owned by an epic is contract and changes through a
# contract amendment. A path a Wave 2 epic owns fails on every other branch, Wave 1 branches included; Wave 1's
# table stays for late Wave 1 fix PRs.
set -euo pipefail

base="${1:-origin/main}"
branch="${OWNERSHIP_BRANCH:-${GITHUB_HEAD_REF:-}}"
[ -n "$branch" ] || branch=$(git rev-parse --abbrev-ref HEAD)

waves=(1 2)
epics_1=(capture quick-access editor recording ocr)
epics_2=(motion captions export timeline)

# The paths an epic writes in a wave. A trailing / means the folder and everything in it; otherwise the exact file.
owned_paths() {
    case "$1:$2" in
    1:capture) printf '%s\n' Sources/Core/CaptureCore/ Tests/CaptureCoreTests/ Sources/BugeyeCore/Ports/Capture/ \
        Tests/BugeyeCoreTests/Capture/ Sources/BugeyeTestSupport/Capture/ Tests/BugeyeTestSupportTests/Capture/ \
        Sources/BugeyeFeatures/Shortcuts/ Tests/BugeyeFeaturesTests/Shortcuts/ Sources/Mac/MacAdapters/Capture/ \
        Tests/MacAdaptersTests/Capture/ Sources/BugeyeApp/Capture/ Sources/BugeyeApp/Shortcuts/ \
        Sources/BugeyeApp/Wiring/CaptureWiring.swift Tests/BugeyeAppTests/Capture/ ;;
    1:quick-access) printf '%s\n' Sources/Core/QuickAccessCore/ Tests/QuickAccessCoreTests/ \
        Sources/BugeyeApp/QuickAccess/ Sources/BugeyeApp/Wiring/QuickAccessWiring.swift \
        Tests/BugeyeAppTests/QuickAccess/ ;;
    1:editor) printf '%s\n' Sources/Core/EditorCore/ Tests/EditorCoreTests/ Sources/Mac/MacAdapters/DisplayList/ \
        Tests/MacAdaptersTests/DisplayList/ Sources/BugeyeApp/Editor/ Sources/BugeyeApp/Wiring/EditorWiring.swift \
        Tests/BugeyeAppTests/Editor/ ;;
    1:recording) printf '%s\n' Sources/Core/RecordingCore/ Tests/RecordingCoreTests/ \
        Sources/BugeyeCore/Ports/Recording/ Sources/BugeyeCore/Ports/Accessibility/ Sources/BugeyeCore/Timeline/ \
        Tests/BugeyeCoreTests/Recording/ Tests/BugeyeCoreTests/Accessibility/ Tests/BugeyeCoreTests/Timeline/ \
        Sources/BugeyeTestSupport/Recording/ Sources/BugeyeTestSupport/Accessibility/ \
        Tests/BugeyeTestSupportTests/Recording/ Tests/BugeyeTestSupportTests/Accessibility/ \
        Sources/Mac/MacAdapters/Accessibility/ Sources/Mac/MacAdapters/Permissions/ \
        Tests/MacAdaptersTests/Accessibility/ Tests/MacAdaptersTests/Permissions/ Sources/BugeyeApp/Recording/ \
        Sources/BugeyeApp/Wiring/RecordingWiring.swift Tests/BugeyeAppTests/Recording/ ;;
    1:ocr) printf '%s\n' Sources/Core/TextCore/ Tests/TextCoreTests/ Sources/BugeyeCore/Ports/Text/ \
        Tests/BugeyeCoreTests/Text/ Sources/BugeyeTestSupport/Text/ Tests/BugeyeTestSupportTests/Text/ \
        Sources/Mac/MacAdapters/Text/ Sources/Mac/MacAdapters/Images/ Tests/MacAdaptersTests/Text/ \
        Tests/MacAdaptersTests/Images/ Sources/BugeyeApp/Wiring/TextWiring.swift Tests/BugeyeAppTests/Text/ ;;
    2:motion) printf '%s\n' Sources/Core/MotionCore/ Tests/MotionCoreTests/ ;;
    2:captions) printf '%s\n' Sources/Core/AICore/Captions/ Tests/AICoreTests/Captions/ \
        Tests/AICoreTests/Fixtures/Captions/ Sources/BugeyeCore/Ports/Captions/ Tests/BugeyeCoreTests/Captions/ \
        Sources/BugeyeTestSupport/Captions/ Tests/BugeyeTestSupportTests/Captions/ Sources/Mac/MacAdapters/Speech/ \
        Tests/MacAdaptersTests/Speech/ Sources/BugeyeApp/Captions/ Sources/BugeyeApp/Wiring/CaptionsWiring.swift \
        Tests/BugeyeAppTests/Captions/ ;;
    2:export) printf '%s\n' Sources/Core/RecordingCore/Export/ Tests/RecordingCoreTests/Export/ \
        Tests/RecordingCoreTests/Fixtures/Export/ Sources/BugeyeApp/Export/ Tests/BugeyeAppTests/Export/ ;;
    2:timeline) printf '%s\n' Sources/Core/RecordingCore/Timeline/ Tests/RecordingCoreTests/Timeline/ \
        Tests/RecordingCoreTests/Fixtures/Timeline/ Sources/BugeyeApp/Timeline/ \
        Sources/BugeyeApp/Wiring/TimelineWiring.swift Tests/BugeyeAppTests/Timeline/ ;;
    esac
}

# True when `path` belongs to `epic` in `wave`, including its docs (any docs/ path whose file name contains
# wave-<wave>-<epic>, K25).
owns() {
    local wave="$1" epic="$2" path="$3" pattern
    case "$path" in docs/*) case "${path##*/}" in *"wave-$wave-$epic"*) return 0 ;; esac ;; esac
    while IFS= read -r pattern; do
        case "$pattern" in
        */) [[ "$path" == "$pattern"* ]] && return 0 ;;
        *) [ "$path" = "$pattern" ] && return 0 ;;
        esac
    done < <(owned_paths "$wave" "$epic")
    return 1
}

# The epic of `wave` that owns `path`, or nothing.
owner_in() {
    local wave="$1" path="$2" epic list
    list="epics_$wave[@]"
    for epic in "${!list}"; do
        if owns "$wave" "$epic" "$path"; then
            echo "$epic"
            return
        fi
    done
}

contract="contract (needs a contract amendment, K2)"

# Who owns `path`, seen from a branch of `wave`: a Wave 2 epic first (its paths are closed to everyone else), then,
# for a Wave 1 branch, a Wave 1 epic; otherwise the contract.
owner_of() {
    local wave="$1" path="$2" owner
    owner=$(owner_in 2 "$path")
    if [ -z "$owner" ] && [ "$wave" = 1 ]; then owner=$(owner_in 1 "$path"); fi
    echo "${owner:-$contract}"
}

wave=""
epic=""
for w in "${waves[@]}"; do
    list="epics_$w[@]"
    for candidate in "${!list}"; do
        if [[ "$branch" == "feat/wave$w-$candidate-"?* ]]; then
            wave="$w"
            epic="$candidate"
        fi
    done
done
changed() { git diff --name-only --no-renames "$(git merge-base "$base" HEAD)" HEAD; }

if [ -z "$epic" ]; then
    for w in "${waves[@]}"; do
        if [[ "$branch" =~ ^feat/wave-?$w- ]] && [[ ! "$branch" =~ ^feat/wave$w-contracts(-|$) ]]; then
            echo "ownership: $branch looks like a Wave $w branch but has no known prefix"
            exit 1
        fi
    done
    # Not an epic branch: only a Wave 2 epic's paths are checked, and they fail everywhere but on the contracts PR
    # itself, which creates them (Wave 2 contracts §6; final review M2).
    if [ "$branch" != "feat/wave2-contracts" ]; then
        failures=0
        while IFS= read -r path; do
            [ -z "$path" ] && continue
            owner=$(owner_in 2 "$path")
            [ -z "$owner" ] && continue
            echo "ownership $branch: $path belongs to $owner"
            failures=$((failures + 1))
        done < <(changed)
        if [ "$failures" -gt 0 ]; then
            echo "ownership: $failures path(s) in a Wave 2 epic's folders"
            exit 1
        fi
    fi
    echo "ownership: $branch is not an epic branch, skipped"
    exit 0
fi

failures=0
while IFS= read -r path; do
    [ -z "$path" ] && continue
    owner=$(owner_of "$wave" "$path")
    [ "$owner" = "$epic" ] && continue
    echo "ownership $epic: $path belongs to $owner"
    failures=$((failures + 1))
done < <(changed)

if [ "$failures" -gt 0 ]; then
    echo "ownership: $failures path(s) outside $epic's folders"
    exit 1
fi
echo "ownership $epic: ok"
