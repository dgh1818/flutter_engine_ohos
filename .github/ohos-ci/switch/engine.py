import concurrent.futures, urllib.request, urllib.error, sys
import argparse, hashlib, io, json, os, shutil, subprocess, tarfile, tempfile, zipfile
from pathlib import Path
from datetime import datetime

REPO = 'dgh1818/flutter_engine_ohos'
BRANCH = 'oh-3.47.9-dev-hdr'
PATCHES = {'ohos-hdr.patch':'90869b3648f0acafd1b5a39d2331fcffb6ae7e1f020263210853e2772f8f952d',
           'ai-source.patch':'31d223441d3fb3704b024854e4df3ab67e34296dd9563e2084d6754b2e615fa9'}
ROOT = Path(__file__).resolve().parent

def check(ok, msg):
    if not ok:
        raise ValueError(msg)

def gh(path):
    return subprocess.check_output(['gh','api','repos/'+REPO+'/'+path])

def sha(data):
    return hashlib.sha256(data).hexdigest()

def sums(data):
    rows = [line.split() for line in data.decode().splitlines() if line.strip()]
    result = {name:h for h,name in rows}
    check(len(result)==len(rows),'Duplicate checksum')
    return result

def download(a):
    path=f"actions/artifacts/{a['id']}/zip"
    # Obtain a short-lived URL without forwarding the API token to blob storage.
    class NoRedirect(urllib.request.HTTPRedirectHandler):
        def redirect_request(self,*args):
            return None
    token=subprocess.check_output(['gh','auth','token','--hostname','github.com'],text=True).strip()
    req=urllib.request.Request('https://api.github.com/repos/'+REPO+'/'+path,headers={'Authorization':'Bearer '+token})
    try:
        with urllib.request.build_opener(NoRedirect).open(req,timeout=30) as resp:
            return resp.read()
    except urllib.error.HTTPError as e:
        if e.code!=302:
            raise
        url=e.headers['Location']
    check(url.startswith('https://'),'Unexpected artifact URL')
    size=a['size_in_bytes']
    step=1024*1024
    def part(i):
        end=min(size,i+step)-1
        for attempt in range(4):
            try:
                req=urllib.request.Request(url,headers={'Range':f'bytes={i}-{end}'})
                with urllib.request.urlopen(req,timeout=45) as resp:
                    check(resp.status==206 and resp.headers['Content-Range']==f'bytes {i}-{end}/{size}','Range mismatch')
                    block=resp.read()
                    check(len(block)==end-i+1,'Short download')
                    return block
            except Exception:
                if attempt==3:
                    raise RuntimeError(f'Download failed at byte {i}') from None
    with concurrent.futures.ThreadPoolExecutor(8) as pool:
        return b''.join(pool.map(part,range(0,size,step)))

def latest():
    for page in range(1,11):
        runs=json.loads(gh(f'actions/workflows/ohos-engine.yml/runs?branch={BRANCH}&status=success&per_page=50&page={page}'))['workflow_runs']
        for run in runs:
            if run['head_branch'] != BRANCH or run['head_repository']['full_name'] != REPO:
                continue
            rid=run['id']
            name=f"engine-{rid}-{run['run_attempt']}"
            for a in json.loads(gh(f'actions/runs/{rid}/artifacts'))['artifacts']:
                if a['expired'] or a['name'] != name:
                    continue
                print('Downloading',name,flush=True)
                data=download(a)
                check('sha256:'+sha(data)==a['digest'],'GitHub artifact digest mismatch')
                package=verify(data,run,rid)
                if package:
                    return package
        if len(runs)<50:
            break
    raise RuntimeError('No available verified both build')

def write(path,data):
    with tempfile.NamedTemporaryFile(dir=path.parent,delete=False) as f:
        tmp=Path(f.name)
        f.write(data)
    try:
        check(tmp.read_bytes()==data,str(tmp))
        os.replace(tmp,path)
    finally:
        tmp.unlink(missing_ok=True)

