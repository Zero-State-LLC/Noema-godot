#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
frames=$(realpath "${1:?supply the reviewed Mill public recording folder}")
case "${2:-mill}" in
  mill) count=162; end=396; title=Mill ;;
  foundry) count=64; end=165; title=Foundry ;;
  *) exit 2 ;;
esac
mkdir -p build
root=$PWD
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cp *.gd project.godot watch.tscn export_presets.cfg "$work/"
mkdir "$work"/{study,export}
python3 - "$frames" "$work" "$count" <<'PY'
import hashlib
import json
from pathlib import Path
import sys
source,stage=map(Path,sys.argv[1:3])
count=int(sys.argv[3])
files=sorted(source.glob('frame-*.json'))
if len(files)!=count:
    raise ValueError('Unexpected frame count')
digest=hashlib.sha256()
for i,path in enumerate(files):
    if path.is_symlink() or not path.is_file() or path.stat().st_size>4194304:
        raise ValueError('Invalid recording')
    data=path.read_bytes()
    digest.update(data)
    (stage/'study'/f'{i:03d}.snapshot').write_bytes(data)
expected=json.loads(Path('profile-results.json').read_text())['data_hash'] if count==162 else '2203d82edcc850439f4085ce2a8269eaa06cf74cd460c1519266871b202a7665'
if digest.hexdigest()!=expected:
    raise ValueError('Only the pinned public recording may be packaged')
project=stage/'project.godot'
project.write_text(project.read_text()+'\n[noema]\nmill_study=true\nframe_count='+str(count)+'\n')
presets=stage/'export_presets.cfg'
presets.write_text(presets.read_text().replace('include_filter=""','include_filter="study/*.snapshot"',1))
PY
cd "$work"
godot --headless --path . --export-release Web "$work/export/index.html" >"$root/build/study-export.log" 2>&1
cp "$root/watch-feed.js" export/
grep -q 'GODOT_THREADS_ENABLED = false' export/index.html
node -e "const b=require('fs').readFileSync('export/index.wasm');if(!WebAssembly.validate(b))throw Error('Invalid Wasm')"
godot --headless --main-pack "$work/export/index.pck" --quit-after 3 >"$root/build/study-boot.log" 2>&1
grep "WATCH_HISTORY frames=$count sequence=1" "$root/build/study-boot.log"
timeout 120 godot --headless --main-pack "$work/export/index.pck" -- --verify-history >"$root/build/study-replay.log" 2>&1
grep "WATCH_REWOUND frames=$count end=$end rooms=11 start=1 rooms=10" "$root/build/study-replay.log"
cd export
sha256sum index.* watch-feed.js >SHA256SUMS
python3 - <<'PY'
import zipfile,pathlib
with zipfile.ZipFile('../study.zip','w',zipfile.ZIP_DEFLATED) as out:
    for p in sorted(pathlib.Path('.').iterdir()):
        out.write(p)
PY
unzip -tq ../study.zip
cp ../study.zip "$root/../Noema-$title-web.zip"
sha256sum "$root/../Noema-$title-web.zip"
