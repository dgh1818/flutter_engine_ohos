#!/usr/bin/env bash
set -euo pipefail
case "$PATCHES" in
  none) exit 0 ;;
  hdr|both) printf '%s' "$HDR_DATA" | base64 -d >tests/ohos-hdr.patch ;;
  *) exit 2 ;;
esac
if [[ $PATCHES == both ]]; then
  printf '%s' "$AI_DATA" | base64 -d >tests/ai-source.patch
  sha256sum -c ci/patches.sha256
else
  grep -F 'tests/ohos-hdr.patch' ci/patches.sha256 | sha256sum -c -
fi
