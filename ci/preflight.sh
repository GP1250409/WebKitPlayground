#!/bin/bash
set -euo pipefail
report=$PWD/report
mkdir -p "$report"
{ date -u; TZ=Asia/Shanghai date; echo "Safari $1 $2"; uname -m; xcodebuild -version; xcrun --sdk iphoneos --show-sdk-version; df -h .; } | tee "$report/host.txt"
printf 'int main(void){return 0;}\n' | xcrun --sdk iphoneos clang -arch arm64 -miphoneos-version-min=16.7 -x c - -o "$RUNNER_TEMP/test-ios"
xcrun vtool -show-build "$RUNNER_TEMP/test-ios" | tee "$report/target.txt"
patch=$(echo "$PWD"/patches/*16.4.1*.patch)
git init -q WebKit
cd WebKit
git remote add origin https://github.com/WebKit/WebKit.git
git sparse-checkout init --no-cone
{ printf '%s\n' '/Source/WTF/' '/Source/bmalloc/' '/Source/ThirdParty/libpas/' '/Configurations/' '/Tools/Scripts/' '/Source/Makefile*' '/Source/WebKit/Configurations/' '/Source/JavaScriptCore/Configurations/' '/Source/WebCore/Configurations/'; git apply --numstat "$patch" | cut -f3 | while read -r file; do echo "/$file"; done; } | git sparse-checkout set --no-cone --stdin
git fetch -q --no-tags --depth 1 --filter=blob:none origin "$2"
git checkout -q --detach FETCH_HEAD
test "$(git rev-parse HEAD)" = "$2"
if git apply --check --verbose "$patch" > "$report/patch.txt" 2>&1; then echo 'Patch context OK (check only)'; else cat "$report/patch.txt"; test "$1" = 17.0; fi
# Compile only the shared foundation target. No loader, signing or installation.
opts=(-project Source/WTF/WTF.xcodeproj -target WTF -configuration Release -sdk iphoneos ARCHS=arm64 ONLY_ACTIVE_ARCH=NO IPHONEOS_DEPLOYMENT_TARGET=16.7 CODE_SIGNING_ALLOWED=NO GCC_TREAT_WARNINGS_AS_ERRORS=NO SYMROOT="$RUNNER_TEMP/products" OBJROOT="$RUNNER_TEMP/obj" 'OTHER_CPLUSPLUSFLAGS=$(inherited) -Wno-error')
xcodebuild "${opts[@]}" -showBuildSettings | grep -E '^    (ARCHS|SDKROOT|IPHONEOS_DEPLOYMENT_TARGET|PRODUCT_NAME) =' | tee "$report/settings.txt"
if ! xcodebuild "${opts[@]}" -jobs 3 build >"$report/build.txt" 2>&1; then
  grep -m 12 -E 'error:|fatal:|No such file|not found' "$report/build.txt" || tail -15 "$report/build.txt"
  exit 1
fi
tail -4 "$report/build.txt"
find "$RUNNER_TEMP/products" -type f -name '*WTF*.a' -exec xcrun lipo -info {} \; | tee "$report/arch.txt"
test -s "$report/arch.txt"
