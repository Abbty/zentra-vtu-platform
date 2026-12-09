#!/usr/bin/env bash
# Manual Android SDK install via curl (sdkmanager's Java HTTP stack
# cannot tunnel through this sandbox's authenticated proxy; curl can).
# Layout produced matches what sdkmanager would create.
set -e
SDK="$HOME/development/android-sdk"
BASE="https://dl.google.com/android/repository"
mkdir -p "$SDK/platforms" "$SDK/build-tools" /tmp/sdkdl
cd /tmp/sdkdl

dl() { # $1 = zip name
  if [ ! -f "$1" ]; then echo "== downloading $1 =="; curl -sL -O "$BASE/$1"; fi
}
dl platform-36-ext19_r01.zip
dl platform-35-ext15_r01.zip
dl build-tools_r36_linux.zip
dl build-tools_r35_linux.zip
dl platform-tools_r37.0.3-linux.zip

extract() { # $1 = zip, $2 = dest dir
  rm -rf "$2.tmp" && mkdir -p "$2.tmp"
  python3 -c "import zipfile,sys; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])" "$1" "$2.tmp"
  # zips contain a single top folder; move its contents into dest
  inner=$(find "$2.tmp" -mindepth 1 -maxdepth 1 -type d | head -1)
  rm -rf "$2" && mkdir -p "$2"
  cp -r "$inner"/. "$2"/
  rm -rf "$2.tmp"
  chmod -R +x "$2" 2>/dev/null || true
}
extract platform-36-ext19_r01.zip "$SDK/platforms/android-36"
extract platform-35-ext15_r01.zip "$SDK/platforms/android-35"
extract build-tools_r36_linux.zip "$SDK/build-tools/36.0.0"
extract build-tools_r35_linux.zip "$SDK/build-tools/35.0.0"
extract platform-tools_r37.0.3-linux.zip "$SDK/platform-tools"
chmod -R +x "$SDK/platform-tools" "$SDK/build-tools"

# License acceptance hashes (the same values sdkmanager records when
# the SDK licenses are accepted).
mkdir -p "$SDK/licenses"
printf "\n8933bad161af4178b1185d1a37fbf41ea5269c55\nd56f5187479451eabf01fb78af6dfcb131a6481e\n24333f8a63b6825ea9c5514f83c2829b004d1fee\n" > "$SDK/licenses/android-sdk-license"
printf "\n84831b9409646a918e30573bab4c9c91346d8abd\n" > "$SDK/licenses/android-sdk-preview-license"

echo "== SDK layout =="
ls "$SDK/platforms" "$SDK/build-tools"
"$SDK/platform-tools/adb" --version | head -1
