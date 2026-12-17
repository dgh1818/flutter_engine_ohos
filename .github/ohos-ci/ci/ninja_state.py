"""Snapshot Ninja outputs and restore timestamps only for byte-identical inputs."""
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import time

engine = Path.cwd()
cache = Path(os.environ["RUNNER_TEMP"]) / "ohos-ninja"
report = Path(os.environ["NINJA_REPORT"])
out = engine / "src/out"
dirs = ("ohos_release_arm64", "host_release")
probe = os.environ.get("NINJA_PROBE") == "true"
so = out / dirs[0] / "libflutter.so"
obj = out / dirs[0] / "obj/flutter/shell/platform/ohos/flutter_ohos_sources.ohos_image_generator.o"
archive = cache / "out.tar"
state = report / "state.json"


def digest(p):
    with p.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def scan(previous):
    files = {}
    changed = []
    roots = (engine.parent, Path(os.environ["DEVECO_SDK_HOME"]))
    for root in roots:
        for folder, subdirs, names in os.walk(root):
            subdirs[:] = [d for d in subdirs if d != ".git" and os.path.join(folder, d) != str(out)]
            for name in names:
                if name == ".git":
                    continue
                p = Path(folder, name)
                if not p.is_file():
                    continue
                key = str(p)
                st = p.stat()
                data = [st.st_mode, st.st_size, digest(p)]
                prior = previous.get(key)
                if prior and data == prior[:3]:
                    stamp = prior[3]
                    if stamp != st.st_mtime_ns:
                        os.utime(p, ns=(st.st_atime_ns, stamp))
                else:
                    stamp = st.st_mtime_ns
                    if previous:
                        changed.append(key)
                        stamp = time.time_ns()
                        os.utime(p, ns=(st.st_atime_ns, stamp))
                files[key] = data + [stamp]
    return files, changed


def prepare():
    report.mkdir(exist_ok=True)
    start = time.monotonic()
    old = {}
    if archive.exists():
        try:
            old = json.loads((cache / "inputs.json").read_text())
            if old["sdk"] != os.environ["CLI_SHA256"] or old["tar"] != digest(archive):
                raise ValueError("archive mismatch")
        except (OSError, KeyError, ValueError) as error:
            print("Ignoring invalid Ninja cache:", error)
            old = {}
    if probe:
        if not old or old["sha"] != os.environ["SOURCE_SHA"]:
            raise SystemExit("Probe requires a verified cache from this revision")
        source = engine / "src/flutter/shell/platform/ohos/ohos_image_generator.cpp"
        text = source.read_bytes()
        before = b"OhosColorSpaceIsLimitedRgb(pixelmap_->color_space_));"
        if text.count(before) != 1:
            raise SystemExit("Unexpected HDR source")
        source.write_bytes(text.replace(before, before.replace(b"Rgb", b"Hdr")))
        (report / "probe.diff").write_bytes(subprocess.check_output(["git", "diff", "--", str(source)]))
    files, changed = scan(old.get("files", {}))
    removed = old.get("files", {}).keys() - files.keys()
    # A changed include set can invalidate dependencies that Ninja never observed.
    if old and any(p.endswith((".h", ".hpp", ".inc", ".hh", ".inl", ".gn", ".gni"))
                   for p in old["files"].keys() ^ files.keys()):
        print("Header or build file set changed, discarding outputs")
        old = {}
    restored = False
    if old:
        staging = engine / "src/.ninja-restore"
        staging.mkdir()
        try:
            subprocess.run(["tar", "-xf", archive, "-C", staging], check=True)
            for directory in dirs:
                for name in (".ninja_deps", ".ninja_log", "build.ninja"):
                    if not (staging / directory / name).is_file():
                        raise ValueError(name)
            out.mkdir(exist_ok=True)
            for directory in dirs:
                if (out / directory).exists():
                    raise ValueError(f"Unexpected existing {directory}")
            for directory in dirs:
                (staging / directory).rename(out / directory)
            restored = True
        except (ValueError, subprocess.CalledProcessError) as error:
            print("Discarding incomplete snapshot:", error)
        finally:
            shutil.rmtree(staging)
    if probe and not restored:
        raise SystemExit("Probe could not restore both output trees")
    cache.mkdir(exist_ok=True)
    archive.unlink(missing_ok=True)
    meta = dict(restored=restored, previous=old.get("run"), inputs=len(files),
                changed=len(changed), removed=len(removed), seconds=round(time.monotonic()-start, 2))
    if restored:
        meta.update(old_so=digest(so), old_obj=digest(obj))
    state.write_text(json.dumps(meta, indent=2))
    (report / "changed.txt").write_text("\n".join(sorted(changed + list(removed))))
    (cache / "inputs.json").write_text(json.dumps(dict(files=files, sha=os.environ["SOURCE_SHA"],
        sdk=os.environ["CLI_SHA256"], run=os.environ["GITHUB_RUN_ID"])))
    print("Ninja restore", meta, flush=True)


def finish():
    meta = json.loads(state.read_text())
    meta.update(new_so=digest(so), new_obj=digest(obj))
    data = Path(sys.argv[2]).read_text(errors="replace").splitlines()
    tasks = [l for l in data if re.match(r"^\[\d+/\d+\] ", l)]
    (report / "tasks.txt").write_text("\n".join(tasks))
    actions = [l for l in tasks if re.search(r"\] (CC|CXX|ASM|LINK|SOLINK|AR) ", l)]
    (report / "compile-link.txt").write_text("\n".join(actions))
    meta.update(tasks=len(tasks), compile_link=len(actions))
    state.write_text(json.dumps(meta, indent=2))
    print("Ninja results", meta)
    if probe and (meta["old_so"] == meta["new_so"] or meta["old_obj"] == meta["new_obj"]):
        raise SystemExit("HDR probe did not change both the object and libflutter.so")


def save():
    start = time.monotonic()
    subprocess.run(["du", "-sh", *(out / d for d in dirs)])
    subprocess.run(["tar", "--format=posix", "-cf", archive, "-C", out, *dirs], check=True)
    p = cache / "inputs.json"
    inputs = json.loads(p.read_text())
    inputs["tar"] = digest(archive)
    p.write_text(json.dumps(inputs))
    print(f"Ninja archive: {archive.stat().st_size} bytes, {time.monotonic()-start:.1f}s")


if __name__ == "__main__":
    {"prepare": prepare, "finish": finish, "save": save}[sys.argv[1]]()
