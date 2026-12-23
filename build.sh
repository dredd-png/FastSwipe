#!/bin/sh
# Builds build/FastSwipe.app and build/FastSwipe.zip (Apple silicon + Intel).
set -eu
cd "$(dirname "$0")"
rm -rf build
APP=build/FastSwipe.app/Contents
mkdir -p "$APP/MacOS" "$APP/Resources"
for arch in arm64 x86_64; do
  swiftc -O -module-name FastSwipe -target "$arch-apple-macos11.0" Sources/*.swift -o "build/$arch"
done
lipo -create build/arm64 build/x86_64 -output "$APP/MacOS/FastSwipe"
strip -x "$APP/MacOS/FastSwipe"
rm build/arm64 build/x86_64
cp Resources/Info.plist "$APP/"
cp -R Resources/*.lproj "$APP/Resources/"
codesign --force -s - build/FastSwipe.app
"$APP/MacOS/FastSwipe" --self-test
ditto -c -k --norsrc --noextattr --keepParent build/FastSwipe.app build/FastSwipe.zip
