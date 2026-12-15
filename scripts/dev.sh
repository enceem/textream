#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT="Textream/Textream.xcodeproj"
BUILD_ROOT="$ROOT/.build"
DERIVED_ROOT="$BUILD_ROOT/DerivedData"
RESULTS_ROOT="$BUILD_ROOT/Results"
DIFF_BASE="${TEXTREAM_DIFF_BASE:-${DIFF_BASE:-origin/master}}"
IPHONE_DESTINATION="${TEXTREAM_IPHONE_DESTINATION:-platform=iOS Simulator,name=iPhone 17 Pro}"
IPAD_DESTINATION="${TEXTREAM_IPAD_DESTINATION:-platform=iOS Simulator,name=iPad Pro 13-inch (M5)}"

cd "$ROOT"

require_diff_base() {
    if ! git rev-parse --verify "${DIFF_BASE}^{commit}" >/dev/null 2>&1; then
        printf 'Coverage and lint need a local Git ref for TEXTREAM_DIFF_BASE (%s). Fetch the base branch or set TEXTREAM_DIFF_BASE.\n' "$DIFF_BASE" >&2
        return 1
    fi
}

run_ruby_checks() {
    ruby test/release_pipeline_test.rb
    ruby test/changed_line_coverage_test.rb
}

run_lint() {
    require_diff_base
    local files=()
    while IFS= read -r file; do
        [[ -n "$file" ]] && files+=("$file")
    done < <(
        {
            git diff --name-only --diff-filter=ACMRT "$DIFF_BASE"...HEAD -- '*.swift'
            git diff --name-only --diff-filter=ACMRT -- '*.swift'
            git diff --cached --name-only --diff-filter=ACMRT -- '*.swift'
            git ls-files --others --exclude-standard -- '*.swift'
        } | sort -u
    )

    if (("${#files[@]}" == 0)); then
        echo "No changed Swift files to lint."
        return
    fi
    swiftlint lint --strict --config .swiftlint.yml "${files[@]}"
}

run_build() {
    mkdir -p "$DERIVED_ROOT/macOS"
    xcodebuild build \
        -project "$PROJECT" \
        -scheme Textream \
        -destination 'platform=macOS' \
        -derivedDataPath "$DERIVED_ROOT/macOS" \
        CODE_SIGNING_ALLOWED=NO
}

run_build_ios() {
    mkdir -p "$DERIVED_ROOT/iOS"
    xcodebuild build \
        -project "$PROJECT" \
        -scheme TextreamiOS \
        -destination 'generic/platform=iOS Simulator' \
        -derivedDataPath "$DERIVED_ROOT/iOS" \
        CODE_SIGNING_ALLOWED=NO
}

run_test_mac() {
    local result="$RESULTS_ROOT/macos.xcresult"
    mkdir -p "$DERIVED_ROOT/macOS" "$RESULTS_ROOT"
    rm -rf "$result"
    xcodebuild test \
        -project "$PROJECT" \
        -scheme Textream \
        -destination 'platform=macOS' \
        -derivedDataPath "$DERIVED_ROOT/macOS" \
        -resultBundlePath "$result" \
        -enableCodeCoverage YES \
        -parallel-testing-enabled NO \
        CODE_SIGNING_ALLOWED=NO
}

run_test_ios_destination() {
    local name="$1"
    local destination="$2"
    local result="$RESULTS_ROOT/ios-$name.xcresult"
    mkdir -p "$DERIVED_ROOT/iOS" "$RESULTS_ROOT"
    rm -rf "$result"
    xcodebuild test \
        -project "$PROJECT" \
        -scheme TextreamiOS \
        -destination "$destination" \
        -derivedDataPath "$DERIVED_ROOT/iOS" \
        -resultBundlePath "$result" \
        -enableCodeCoverage YES \
        -parallel-testing-enabled NO \
        CODE_SIGNING_ALLOWED=NO
}

run_test_ios() {
    run_test_ios_destination iphone "$IPHONE_DESTINATION"
    run_test_ios_destination ipad "$IPAD_DESTINATION"
}

destination_value() {
    local destination="$1"
    local key="$2"
    local component
    local -a components=()

    IFS=',' read -r -a components <<< "$destination"
    for component in "${components[@]}"; do
        if [[ "$component" == "$key="* ]]; then
            printf '%s\n' "${component#*=}"
            return 0
        fi
    done
    return 1
}

