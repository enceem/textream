#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
# Build with the app's shared sources and pinned TranscribeCpp package.
xcodebuild test -project Textream/Textream.xcodeproj -scheme Textream \
  -destination 'platform=macOS' -parallel-testing-enabled NO \
  -only-testing:TextreamTests/AudioCleanupTests CODE_SIGNING_ALLOWED=NO
