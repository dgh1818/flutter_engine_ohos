import sys, tempfile, shutil, zipfile
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'switch'))
import engine

archive=Path(sys.argv[1]).resolve()
with tempfile.TemporaryDirectory() as tmp:
    root=Path(tmp)
    engine.ROOT=root
    sdk=root/'sdk'
    mobile=root/'mobile'
    cache=sdk/'bin/cache'
    release=cache/'artifacts/engine/ohos-arm64-release'
    exe=release/'windows-x64/gen_snapshot.exe'
    for path in [exe,release/'flutter.har',mobile/'ohos/har/flutter.har',cache/'pkg/sky_engine/old.dart',
                 cache/'artifacts/engine/common/flutter_patched_sdk_product/old.dill']:
        path.parent.mkdir(parents=True,exist_ok=True)
        path.write_bytes(b'MZ fixture')
    before=engine.hashes(engine.snapshot(dict(sdk=sdk,mobile=mobile)))
    engine.switch('preview',sdk,mobile,archive)
    assert before==engine.hashes(engine.snapshot(dict(sdk=sdk,mobile=mobile)))
    engine.switch('install',sdk,mobile,archive)
    assert exe.read_bytes()==b'MZ fixture'
    assert (cache/'pkg/sky_engine/pubspec.yaml').exists()
    assert (root/'linux-output/host_release/gen_snapshot').read_bytes()[:4]==b'\x7fELF'
    assert (release/'flutter.har').read_bytes()==(mobile/'ohos/har/flutter.har').read_bytes()!=b'MZ fixture'
    engine.switch('rollback',sdk,mobile)
    assert before==engine.hashes(engine.snapshot(dict(sdk=sdk,mobile=mobile)))
    assert not (root/'linux-output').exists()
    print('PASS preview, install, Windows tool preservation, rollback')
