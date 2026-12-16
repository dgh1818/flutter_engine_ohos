#!/usr/bin/env bash
set -euo pipefail
[[ $RUNNER_KIND == github-hosted && $(uname -sm) == "Linux x86_64" ]] || exit 2
df -h /
# Only disposable GitHub-hosted VM images. Retain Java, Node, Python and compilers.
if (( $(df --output=avail -BG / | tail -1 | tr -dc '0-9') < 90 )); then
  sudo rm -rf -- /usr/local/lib/android /usr/share/dotnet /opt/ghc /usr/local/.ghcup /usr/share/swift
fi
sudo apt-get update
sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y \
  git curl ca-certificates unzip zip xz-utils zstd python3 python3-venv python3-pip \
  pkg-config ccache ninja-build g++-multilib build-essential clang cmake openjdk-17-jdk-headless \
  libgtk-3-dev libx11-dev libgl1-mesa-dev libfontconfig1-dev libfreetype-dev \
  libasound2-dev libssl-dev libcurl4-openssl-dev liblzma-dev libxml2-dev \
  libxrandr-dev libxi-dev libxinerama-dev libxcursor-dev libxkbcommon-dev \
  libgbm-dev libglu1-mesa-dev libunwind-dev libtool rsync
df -h /
free -h

# Keep headroom for overlapping release link steps on disposable hosted VMs.
if (( $(df --output=avail -BG / | tail -1 | tr -dc '0-9') > 85 )); then
  swap="$RUNNER_TEMP/ohos.swap"
  sudo install -m 600 /dev/null "$swap"
  sudo fallocate -l 10G "$swap"
  sudo mkswap "$swap"
  sudo swapon "$swap" || echo "::warning::Extra swap unavailable"
  free -h
fi
