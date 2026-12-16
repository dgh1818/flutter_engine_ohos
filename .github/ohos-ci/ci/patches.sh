#!/usr/bin/env bash
set -euo pipefail
stage() {
  if [[ -n $2 ]]; then
    printf '%s' "$2" | base64 -d >"tests/$1.patch"
  else
    cp "patches/$1.patch" "tests/$1.patch"
  fi
}
case "$PATCHES" in
  none) exit 0 ;;
  hdr|both) stage ohos-hdr "${HDR_DATA:-}" ;;
  *) exit 2 ;;
esac
if [[ $PATCHES == both ]]; then
  stage ai-source "${AI_DATA:-}"
  sha256sum -c ci/patches.sha256
else
  grep -F 'tests/ohos-hdr.patch' ci/patches.sha256 | sha256sum -c -
fi