def verify(data,run=None,rid=None):
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        check(len(set(z.namelist()))==len(z.namelist()),'Duplicate files')
        hashes=sums(z.read('SHA256SUMS'))
        check({'manifest.json','flutter.har','libflutter.so','linux-tools.tar.gz'}<=hashes.keys(),'Incomplete package')
        for key,h in hashes.items():
            check(sha(z.read(key))==h,key)
        m=json.loads(z.read('manifest.json'))
        if run:
            check(m['SOURCE_SHA']==m['GITHUB_SHA']==run['head_sha'] and m['GITHUB_RUN_ID']==str(rid)
              and m['GITHUB_RUN_ATTEMPT']==str(run['run_attempt']) and m['MODE']=='cloud','Build provenance mismatch')
        if m['PATCHES']!='both':
            print('Skipping',m['PATCHES'])
            return None
        check('patch-hashes.txt' in hashes and sums(z.read('patch-hashes.txt'))==PATCHES,'Unexpected patches')
        har=z.read('flutter.har')
        so=z.read('libflutter.so')
        check(so[:6]==b'\x7fELF\x02\x01' and so[18:20]==b'\xb7\x00','Expected AArch64')
        for key in ('flutter.har','libflutter.so'):
            check(m['files']['ohos_release_arm64/'+key]['sha256']==hashes[key],key)
        member='package/libs/arm64-v8a/libflutter.so'
        stream=io.BytesIO(har)
        if zipfile.is_zipfile(stream):
            with zipfile.ZipFile(stream) as h:
                check(h.namelist().count(member)==1 and h.read(member)==so,'HAR mismatch')
        else:
            stream.seek(0)
            with tarfile.open(fileobj=stream) as h:
                matches=[f for f in h if f.isfile() and f.name.removeprefix('./')==member]
                check(len(matches)==1 and h.extractfile(matches[0]).read()==so,'HAR mismatch')
        check(m['har_lib_sha256']==sha(so),'SO checksum mismatch')
        print(run['html_url'] if run else m['SOURCE_SHA'],'verified',sha(har))
        return har,so,z.read("linux-tools.tar.gz"),m["files"]

def collect(package):
    check(package is not None,'Both patches required')
    har,so,tools,files=package
    sky='ohos_release_arm64/gen/dart-pkg/sky_engine/'
    sdk='ohos_release_arm64/flutter_patched_sdk/'
    names={'ohos_release_arm64/clang_x64/gen_snapshot','host_release/gen_snapshot'}
    values={'har':har,'project':har,'linux/libflutter.so':so}
    seen=set()
    with tarfile.open(fileobj=io.BytesIO(tools)) as tar:
        for entry in tar:
            name=entry.name
            check(entry.isfile() and name not in seen and name in files,name)
            check(all(part not in ('','.','..') and not part.endswith((' ','.')) and not Path(part).is_reserved()
                      for part in name.split('/')) and '\\' not in name and ':' not in name,name)
            data=tar.extractfile(entry).read()
            check(sha(data)==files[name]['sha256'],name)
            seen.add(name)
            if name in names:
                check(data[:6]==b'\x7fELF\x02\x01' and data[18:20]==b'\x3e\x00',name)
            if name.startswith(sky):
                key='sky/'+name[len(sky):]
            elif name.startswith(sdk) and name.endswith('.dill'):
                key='product/'+name[len(sdk):]
            else:
                key='linux/'+name
            values[key]=data
    check(names<=seen and 'sky/pubspec.yaml' in values and {'product/platform_strong.dill','product/vm_outline_strong.dill'}<=values.keys(),'Missing SDK files')
    check(seen==set(files)-{'ohos_release_arm64/flutter.har','ohos_release_arm64/libflutter.so'},'Tool manifest mismatch')
    check(len(set(k.lower() for k in values))==len(values),'Duplicate Windows paths')
    return values

def snapshot(paths):
    values={}
    for k,p in paths.items():
        if p.is_file():
            values[k]=p.read_bytes()
        elif p.is_dir():
            for f in p.rglob('*'):
                if f.is_file():
                    values[k+'/'+f.relative_to(p).as_posix()]=f.read_bytes()
    return values

def hashes(values):
    return {k:sha(v) for k,v in values.items()}

