#!/usr/bin/env bash
# The same archives TestFlight makes, but unsigned and never uploaded: finds what only breaks in a Release build. Hera only.
set -uo pipefail
cd "$(dirname "$0")/../.."
. scripts/ci/lib.sh
status=0
common=(-configuration Release -derivedDataPath "$DERIVED_DATA-release" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO
        -skipPackagePluginValidation -IDEBuildingContinueBuildingAfterErrors=YES)
run_xcodebuild release-ios archive -project "$PROJECT" -scheme "$IOS_SCHEME" -destination 'generic/platform=iOS' \
  -archivePath "$DERIVED_DATA-release/ios.xcarchive" "${common[@]}" || status=1
run_xcodebuild release-mac archive -project "$PROJECT" -scheme "$MAC_SCHEME" -destination 'generic/platform=macOS' \
  -archivePath "$DERIVED_DATA-release/mac.xcarchive" "${common[@]}" || status=1
exit $status
