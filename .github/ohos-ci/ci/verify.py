import hashlib,json,os,sys,tarfile,zipfile,shutil
from pathlib import Path

def require(ok, msg):
    if not ok:
        raise SystemExit(msg)

def digest(stream):
    h=hashlib.sha256()
    for block in iter(lambda:stream.read(1024*1024),b''):
        h.update(block)
    return h.hexdigest()

def sha(p):
    with p.open('rb') as f:
        return digest(f)

out,dist=map(Path,sys.argv[1:3])
start,har_start=map(int,sys.argv[3:])
target=out/'ohos_release_arm64'
host=out/'host_release'
har=target/'flutter.har'
so=target/'libflutter.so'
snap=target/'clang_x64/gen_snapshot'
items=[har,so,snap,host/'gen_snapshot']
for directory,pattern in [(target/'flutter_patched_sdk','*.dill'),(target/'gen/dart-pkg/sky_engine','*.dart')]:
    files=sorted(directory.rglob('*'))
    require(any(directory.rglob(pattern)),f'Missing {directory}/{pattern}')
    items.extend(p for p in files if p.is_file())
# Keep tools under their Linux output paths. Never map these to Windows executables.
for base in (target,host):
    items.extend(sorted(p for p in base.rglob('*.dill') if p.is_file() and p not in items))
for name in ('dart','dartaotruntime','dartvm','frontend_server_aot.dart.snapshot',
             'frontend_server.dart.snapshot','impellerc','font-subset','const_finder.dart.snapshot',
             'icudtl.dat','flutter_tester','libtessellator.so','libpath_ops.so'):
    if (host/name).is_file():
        items.append(host/name)
manifest={}
for p in items:
    st=p.stat()
    require(st.st_size>0 or p.suffix not in ('.so','.har','.dill',''),f'Empty {p}')
    if p==har or (os.environ['MODE']=='cloud' and p==so):
        if st.st_mtime < (har_start if p==har else start)-2:
            report=os.getenv('NINJA_REPORT')
            state=json.loads((Path(report)/'state.json').read_text()) if report else {}
            require(p==so and state.get('restored') and state['old_so']==sha(p),f'Stale {p}')
    manifest[str(p.relative_to(out))]=dict(bytes=st.st_size,mtime_ns=st.st_mtime_ns,sha256=sha(p),predates_build=st.st_mtime<start)
for p,machine in [(so,183),(snap,62),(host/'gen_snapshot',62)]:
    with p.open('rb') as f:
        header=f.read(20)
    require(header[:6]==b'\x7fELF\x02\x01' and int.from_bytes(header[18:20],'little')==machine,f'Wrong ELF {p}')
member='package/libs/arm64-v8a/libflutter.so'
if zipfile.is_zipfile(har):
    with zipfile.ZipFile(har) as z:
        require(z.namelist().count(member)==1,'Missing or duplicate HAR member')
        with z.open(member) as stream:
            inner=digest(stream)
else:
    with tarfile.open(har,'r:*') as t:
        matches=[x for x in t if x.name.removeprefix('./')==member and x.isfile()]
        require(len(matches)==1,'Missing or duplicate HAR member')
        with t.extractfile(matches[0]) as stream:
            inner=digest(stream)
require(inner==sha(so),'HAR libflutter.so mismatch')
meta={k:os.getenv(k) for k in ('CLI_SHA256','SOURCE_SHA','MODE','PATCHES','FLUTTER_OHOS_BUILD_JOBS','GITHUB_SHA','GITHUB_RUN_ID','GITHUB_RUN_ATTEMPT')}
meta.update(start=start,har_start=har_start,har_lib_sha256=inner,files=manifest)
(dist/'manifest.json').write_text(json.dumps(meta,indent=2)+'\n')
for p in (har,so):
    shutil.copy2(p,dist/p.name)
with tarfile.open(dist/'linux-tools.tar.gz','w:gz') as bundle:
    for p in items[2:]:
        bundle.dereference=True
        bundle.add(p,arcname=str(p.relative_to(out)),recursive=False)
with (dist/'SHA256SUMS').open('w') as f:
    for p in sorted(dist.iterdir()):
        if p.name!='SHA256SUMS':
            print(sha(p),p.name,sep='  ',file=f)
print('Verified ARM64 libflutter.so inside HAR:',inner)
