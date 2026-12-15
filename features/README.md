# Acceptance feature catalog

These Gherkin files capture user, service-owner, and release-owner outcomes. They are reviewable acceptance criteria; a `.feature` file is only executable when a runner and step definitions connect it to the app or release workflow.

## Automated coverage

- `release_pipeline.feature` is linked to the Ruby acceptance checks in [`test/release_pipeline_test.rb`](../test/release_pipeline_test.rb). The checks exercise the version helper against isolated project copies and inspect release and pull-request workflow structure.
- The multi-page save-and-reopen scenario in [`script_persistence.feature`](../Textream/TestFeatures/macOS/Features/script_persistence.feature) is wired to CucumberSwift in a new macOS XCTest target. It uses the real `TextreamService` file operations and an isolated temporary `.textream` file.
- The Classic reading scenario in [`ios_sessions.feature`](../Textream/TestFeatures/iOS/Features/ios_sessions.feature) is wired to CucumberSwift in the existing iOS XCTest bundle. Its step definitions prepare the real session controller with camera and audio disabled and check authorization state before and after startup. The scenario runs on the iPhone simulator.
- The other presenter scenarios are currently stakeholder specifications without executable step definitions. Recording, Photos, networking, and PowerPoint import need deterministic app seams or controlled service responses before those scenarios can run reliably in CI.

## Run the current checks

```sh
ruby test/release_pipeline_test.rb
ruby test/changed_line_coverage_test.rb
xcodebuild test \
  -project Textream/Textream.xcodeproj \
  -scheme Textream \
  -destination 'platform=macOS' \
  -derivedDataPath /tmp/textream-macos-derived-data \
  -parallel-testing-enabled NO \
  CODE_SIGNING_ALLOWED=NO
xcodebuild test \
  -project Textream/Textream.xcodeproj \
  -scheme TextreamiOS \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -derivedDataPath /tmp/textream-derived-data \
  -parallel-testing-enabled NO \
  CODE_SIGNING_ALLOWED=NO
```

The release suite runs on Ubuntu and checks that workflow steps pass versions through environment variables. The two native jobs run on Intel macOS 26 runners with the image's default Xcode. The iOS job uses the latest installed iPhone 17 Pro simulator runtime. Each platform must cover at least 80% of changed executable lines, including shared Swift sources in both.

The marker scenarios in [text_markers.feature](text_markers.feature) describe cross-platform behavior. Native tests cover range editing, undo, color changes, projection, persistence, progress styling and Director locking. The browser interactions and physical display checks remain manual. Camera, microphone and Photos behavior require device validation.

## Release 1.8 integration checks

The Mac XCTest suites `ModelIntegrationTests`, `GuidanceIntegrationTests` and `LocalInferenceTests` exercise the catalog, isolated downloads, engine selection, transcript revisions, rolling windows, audio conversion and model failures. The fixtures use a private URL protocol and a deterministic batch decoder. Real microphone quality, Apple recognition services and the accuracy of downloaded models require separate checks.

The iOS tests render a Korean script with an attached cue and a highlight, simulate both fold geometries and check the outer display button size. Test camera direction, outer display availability and the saved recording on compatible hardware. These tests supplement the specifications above without adding Gherkin step bindings.

[Reading pace](reading_pace.feature) describes the CPM contract. ReadingPaceTests, RemotePaceTests and ReadingSessionPaceTests exercise timing and offsets. Physical display checks remain manual.

[Speaking Coach](speaking_coach.feature) is a stakeholder specification. Shared XCTest suites PracticeTests, PracticePresentationTests and PracticeAudioTests cover the catalog, points, UI hosting, timers, temporary audio lifecycle and permission paths with simulated hardware. Validate actual speech, device output, microphone permissions and interruptions manually on Mac, iPhone and iPad. The [phoneme experiment](../experiments/phonemes/README.md) is separate from app scoring.
