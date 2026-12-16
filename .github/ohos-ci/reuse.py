"""Reuse a successful release without relinking. Never execute files from the archive."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import zipfile

env = os.environ
repo = env['GITHUB_REPOSITORY']
sha = env['GITHUB_SHA']


def api(path):
    return json.loads(subprocess.check_output(['gh', 'api', f'repos/{repo}/{path}']))


def tree(ref):
    result = api('git/trees/' + ref)
    if result['truncated']:
        raise ValueError('Incomplete tree')
    return {item['path']: (item['mode'], item['sha']) for item in result['tree']}


def inputs(ref):
    root = tree(ref)
    github = tree(root.pop('.github')[1])
    recipe = tree(github['workflows'][1])['ohos-engine.yml'][1]
    # The initial reuse-only workflow change did not change any build steps.
    if recipe == '4a32a62fb4846e5ade74b1eb023961ed98360792':
        recipe = 'd62d10fba187b200793f4a7e6f06c4b6aa268c36'
    ci = tree(github['ohos-ci'][1])
    return root, recipe, ci['ci'], ci['patches'], ci['tests']


def digest(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


def restore(run, artifact, tmp):
    archive = tmp / 'release.zip'
    with archive.open('wb') as stream:
        subprocess.run(['gh', 'api', f"repos/{repo}/actions/artifacts/{artifact['id']}/zip"],
                       stdout=stream, timeout=300, check=True)
    require('sha256:' + digest(archive) == artifact['digest'], 'Artifact digest mismatch')
    out = tmp / 'dist'
    out.mkdir()
    with zipfile.ZipFile(archive) as z:
        names = z.namelist()
        require(len(names) == len(set(names)) and all(Path(k).name == k and k not in ('.','..') for k in names),
                'Invalid archive layout')
        m = json.loads(z.read('manifest.json'))
        require(m['MODE'] == 'cloud' and m['GITHUB_SHA'] == m['SOURCE_SHA'] == run['head_sha']
                and m['GITHUB_RUN_ID'] == str(run['id']) and m['GITHUB_RUN_ATTEMPT'] == str(run['run_attempt']),
                'Run identity mismatch')
        if m['PATCHES'] != env['PATCHES'] or m['FLUTTER_OHOS_BUILD_JOBS'] != env['FLUTTER_OHOS_BUILD_JOBS']:
            return False
        expected = {p.name: digest(p) for p in Path('tests').glob('*.patch')}
        actual = {name: h for h, name in (line.split() for line in z.read('patch-hashes.txt').decode().splitlines())}
        require(actual == expected, 'Patch mismatch')
        sums = {name: h for h, name in (line.split() for line in z.read('SHA256SUMS').decode().splitlines())}
        require(set(sums) == set(names) - {'SHA256SUMS'} and
                {'flutter.har','libflutter.so','linux-tools.tar.gz','manifest.json','patch-hashes.txt'} <= sums.keys(),
                'Incomplete release')
        for name, h in sums.items():
            with z.open(name) as src, (out / name).open('wb') as dest:
                shutil.copyfileobj(src, dest, 1024*1024)
            require(digest(out / name) == h, name)
    require(sums['libflutter.so'] == m['har_lib_sha256'], 'Library mismatch')
    origin = m.get('built_from') or {k: m[k] for k in ('SOURCE_SHA','GITHUB_RUN_ID','GITHUB_RUN_ATTEMPT','start','har_start')}
    m.update(built_from=origin, reused=True, reused_artifact_id=artifact['id'])
    for key in ('SOURCE_SHA','GITHUB_SHA','GITHUB_RUN_ID','GITHUB_RUN_ATTEMPT'):
        m[key] = env[key]
    (out / 'manifest.json').write_text(json.dumps(m, indent=2)+'\n')
    if not (out / 'original-build-stats.txt').exists():
        (out / 'build-stats.txt').rename(out / 'original-build-stats.txt')
    msg = (f"Reused binaries from https://github.com/{repo}/actions/runs/{origin['GITHUB_RUN_ID']} "
           f"at {origin['SOURCE_SHA']}. Ninja and linker calls: 0. Timings and logs refer to the original build.")
    (out / 'build-stats.txt').write_text(msg+'\n')
    (out / 'SHA256SUMS').write_text(''.join(f'{digest(p)}  {p.name}\n' for p in sorted(out.iterdir())))
    print(msg)
    with open(env['GITHUB_STEP_SUMMARY'], 'a') as summary:
        print(msg, file=summary)
    out.rename('dist')
    with open(env['GITHUB_OUTPUT'], 'a') as output:
        print('hit=true', file=output)
    return True


def main():
    branch = env['GITHUB_REF_NAME']
    current = inputs(sha)
    runs = api(f'actions/workflows/ohos-engine.yml/runs?branch={branch}&status=success&per_page=20')
    for run in runs['workflow_runs']:
        if run['head_repository']['full_name'] != repo or run['event'] not in ('push','workflow_dispatch'):
            continue
        name = f"engine-{run['id']}-{run['run_attempt']}"
        artifacts = api(f"actions/runs/{run['id']}/artifacts")['artifacts']
        artifact = next((a for a in artifacts if a['name'] == name and not a['expired']), None)
        if not artifact:
            continue
        if run['head_sha'] != sha and inputs(run['head_sha']) != current:
            break
        with tempfile.TemporaryDirectory(dir='.') as tmp:
            if restore(run, artifact, Path(tmp)):
                return
    print('No matching release. Building with compiler cache.')


if __name__ == '__main__':
    try:
        main()
    except Exception as e:
        if Path('dist').exists():
            raise
        print(f'::warning::Cannot reuse release ({e}). Building with compiler cache.')
