#!/usr/bin/env bash
# release_local.sh: build, sign and publish the iSconl APK on this machine instead of GitHub Actions (BI26112937).
#
#   bash tool/release_local.sh            # analyze, test, build, release the version in pubspec.yaml
#   bash tool/release_local.sh --no-test  # skip analyze and test (only when the same commit already passed them)
#
# Sconl runs it (CLAUDE.md §29 rule 10: a session never holds key material). It does what app-build.yml does for
# Android: the release notes from commit trailers, a signed release APK, the web build, the dated and the fixed
# `isconl.apk` assets, a draft release opened first and published only once the APK is attached, and the install-link
# check. Pushing that commit to dev afterwards skips CI's Android job, because the release already carries the APK
# (app-build.yml, "Is this version already released here").
#
# Needs: Flutter 3.44.8 and the Android SDK (ANDROID_HOME), gh signed in, and the signing keystore as a file at
# $ISCONL_KEYSTORE (default ~/.config/isconl/release.keystore, mode 600). Its passwords and alias come from Bitwarden
# by key name, straight into the build's environment: they are never printed or written to a file.
set -euo pipefail
cd "$(dirname "$0")/.."

RUN_TESTS=1
[ "${1:-}" = "--no-test" ] && RUN_TESTS=0
KEYSTORE=${ISCONL_KEYSTORE:-$HOME/.config/isconl/release.keystore}
REPO=isconl/app

fail() { echo "release_local: $*" >&2; exit 1; }
[ -f "$KEYSTORE" ] || fail "no keystore at $KEYSTORE (set ISCONL_KEYSTORE). It is the same key CI signs with; without it phones cannot update."
[ "$(stat -c %a "$KEYSTORE")" = "600" ] || fail "$KEYSTORE must be mode 600"
[ -n "${ANDROID_HOME:-}${ANDROID_SDK_ROOT:-}" ] || fail "ANDROID_HOME is not set (install the Android SDK first)"
command -v gh >/dev/null || fail "gh is not installed"
[ -z "$(git status --porcelain --untracked-files=no)" ] || fail "the tree has uncommitted changes; release a commit, not a working copy"

VERSION=$(node tool/bump_version.js --print)
DATE=$(date +%Y%m%d)
TAG="apk-v$VERSION"
SHA=$(git rev-parse HEAD)
echo "release_local: $TAG from $SHA"

if gh release view "$TAG" -R "$REPO" --json assets -q '.assets[].name' 2>/dev/null | grep -q '\.apk$'; then
  fail "$TAG already has an APK; bump the version first"
fi

dart tool/whats_new.dart --version "$VERSION"
node tool/icon_gen.js
if [ "$RUN_TESTS" = 1 ]; then
  flutter analyze --no-fatal-infos
  flutter test --concurrency=1
fi

# The signing passwords and alias reach Gradle only as this one command's environment: `bws run` injects every secret
# of the machine's Bitwarden project as an environment variable by key name and never prints one. The keystore path
# is overridden to the local file (Bitwarden's ANDROID_KEYSTORE_PATH is the old Windows path).
build_apk() {
  bws run -- env ANDROID_KEYSTORE_PATH="$KEYSTORE" flutter build apk --release
}
build_apk
flutter build web --release || echo "release_local: web build failed; the release carries the APK only"

APK="${DATE}_isconl_v${VERSION}.apk"
cp build/app/outputs/flutter-apk/app-release.apk "$APK"
cp build/app/outputs/flutter-apk/app-release.apk isconl.apk
WEB=""
if [ -d build/web ]; then WEB="${DATE}_isconl_v${VERSION}_web.tar.gz"; tar -czf "$WEB" -C build/web .; fi
trap 'rm -f "$APK" isconl.apk ${WEB:+"$WEB"}' EXIT

if ! gh release view "$TAG" -R "$REPO" >/dev/null 2>&1; then
  gh release create "$TAG" -R "$REPO" --target "$SHA" --title "iSconl v$VERSION" --draft --notes-file build/whats_new.md
fi
gh release upload "$TAG" -R "$REPO" "$APK" --clobber
[ -n "$WEB" ] && gh release upload "$TAG" -R "$REPO" "$WEB" --clobber
gh release upload "$TAG" -R "$REPO" isconl.apk --clobber
gh release view "$TAG" -R "$REPO" --json assets -q '.assets[].name' | grep -q '\.apk$' || fail "the APK did not reach $TAG; left as a draft"
gh release edit "$TAG" -R "$REPO" --draft=false --latest

URL="https://github.com/$REPO/releases/latest/download/isconl.apk"
for _ in 1 2 3 4 5 6; do
  CODE=$(curl -s -o /dev/null -L -r 0-1023 -w '%{http_code}' "$URL" || true)
  case "$CODE" in 200|206) echo "release_local: $URL serves $TAG ($CODE)"; exit 0;; esac
  sleep 10
done
fail "$URL answered $CODE after publishing"
