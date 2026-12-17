#!/usr/bin/env bash
set -eo pipefail
root=$PWD
jobs=$FLUTTER_OHOS_BUILD_JOBS
[[ $jobs =~ ^([1-9]|[1-5][0-9]|6[0-4])$ && $(uname -sm) == 'Linux x86_64' ]]
[[ $MODE == cloud ]]
export JAVA_HOME="${JAVA_HOME_17_X64:?}"
export PATH="$JAVA_HOME/bin:$PATH"
tools=${OHOS_TOOLS:?}
tmp="${RUNNER_TEMP:?}/ohos-engine"
mkdir "$tmp"
trap 'rm -rf -- "$tmp"' EXIT
src=$tmp/flutter
df -h "$tmp"
export DEPOT_TOOLS_UPDATE=0
git clone --no-checkout --filter=blob:none https://chromium.googlesource.com/chromium/tools/depot_tools.git "$tmp/depot_tools"
git -C "$tmp/depot_tools" checkout --detach 580b4ff3f5cd0dcaa2eacda28cefe0f45320e8f7
export PATH="$tmp/depot_tools:$PATH"

git init -q "$src"
git -C "$src" remote add origin "https://github.com/$SOURCE_REPO.git"
git -C "$src" fetch --depth=1 origin "$SOURCE_SHA"
git -C "$src" checkout --detach FETCH_HEAD
set -u
export FLUTTER_OHOS_ROOT="$src" FLUTTER_OHOS_BUILD_JOBS="$jobs"
export DEVECO_SDK_HOME="$tools/sdk"
export OHOS_NDK_HOME="$DEVECO_SDK_HOME/default/openharmony/native"
export PATH="$tools/bin:$tools/hvigor/bin:$tools/ohpm/bin:$tools/tool/node/bin:$tools/node/bin:$src/bin:$PATH"
hash -r
[[ $(command -v hvigorw) == "$tools/"* ]]
for cmd in node ohpm hvigorw java ninja gclient; do command -v "$cmd"; done
node --version
java -version
touch "$HOME/.npmrc"
npm config set registry https://repo.huaweicloud.com/repository/npm/
npm config set @ohos:registry https://repo.harmonyos.com/npm/
npm config set @huawei:registry https://repo.harmonyos.com/npm/
ohpm config set registry https://ohpm.openharmony.cn/ohpm/
ohpm --version
test -x "$OHOS_NDK_HOME/llvm/bin/clang"
test -d "$OHOS_NDK_HOME/sysroot"
if [[ ! -x $DEVECO_SDK_HOME/default/hms/native/BiSheng/bin/clang ]]; then
  echo 'Required BiSheng clang missing from SDK' >&2
  exit 1
fi
cd "$src"
[[ $(git rev-parse HEAD) == "$SOURCE_SHA" ]]
if [[ $MODE == cloud ]]; then
  sed "s|https://gitcode.com/openharmony-tpc/flutter_flutter.git|https://github.com/$SOURCE_REPO.git|" engine/scripts/ohos.gclient >.gclient
  echo >>.gclient
  echo 'solutions[0]["custom_vars"] = {"download_fuchsia_deps": False, "setup_githooks": False}' >>.gclient
  grep -q 'DEPS_ohos' .gclient
  grep -Fq "$SOURCE_REPO" .gclient
  df -h .
  gclient sync --no-history -j "$jobs"
  df -h .
  [[ $(git rev-parse HEAD) == "$SOURCE_SHA" ]]
  if [[ $PATCHES != none ]]; then sha256sum -c "$root/ci/sources.sha256"; fi
  for f in engine/src/flutter/tools/gn engine/src/.gn; do
    if grep -q vpython3 "$f"; then sed -i 's/vpython3/python3/g' "$f"; fi
  done
  (cd engine/src; python3 ./flutter/tools/pub_get_offline.py)
  case "$PATCHES" in
    none) ;;
    hdr|both)
      git apply --check "$root/tests/ohos-hdr.patch"
      git apply "$root/tests/ohos-hdr.patch"
      if [[ $PATCHES == both ]]; then
        git apply --check "$root/tests/ai-source.patch"
        git apply "$root/tests/ai-source.patch"
      fi ;;
    *) exit 2 ;;
  esac
fi
# Probe only the unsupported OHOS warning exception. Keep -Werror.
cxx="$DEVECO_SDK_HOME/default/hms/native/BiSheng/bin/clang++"
"$cxx" --version
compiler_gn=engine/src/build/config/compiler/BUILD.gn
warning=-Wno-error=float-to-int-overflow
probe=("$cxx" --target=aarch64-linux-ohos -Werror -x c++ -fsyntax-only -)
"${probe[@]}" </dev/null
if grep -Fq -- "$warning" "$compiler_gn" &&
   ! "${probe[@]}" "$warning" </dev/null 2>"$tmp/diagnostic"; then
  cat "$tmp/diagnostic"
  grep -Eq 'unknown warning option.*float-to-int-overflow' "$tmp/diagnostic"
  sed -i '/^[[:space:]]*"-Wno-error=float-to-int-overflow",[[:space:]]*$/d' "$compiler_gn"
  if grep -Fq -- "$warning" "$compiler_gn"; then exit 1; fi
  echo "::notice::Omitted unsupported float-to-int-overflow exception on this SDK"
