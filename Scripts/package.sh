#!/bin/sh
set -eu

project_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
sdk_path=$(xcrun --sdk macosx --show-sdk-path)
build_dir="$project_dir/.build"
app_dir="$project_dir/Flander.app"
release_zip="$project_dir/Flander-0.1.0.zip"
staging_dir=$(mktemp -d /private/tmp/Flander-package.XXXXXX)
staged_app="$staging_dir/Flander.app"
trap 'rm -rf "$staging_dir"' EXIT

export SDKROOT="$sdk_path" CLANG_MODULE_CACHE_PATH="$build_dir/ModuleCache"
build_release() {
    /usr/bin/swift build -c release "$@" \
        --cache-path "$project_dir/.swiftpm-cache" \
        --config-path "$project_dir/.swiftpm-config" \
        --security-path "$project_dir/.swiftpm-security" \
        --scratch-path "$build_dir"
}
build_release
bin_dir=$(build_release --show-bin-path)
mkdir -p "$staged_app/Contents/MacOS" "$staged_app/Contents/Resources"
cp "$project_dir/Scripts/Info.plist" "$staged_app/Contents/Info.plist"
cp "$project_dir/Sources/Flander/Resources/Flander.icns" "$staged_app/Contents/Resources/"
cp "$bin_dir/Flander" "$staged_app/Contents/MacOS/Flander"
chmod 755 "$staged_app/Contents/MacOS/Flander"
xattr -cr "$staged_app"
codesign --force --sign - "$staged_app"
codesign --verify --deep --strict "$staged_app"

ditto "$staged_app" "$app_dir"
cd "$staging_dir"
/usr/bin/zip -qry Flander.zip Flander.app
cp Flander.zip "$release_zip"
printf 'Packaged %s\n' "$release_zip"
