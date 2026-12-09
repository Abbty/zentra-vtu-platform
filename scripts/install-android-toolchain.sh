#!/usr/bin/env bash
# Phase 11: install JDK 17 + Android SDK (user-local, no sudo).
set -e
DEV="$HOME/development"
mkdir -p "$DEV"

# --- JDK 17 (Temurin) ---
if [ ! -x "$DEV/jdk/bin/java" ]; then
  echo "== downloading JDK 17 =="
  curl -sL -o /tmp/jdk17.tar.gz \
    "https://api.adoptium.net/v3/binary/latest/17/ga/linux/x64/jdk/hotspot/normal/eclipse"
  rm -rf "$DEV/jdk-extract" "$DEV/jdk"
  mkdir -p "$DEV/jdk-extract"
  tar -xzf /tmp/jdk17.tar.gz -C "$DEV/jdk-extract"
  mv "$DEV/jdk-extract"/jdk-17* "$DEV/jdk"
  rm -rf "$DEV/jdk-extract" /tmp/jdk17.tar.gz
fi
export JAVA_HOME="$DEV/jdk"
export PATH="$JAVA_HOME/bin:$PATH"
java -version

# --- Android SDK command line tools ---
SDK="$DEV/android-sdk"
if [ ! -x "$SDK/cmdline-tools/latest/bin/sdkmanager" ]; then
  echo "== downloading Android cmdline tools =="
  curl -sL -o /tmp/cmdtools.zip \
    "https://dl.google.com/android/repository/commandlinetools-linux-11076708_latest.zip"
  rm -rf /tmp/cmdtools-extract
  mkdir -p /tmp/cmdtools-extract
  python3 -c "import zipfile; zipfile.ZipFile('/tmp/cmdtools.zip').extractall('/tmp/cmdtools-extract')"
  mkdir -p "$SDK/cmdline-tools"
  rm -rf "$SDK/cmdline-tools/latest"
  mv /tmp/cmdtools-extract/cmdline-tools "$SDK/cmdline-tools/latest"
  rm -rf /tmp/cmdtools-extract /tmp/cmdtools.zip
fi
export ANDROID_HOME="$SDK"
export ANDROID_SDK_ROOT="$SDK"
export PATH="$SDK/cmdline-tools/latest/bin:$SDK/platform-tools:$PATH"

echo "== installing SDK packages =="
yes | sdkmanager --licenses > /dev/null 2>&1 || true
sdkmanager "platform-tools" "platforms;android-36" "platforms;android-35" \
  "build-tools;36.0.0" "build-tools;35.0.0"

echo "== toolchain ready =="
ls "$SDK/platforms"
