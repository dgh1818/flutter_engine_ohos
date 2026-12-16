#!/usr/bin/env bash
set -euo pipefail
asset=commandline-tools-linux-x64-6.0.0.868.zip
url="https://github.com/libpag/ohos-sdk/releases/download/6.0.0.868/$asset"
sha=a8b268d846cd4b70e04a03c7fbe7c25ab25284bc9c3f7427c3ddc44b23371d58
tmp=$(mktemp -d "$RUNNER_TEMP/sdk.XXXXXXXX")
cd "$tmp"
curl --proto '=https' --proto-redir '=https' -fsSL --retry 4 "$url" -o "$asset"
echo "$sha  $asset" | sha256sum -c -
unzip -q "$asset"
rm -- "$asset"
base=$tmp/command-line-tools
test -d "$base/sdk/default"
echo "OHOS_TOOLS=$base" >>"$GITHUB_ENV"
echo "CLI_SHA256=$sha" >>"$GITHUB_ENV"