fi
git diff --binary HEAD -- "$compiler_gn" engine/src/.gn engine/src/flutter/tools/gn >"$tmp/engine.diff"
if [[ $PATCHES != none ]]; then
  sha256sum "$root/tests/"*.patch | sed 's|  .*/|  |' >"$tmp/patch-hashes.txt"
fi
cd "$src/engine"
( cd src/flutter/shell/platform/ohos/flutter_embedding && ohpm install )
# Keep the OHOS default graph. Request only shipped host tools and dill outputs.
export OHOS_CI_HOST_FILES="$root/ci/host-release.txt"
python3 - <<'PY'
from pathlib import Path
p = Path("src/flutter/attachment/scripts/ohos.py")
src = p.read_text()
old = '  runCommand(f"ninja -C src/out/{outputName}{ninjaJobsArgument()}")'
assert src.count(old) == 1
p.write_text(src.replace(old, """  from pathlib import Path
  import shlex
  out = Path("src/out") / outputName
  files = Path(os.environ["OHOS_CI_HOST_FILES"]).read_text().splitlines()
  cmd = f"ninja -C {out}{ninjaJobsArgument()}"
  targets = subprocess.check_output(["ninja", "-C", str(out), "-t", "targets", "all"], text=True)
  available = {line.rsplit(": ", 1)[0].removeprefix("./") for line in targets.splitlines()}
  selected = [f for f in files if f in available]
  if selected:
    runCommand(cmd + " " + shlex.join(selected), checkCode=True)
  missing = [f for f in files if not (out / f).is_file()]
  if missing:
    print("Falling back to full host graph for", missing, flush=True)
    runCommand(cmd, checkCode=True)
  assert all((out / f).is_file() for f in files)"""))
PY
export NINJA_REPORT="$root/measurements"
python3 "$root/ci/ninja_state.py" prepare
mkdir "$tmp/trace"
cat > "$tmp/trace/ninja" <<'EOF'
#!/bin/bash
exec /usr/bin/ninja -d explain "$@"
EOF
chmod +x "$tmp/trace/ninja"
start=$(date +%s)
echo "::notice::Starting OHOS ARM64 target and Linux host at $SOURCE_SHA"
export CCACHE_DIR="${RUNNER_TEMP:?}/ohos-ccache"
export CCACHE_MAXSIZE=6G CCACHE_COMPILERCHECK=content
mkdir -p "$CCACHE_DIR"
ccache --zero-stats
# Cache hits can replay many megabytes of warnings in seconds.
log="$tmp/compile.log"
(
  while sleep 60; do
    echo "Compile elapsed: $(( $(date +%s) - start ))s"
    tail -c 8192 "$log" | tail -n 2 | cut -c 1-200
    free -h
    df -h .
    ccache --show-stats | head -n 10 || true
  done
) &
monitor=$!
rc=0
PATH="$tmp/trace:$PATH" ./ohos -t release --use-ccache >"$log" 2>&1 || rc=$?
kill "$monitor" 2>/dev/null || true
gzip -c "$log" > "$NINJA_REPORT/compile.log.gz"
if ((rc)); then
  grep -E 'FAILED:|fatal error:|error:|Killed' "$log" | cut -c 1-400 | tail -n 60 || true
  tail -n 80 "$log" | cut -c 1-400
  exit "$rc"
fi
tail -n 6 "$log" | cut -c 1-400
export PATH="$tools/bin:$tools/hvigor/bin:$PATH"
hash -r
har_start=$(date +%s)
echo "::notice::Building HAR"
./ohos -n har -t release --use-ccache
har_end=$(date +%s)
[[ $(git rev-parse HEAD) == "$SOURCE_SHA" ]]
mkdir "$root/dist"
cp "$NINJA_REPORT/compile.log.gz" "$root/dist/"
python3 "$root/ci/ninja_state.py" finish "$log"
for dir in ohos_release_arm64 host_release; do
  gzip -c "src/out/$dir/.ninja_log" >"$root/dist/$dir.ninja_log.gz"
done
touch "$tmp/patch-hashes.txt"
cp "$tmp/patch-hashes.txt" "$root/dist/"
{
  echo "Engine + host: $((har_start-start)) seconds"
  echo "HAR: $((har_end-har_start)) seconds"
  ccache --show-stats
  du -sh "$CCACHE_DIR"
} | tee "$root/dist/build-stats.txt" >> "$GITHUB_STEP_SUMMARY"
for dir in ohos_release_arm64 host_release; do
  ninja -C "src/out/$dir" -t commands | awk -v dir="$dir" '
    /ccache/ && / -c / && /clang/ {
      if (dir=="ohos_release_arm64" && $0 !~ /aarch64|arm64-linux|BiSheng/) next
      if (++n==1) print dir ": " $0
    }
    END { print dir " ccache commands: " n+0; if (!n) exit 1 }
  ' | tee -a "$root/dist/ninja-ccache.txt"
done
cp "$tmp/engine.diff" "$root/dist/engine.diff"
python3 "$root/ci/verify.py" "$PWD/src/out" "$root/dist" "$start" "$har_start"

cp "$root/dist/"{*.ninja_log.gz,build-stats.txt,ninja-ccache.txt,manifest.json} "$NINJA_REPORT/"
if [[ $NINJA_PROBE != true && $NINJA_EXACT != true ]]; then
  python3 "$root/ci/ninja_state.py" save
fi