run_coverage() {
    require_diff_base
    ruby test/changed_line_coverage.rb \
        --base "$DIFF_BASE" \
        --result-bundle "$RESULTS_ROOT/macos.xcresult" \
        --target Textream \
        --threshold 80
    ruby test/changed_line_coverage.rb \
        --base "$DIFF_BASE" \
        --result-bundle "$RESULTS_ROOT/ios-iphone.xcresult" \
        --target TextreamiOS \
        --threshold 80
    ruby test/changed_line_coverage.rb \
        --base "$DIFF_BASE" \
        --result-bundle "$RESULTS_ROOT/ios-ipad.xcresult" \
        --target TextreamiOS \
        --threshold 80
}

run_doctor() {
    local failures=0
    local developer_dir
    local xcode_version
    local xcode_major
    local ios_sdk
    local ios_sdk_major
    local runtimes
    local devices
    local destination
    local simulator_name
    local simulator_id

    for command_name in mise ruby swiftlint xcodebuild xcrun git; do
        if ! command -v "$command_name" >/dev/null 2>&1; then
            printf 'Missing command: %s\n' "$command_name" >&2
            failures=1
        fi
    done
    ((failures == 0)) || return "$failures"

    developer_dir="$(xcode-select -p)"
    printf 'Developer directory: %s\n' "$developer_dir"
    if [[ "$developer_dir" != */Xcode*.app/Contents/Developer ]]; then
        echo "Select a full Xcode installation with xcode-select; Command Line Tools alone are insufficient." >&2
        failures=1
    fi

    xcode_version="$(xcodebuild -version | awk '$1 == "Xcode" { print $2; exit }')"
    xcode_major="${xcode_version%%.*}"
    printf 'Xcode: %s\n' "$xcode_version"
    if [[ -z "$xcode_major" || "$xcode_major" -lt 26 ]]; then
        echo "Textream requires Xcode 26 or later." >&2
        failures=1
    fi

    ios_sdk="$(xcrun --sdk iphonesimulator --show-sdk-version)"
    ios_sdk_major="${ios_sdk%%.*}"
    printf 'iOS Simulator SDK: %s\n' "$ios_sdk"
    if [[ -z "$ios_sdk_major" || "$ios_sdk_major" -lt 26 ]]; then
        echo "Textream requires an iOS 26 or later simulator SDK." >&2
        failures=1
    fi

    runtimes="$(xcrun simctl list runtimes)"
    if ! grep -Eq 'iOS (26|2[7-9]|[3-9][0-9])\.' <<<"$runtimes"; then
        echo "Install an iOS 26 or later Simulator runtime in Xcode Settings." >&2
        failures=1
    fi
    printf '%s\n' "$runtimes" | grep -E 'iOS ' || true

    devices="$(xcrun simctl list devices available)"
    for destination in "$IPHONE_DESTINATION" "$IPAD_DESTINATION"; do
        simulator_name="$(destination_value "$destination" name || true)"
        simulator_id="$(destination_value "$destination" id || true)"
        if [[ -n "$simulator_name" ]]; then
            if ! grep -Fq "$simulator_name (" <<<"$devices"; then
                printf 'Simulator destination is not installed: %s\n' "$simulator_name" >&2
                failures=1
            else
                printf 'Simulator available: %s\n' "$simulator_name"
            fi
        elif [[ -n "$simulator_id" ]]; then
            if ! grep -Fq "$simulator_id" <<<"$devices"; then
                printf 'Simulator ID is not installed: %s\n' "$simulator_id" >&2
                failures=1
            else
                printf 'Simulator available: %s\n' "$simulator_id"
            fi
        else
            printf 'Simulator destination must include name= or id=: %s\n' "$destination" >&2
            failures=1
        fi
    done
    ruby --version
    swiftlint version
    return "$failures"
}

run_clean() {
    # These two directories are owned exclusively by this development workflow.
    rm -rf "$DERIVED_ROOT" "$RESULTS_ROOT"
    echo "Removed .build/DerivedData and .build/Results."
}

run_check() {
    run_ruby_checks
    run_lint
    run_build
    run_build_ios
    run_test_mac
    run_test_ios
    run_coverage
}

task="${1:-}"
case "$task" in
    doctor) run_doctor ;;
    build) run_build ;;
    build:ios) run_build_ios ;;
    test) run_ruby_checks; run_test_mac; run_test_ios ;;
    test:mac) run_test_mac ;;
    test:ios) run_test_ios ;;
    test:ruby) run_ruby_checks ;;
    lint) run_lint ;;
    coverage) run_coverage ;;
    clean) run_clean ;;
    check) run_check ;;
    *)
        echo "Usage: $0 {doctor|build|build:ios|test|test:mac|test:ios|test:ruby|lint|coverage|clean|check}" >&2
        exit 2
        ;;
esac