def apply(paths,values):
    staged=[]
    done=[]
    try:
        for k,p in paths.items():
            p.parent.mkdir(parents=True,exist_ok=True)
            tmp=Path(tempfile.mkdtemp(dir=p.parent))
            staged.append(tmp)
            if k in values:
                write(tmp/'new',values[k])
            else:
                for key,data in values.items():
                    if key.startswith(k+'/'):
                        dest=tmp/'new'/key[len(k)+1:]
                        dest.parent.mkdir(parents=True,exist_ok=True)
                        write(dest,data)
        for p,tmp in zip(paths.values(),staged):
            if p.exists():
                p.rename(tmp/'old')
            done.append((p,tmp))
            if (tmp/'new').exists():
                (tmp/'new').rename(p)
        check(hashes(snapshot(paths))==hashes(values),'Post-install mismatch')
    except BaseException:
        for p,tmp in reversed(done):
            if p.exists():
                p.rename(tmp/'failed')
            if (tmp/'old').exists():
                (tmp/'old').rename(p)
        raise
    finally:
        for tmp in staged:
            if not (tmp/'old').exists() or len(done)==len(paths) and sys.exc_info()[0] is None:
                shutil.rmtree(tmp,ignore_errors=True)

def switch(op,sdk,mobile,archive=None):
    cache=sdk/'bin/cache'
    engine=cache/'artifacts/engine'
    release=engine/'ohos-arm64-release'
    paths=dict(har=release/'flutter.har',project=mobile/'ohos/har/flutter.har',
               sky=cache/'pkg/sky_engine',product=engine/'common/flutter_patched_sdk_product',
               linux=ROOT/'linux-output')
    backups=ROOT/'backups'
    identity={k:str(p) for k,p in paths.items()}
    if op=='rollback':
        for state in sorted(backups.glob('*/state.json'),reverse=True):
            m=json.loads(state.read_text())
            if m['paths']!=identity or (state.parent/'restored').exists():
                continue
            with zipfile.ZipFile(state.parent/'backup.zip') as z:
                values={k:z.read(k) for k in z.namelist()}
            check(hashes(values)==m['old'],'Backup corrupt')
            check(hashes(snapshot(paths))==m['new'],'Installed files changed, refusing overwrite')
            apply(paths,values)
            (state.parent/'restored').touch()
            print('Restored',state)
            return
        raise RuntimeError('No matching backup')
    values=collect(verify(archive.read_bytes()) if archive else latest())
    for k,p in paths.items():
        print(k,p,sum(1 for name in values if name.split('/')[0]==k),'files')
    if op in ('verify','preview'):
        return
    with (release/'windows-x64/gen_snapshot.exe').open('rb') as f:
        check(f.read(2)==b'MZ','Missing Windows OHOS gen_snapshot.exe')
    check(all(p.exists() and not p.is_symlink() for k,p in paths.items() if k!='linux'),'Expected existing SDK and project')
    old=snapshot(paths)
    if hashes(old)==hashes(values):
        print('Already installed')
        return
    folder=backups/datetime.now().strftime('%Y%m%d-%H%M%S-%f')
    folder.mkdir(parents=True)
    with zipfile.ZipFile(folder/'backup.zip','w') as z:
        for k,data in old.items():
            z.writestr(k,data)
    with zipfile.ZipFile(folder/'backup.zip') as z:
        check(z.testzip() is None,'Backup write failed')
    state=folder/'state.json'
    write(state,json.dumps(dict(paths=identity,old=hashes(old),new=hashes(values))).encode())
    print('Backup',folder)
    try:
        apply(paths,values)
    except BaseException:
        (folder/'restored').touch()
        raise
    print('Installed',sha(values['har']))

if __name__=='__main__':
    cli=argparse.ArgumentParser()
    cli.add_argument('op',choices=['verify','preview','install','rollback'])
    cli.add_argument('archive',type=Path,nargs='?')
    cli.add_argument('--sdk',type=Path,default=Path(r'F:\fvm\versions\custom_3.47.9'))
    cli.add_argument('--mobile',type=Path,default=Path(r'F:\immich_ohos\mobile'))
    args=cli.parse_args()
    switch(args.op,args.sdk.absolute(),args.mobile.absolute(),args.archive)
