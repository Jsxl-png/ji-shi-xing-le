#!/usr/bin/env bash
set -euo pipefail
scheme=${1:?rootless or roothide}
[[ $(uname -s) == Darwin ]] || { echo 'Native macOS/Xcode required' >&2; exit 1; }
[[ -d /Applications/Xcode_16.4.app ]] || { echo 'Required Xcode 16.4 missing' >&2; exit 1; }
export DEVELOPER_DIR=/Applications/Xcode_16.4.app/Contents/Developer
case "$scheme" in
  rootless) repo=https://github.com/theos/theos.git; commit=8167f59de02fd32cf45b16bfcb1330dfa5c9974c ;;
  roothide) repo=https://github.com/roothide/theos.git; commit=958fea4f779943505b15b93c88bb4db8d97b346d ;;
  *) exit 2 ;;
esac
brew install ldid xz make
export PATH="$(brew --prefix make)/libexec/gnubin:$PATH"
export THEOS="${RUNNER_TEMP:?}/vsb-theos-$scheme"
[[ ! -e "$THEOS" ]] || { echo 'Fresh Theos directory required' >&2; exit 1; }
git init "$THEOS"
git -C "$THEOS" remote add origin "$repo"
git -C "$THEOS" fetch --depth 1 origin "$commit"
git -C "$THEOS" checkout --detach FETCH_HEAD
[[ $(git -C "$THEOS" rev-parse HEAD) == "$commit" ]]
git -C "$THEOS" submodule update --init --recursive --depth 1 vendor/include vendor/lib vendor/logos vendor/dm.pl
sdk_commit=0222fd5413cf4b9af096f37b4621afa2688572f7
sdk="$RUNNER_TEMP/vsb-sdks-$scheme"
git init "$sdk"
git -C "$sdk" remote add origin https://github.com/theos/sdks.git
git -C "$sdk" sparse-checkout init --cone
git -C "$sdk" sparse-checkout set iPhoneOS16.5.sdk
git -C "$sdk" fetch --depth 1 --filter=blob:none origin "$sdk_commit"
git -C "$sdk" checkout --detach FETCH_HEAD
[[ $(git -C "$sdk" rev-parse HEAD) == "$sdk_commit" ]]
cp -R "$sdk/iPhoneOS16.5.sdk" "$THEOS/sdks/"
[[ -s "$THEOS/sdks/iPhoneOS16.5.sdk/System/Library/PrivateFrameworks/Preferences.framework/Preferences.tbd" ]]
[[ -s "$THEOS/vendor/include/Preferences/PSListController.h" ]]
if [[ $scheme == roothide ]]; then
  [[ -s "$THEOS/vendor/lib/iphone/roothide/libroothide.tbd" ]]
fi
{
  echo "THEOS=$THEOS"
  echo "THEOS_PACKAGE_SCHEME=$scheme"
  echo "DEVELOPER_DIR=$DEVELOPER_DIR"
} >> "$GITHUB_ENV"
echo "$(brew --prefix make)/libexec/gnubin" >> "$GITHUB_PATH"
{
  echo "scheme=$scheme"
  echo "theos_repository=$repo"
  echo "theos_commit=$commit"
  echo "sdk_commit=$sdk_commit"
  uname -sm
  xcodebuild -version
  xcrun --sdk iphoneos --find clang
  xcrun --sdk iphoneos clang --version
  git -C "$THEOS" submodule status --recursive
} | tee "native-toolchain-$scheme.txt"
