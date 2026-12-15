# Development workflow

Textream uses the Xcode project directly. mise is optional and provides repeatable versions of Ruby and SwiftLint plus shortcuts for everyday checks. It does not install, select or replace Xcode.

## Requirements

- macOS with Xcode 26 or later and the matching iOS Simulator SDK.
- mise 2025.12 or later.
- Ruby 3.4.8 and SwiftLint 0.65.1, installed by mise from the versions pinned in mise.toml.
- iPhone 17 Pro and iPad Pro 13-inch (M5) simulator runtimes for the default iOS test destinations.

Select a full Xcode installation with Apple's normal Xcode selector. Version-named application bundles are supported.

~~~sh
# Review mise.toml before trusting this checkout.
mise trust
mise run setup
mise run doctor
~~~

You can also select /Applications/Xcode.app/Contents/Developer or another installed Xcode 26+ bundle. Install an iOS 26+ simulator runtime from Xcode Settings. The doctor task checks the selected developer directory, SDK, runtime, Ruby and SwiftLint. It does not change the selected Xcode.

## Tasks

Run tasks from the repository root.

| Command | Action |
| --- | --- |
| mise run setup | Install the pinned Ruby and SwiftLint versions. |
| mise run doctor | Check the selected Xcode, iOS SDK and runtime, and pinned tools. |
| mise run build | Build the macOS app without signing. |
| mise run build:ios | Build the iOS app for a generic simulator without signing. |
| mise run test:ruby | Run release-pipeline and coverage-parser Ruby acceptance tests. |
| mise run test:mac | Run the macOS XCTest suite and collect coverage. |
| mise run test:ios | Run iOS tests on iPhone and iPad simulators and collect coverage for both. |
| mise run test | Run Ruby, macOS, iPhone and iPad tests. |
| mise run lint | Run SwiftLint in strict mode on changed Swift files. |
| mise run coverage | Require at least 80% changed production-line coverage on macOS, iPhone and iPad. |
| mise run check | Run Ruby checks, strict lint, both builds, all platform tests and all coverage gates. |
| mise run clean | Remove only .build/DerivedData and .build/Results, the outputs created by these tasks. |

The default iOS destinations can be overridden when the simulator names differ:

~~~sh
TEXTREAM_IPHONE_DESTINATION='platform=iOS Simulator,name=iPhone 17 Pro' \
TEXTREAM_IPAD_DESTINATION='platform=iOS Simulator,name=iPad Pro 13-inch (M5)' \
mise run test:ios
~~~

Changed-file lint and coverage compare against origin/master by default. Coverage includes committed changes relative to the base plus staged, unstaged and untracked Swift files in the working tree. Its line numbers match the files Xcode tested. Fetch the base ref first, or set another local base commit:

~~~sh
git fetch origin master
TEXTREAM_DIFF_BASE=origin/master mise run lint
TEXTREAM_DIFF_BASE=origin/master mise run coverage
~~~

The test tasks put DerivedData and .xcresult bundles under .build/. The clean task only removes those dedicated task output directories. It leaves Textream/build.sh release output and other files alone. Development builds use ordinary xcodebuild commands and never invoke the release packaging script.

The tests do not replace physical-device checks for camera recording, microphone input, and Photos export.

## App Store Connect release signing

Fastlane signing values are specific to the fork and have no upstream defaults. Configure these in your shell or a private environment manager before running an iOS signing or submission lane:

~~~sh
export TEXTREAM_IOS_TEAM_ID='your Apple Developer team ID'
export TEXTREAM_IOS_BUNDLE_IDENTIFIER='your registered iOS bundle identifier'
export TEXTREAM_IOS_PROFILE='your App Store provisioning profile name'
export ASC_KEY_ID='your App Store Connect API key ID'
export ASC_ISSUER_ID='your App Store Connect issuer ID'
export ASC_KEY_PATH='/private/path/to/AuthKey_example.p8'
~~~

Archive, upload and submission lanes stop with an explicit configuration error if a required signing value is missing or empty. The team ID and bundle identifier are passed to Xcode as build settings as well as export settings. The provisioning profile and bundle identifier must match the fork's App Store Connect configuration. Keep the API key outside the repository. TEXTREAM_RELEASE_OUTPUT can optionally set the archive export directory.

Pull request CI does not receive App Store signing credentials. For a manual release, configure and verify the fork-specific identifiers before running fastlane ios archive_build, fastlane ios upload_build or fastlane ios submit_build.
