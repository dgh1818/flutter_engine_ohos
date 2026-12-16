#!/usr/bin/env bash
set -euo pipefail
base_url=https://github.com/zhongdaiqi/command-line-tools-for-hmos/releases/download/clt-26.0.0.851
asset=commandline-tools-linux-x64-26.0.0.851
sha=ab604bd92721d5cbcafd154e6461d46b9f1b105e7b89eab04a9d046681198082
tmp=$(mktemp -d "$RUNNER_TEMP/sdk.XXXXXXXX")
cd "$tmp"
for part in aa ab; do
  file="$asset.part_$part"
  curl --proto '=https' --proto-redir '=https' -fsSL --retry 4 "$base_url/$file" -o "$file"
done
echo "58cf09ea8882785fba6f7156a6be426b27390ad113cc1506c86bd25616fdb805  $asset.part_aa" | sha256sum -c -
echo "c454ffa7ebb318dbf70dff8b7a1281de565cec3751c5b498f40f7f9500872fe6  $asset.part_ab" | sha256sum -c -
cat "$asset.part_aa" "$asset.part_ab" > "$asset.zip"
echo "$sha  $asset.zip" | sha256sum -c -
rm -- "$asset.part_aa" "$asset.part_ab"
unzip -q "$asset.zip"
rm -- "$asset.zip"
base=$tmp/command-line-tools
test -d "$base/sdk/default"
echo "OHOS_TOOLS=$base" >>"$GITHUB_ENV"
echo "CLI_SHA256=$sha" >>"$GITHUB_ENV"
