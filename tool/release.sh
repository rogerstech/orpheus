#!/usr/bin/env bash
# Publish an Orpheus release to the public binaries repo (what "Check for updates" reads).
# Run on Titan (needs gh + ssh titanapp). Usage:
#   tool/release.sh <version> [notes-file]
# Steps: checks pubspec says <version> and the commit is pushed; runs (or reuses) the GitHub
# Actions build for that commit (Windows zip, macOS dmg + zip); builds the Android APK and the
# Linux x64 tarball on TitanApp (x86, Ubuntu; the tarball holds one folder, orpheus/)
# (⛔ always there: updates only install over an APK signed with TitanApp's debug keystore);
# writes SHA256SUMS.txt; creates release v<version> in rogerstech/orpheus-releases.
set -euo pipefail
VER="${1:?version, e.g. 1.3.0}"; NOTES="${2:-}"
SRC=rogerstech/orpheus; REL=rogerstech/orpheus-releases
cd "$(dirname "$0")/.."
grep -q "^version: ${VER}+" pubspec.yaml || { echo "pubspec.yaml is not at version $VER"; exit 1; }
git diff --quiet && git diff --cached --quiet || { echo "commit your changes first"; exit 1; }
SHA=$(git rev-parse HEAD)
git fetch -q origin && [ "$(git rev-parse origin/main)" = "$SHA" ] || { echo "push main first"; exit 1; }
gh release view "v$VER" -R "$REL" >/dev/null 2>&1 && { echo "v$VER already released"; exit 1; }

RUN=$(gh run list -R "$SRC" --workflow build.yml --json databaseId,headSha,conclusion \
      --jq "[.[] | select(.headSha==\"$SHA\" and .conclusion==\"success\")][0].databaseId // empty")
if [ -z "$RUN" ]; then
  echo "building $SHA on GitHub Actions..."
  gh workflow run build.yml -R "$SRC" --ref main; sleep 15
  RUN=$(gh run list -R "$SRC" --workflow build.yml --json databaseId,headSha --jq "[.[] | select(.headSha==\"$SHA\")][0].databaseId")
  gh run watch "$RUN" -R "$SRC" --exit-status --interval 30 >/dev/null
fi
OUT=$(mktemp -d); trap 'rm -rf "$OUT"' EXIT
gh run download "$RUN" -R "$SRC" -D "$OUT/ci"
cp "$OUT"/ci/Orpheus-windows-x64/Orpheus-windows-x64.zip "$OUT"/ci/Orpheus-macos/Orpheus-macos.{dmg,zip} "$OUT/"

echo "building the Android APK on TitanApp..."
rsync -a --delete --exclude build --exclude .dart_tool ./ titanapp:build/orpheus/
ssh titanapp 'cd ~/build/orpheus && export PATH=$HOME/flutter/bin:$PATH ANDROID_HOME=$HOME/android-sdk && flutter build apk --release >/dev/null'
scp -q titanapp:build/orpheus/build/app/outputs/flutter-apk/app-release.apk "$OUT/Orpheus-android.apk"

echo "building Linux x64 on TitanApp..."
ssh titanapp 'cd ~/build/orpheus && export PATH=$HOME/flutter/bin:$PATH && flutter build linux --release >/dev/null && cd build/linux/x64/release && rm -rf pkg && mkdir pkg && cp -a bundle pkg/orpheus && tar -C pkg -czf ../../../Orpheus-linux-x64.tar.gz orpheus && rm -rf pkg'
scp -q titanapp:build/orpheus/build/Orpheus-linux-x64.tar.gz "$OUT/"

( cd "$OUT" && sha256sum Orpheus-windows-x64.zip Orpheus-macos.dmg Orpheus-macos.zip Orpheus-android.apk Orpheus-linux-x64.tar.gz > SHA256SUMS.txt && cat SHA256SUMS.txt )
[ -n "$NOTES" ] || { NOTES="$OUT/notes.md"; git log -1 --format=%B > "$NOTES"; }
gh release create "v$VER" -R "$REL" --title "Orpheus $VER" --notes-file "$NOTES" \
  "$OUT"/Orpheus-windows-x64.zip "$OUT"/Orpheus-macos.dmg "$OUT"/Orpheus-macos.zip "$OUT"/Orpheus-android.apk "$OUT"/Orpheus-linux-x64.tar.gz "$OUT"/SHA256SUMS.txt
echo "released: https://github.com/$REL/releases/tag/v$VER"
