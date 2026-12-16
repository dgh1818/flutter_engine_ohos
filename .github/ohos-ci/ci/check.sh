#!/usr/bin/env bash
set -euo pipefail
case "$MODE:$PATCHES" in check:none|check:hdr|check:both|cloud:none|cloud:hdr|cloud:both) ;; *) exit 2;; esac
[[ $FLUTTER_OHOS_BUILD_JOBS =~ ^([1-9]|[1-5][0-9]|6[0-4])$ ]]
root=$PWD
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir results
/usr/bin/python3 - "$tmp" <<'PY'
import os,sys,pathlib,json,subprocess
for path in json.load(open('tests/paths.json')).values():
    dst=pathlib.Path(sys.argv[1],path)
    dst.parent.mkdir(parents=True,exist_ok=True)
    url=f"https://raw.githubusercontent.com/{os.environ['SOURCE_REPO']}/{os.environ['TEST_SHA']}/{path}"
    subprocess.run(['curl','--retry','4','-fsSL',url,'-o',str(dst)],check=True)
PY
cd "$tmp"
sha256sum --check "$root/ci/sources.sha256"
cd "$root/results"
/usr/bin/python3 "$root/tests/test.py" "$tmp" --baseline | tee baseline.log
if [[ $PATCHES == none ]]; then exit 0; fi
for p in ohos-hdr ai-source; do
  if [[ $p == ai-source && $PATCHES != both ]]; then break; fi
  (cd "$tmp"; git apply --check "$root/tests/$p.patch"; git apply "$root/tests/$p.patch")
  if [[ $p == ohos-hdr ]]; then
    /usr/bin/python3 "$root/tests/test.py" "$tmp" | tee patched.log
  else
    /usr/bin/python3 "$root/tests/ai_test.py" "$tmp" | tee ai.log
  fi
done
