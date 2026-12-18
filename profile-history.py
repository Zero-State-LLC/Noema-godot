"""Interleave two local builds against the same trusted public recording."""
import hashlib
import json
from pathlib import Path
from statistics import median
import subprocess
import sys
from tempfile import TemporaryDirectory

root = Path(__file__).resolve().parent
files = sorted(Path(sys.argv[1]).resolve().glob('frame-*.json'))
if not 0 < len(files) <= 1024:
    raise ValueError('Expected a bounded public history')
baseline = '5ef0de3'
result = {'frames': len(files), 'baseline': baseline,
          'data_hash': hashlib.sha256(b''.join(f.read_bytes() for f in files)).hexdigest(),
          'engine': subprocess.check_output(['godot', '--version'], text=True).strip()}
runs = {'baseline': [], 'candidate': []}
with TemporaryDirectory() as temp:
    base = Path(temp)
    (base/'tests').mkdir()
    for file in [root/'project.godot', *root.glob('*.gd')]:
        (base/file.name).write_bytes(subprocess.check_output(['git','show',baseline+':'+file.name],cwd=root))
    script = 'tests/profile_history.gd'
    (base/script).write_bytes((root/script).read_bytes())
    for key in ('baseline','candidate','candidate','baseline'):
        path = base if key == 'baseline' else root
        output = subprocess.check_output(['godot','--headless','--path',path,'--script',script,'--',*files],
                                         text=True,stderr=subprocess.STDOUT,timeout=120)
        rows = [json.loads(s.removeprefix('WATCH_CPU ')) for s in output.splitlines() if s.startswith('WATCH_CPU ')]
        if len(rows)!=4 or 'ERROR:' in output:
            raise RuntimeError(output)
        runs[key].extend(rows[1:])
if len({r['fingerprint'] for rows in runs.values() for r in rows})!=1:
    raise ValueError('Scene and inspection output disagreed')
result['runs']=runs
result['median']={key:{metric:median(r[metric] for r in rows)
                       for metric in ('rebuilds','total_us','p50_us','p95_us')} for key,rows in runs.items()}
print(json.dumps(result,indent=2))
