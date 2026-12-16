import io,json,os,subprocess,sys,tarfile,tempfile,time,zipfile
from pathlib import Path
with tempfile.TemporaryDirectory() as tmp:
    out=Path(tmp)
    arm=out/'ohos_release_arm64'
    for d in ('clang_x64','flutter_patched_sdk','gen/dart-pkg/sky_engine'):
        (arm/d).mkdir(parents=True)
    (out/'host_release').mkdir()
    def elf(machine):
        return b'\x7fELF\x02\x01'+bytes(12)+machine.to_bytes(2,'little')+bytes(250)
    so=arm/'libflutter.so'
    so.write_bytes(elf(183))
    (arm/'clang_x64/gen_snapshot').write_bytes(elf(62))
    (out/'host_release/gen_snapshot').write_bytes(elf(62))
    (arm/'flutter_patched_sdk/platform.dill').write_bytes(b'fixture')
    (arm/'gen/dart-pkg/sky_engine/foo.dart').write_bytes(b'fixture')
    har=arm/'flutter.har'
    name='package/libs/arm64-v8a/libflutter.so'
    for case in ('zip','tar','mismatch','wrong-arch','stale','missing'):
        dst=out/case
        dst.mkdir()
        so.write_bytes(elf(62 if case=='wrong-arch' else 183))
        if case=='tar':
            with tarfile.open(har,'w:gz') as t:
                t.add(so,arcname=name)
        else:
            with zipfile.ZipFile(har,'w') as z:
                z.writestr(name,b'bad' if case=='mismatch' else so.read_bytes())
        if case=='stale': os.utime(har,(1,1))
        if case=='missing': (arm/'clang_x64/gen_snapshot').unlink()
        now=str(int(time.time()))
        r=subprocess.run([sys.executable,'ci/verify.py',out,dst,now,now],env=dict(os.environ,MODE='cloud'),capture_output=True)
        assert (r.returncode==0)==(case in ('zip','tar')),(case,r.stderr)
        if r.returncode==0:
            subprocess.run(['sha256sum','-c','SHA256SUMS'],cwd=dst,check=True)
        print('PASS',case)
