#!/bin/bash
set -euo pipefail

IAD_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
IAD_DOCS_ROOT="$IAD_ROOT/.build/documentation"
IAD_HOSTING_BASE_PATH=${1-iad}

xcodegen generate --spec "$IAD_ROOT/Examples/project.yml"
for scheme in iAd AdTesting; do
    xcodebuild docbuild \
        -project "$IAD_ROOT/Examples/iAdExamples.xcodeproj" \
        -scheme "$scheme" \
        -destination 'generic/platform=iOS Simulator' \
        -derivedDataPath "$IAD_DOCS_ROOT/DerivedData" \
        CODE_SIGNING_ALLOWED=NO \
        SWIFT_EMIT_LOC_STRINGS=NO \
        OTHER_DOCC_FLAGS='--warnings-as-errors'
done

archives=()
for module in iAd AdCore AdRuntime AdSwiftUI AdUIKit AdFakeProvider AdTesting; do
    archive="$IAD_DOCS_ROOT/DerivedData/Build/Products/Debug-iphonesimulator/$module.doccarchive"
    test -d "$archive"
    archives+=("$archive")
done

# Replace only generated outputs so repeated local builds start with a fresh site.
rm -rf -- "$IAD_DOCS_ROOT/iAd.doccarchive" "$IAD_DOCS_ROOT/site"
xcrun docc merge "${archives[@]}" \
    --output-path "$IAD_DOCS_ROOT/iAd.doccarchive" \
    --synthesized-landing-page-name iAd \
    --synthesized-landing-page-topics-style list
xcrun docc process-archive transform-for-static-hosting \
    "$IAD_DOCS_ROOT/iAd.doccarchive" \
    --output-path "$IAD_DOCS_ROOT/site" \
    --hosting-base-path "$IAD_HOSTING_BASE_PATH"

touch "$IAD_DOCS_ROOT/site/.nojekyll"
printf 'Documentation site: %s\n' "$IAD_DOCS_ROOT/site"
