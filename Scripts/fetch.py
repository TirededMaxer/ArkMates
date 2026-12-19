"""Fetch only the pinned Spine C++ 3.8 sources, without assets or examples."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import hashlib
import subprocess

revision = '8b4844bd4b193ba9e54487ed397a777993cbad56'
root = Path(__file__).resolve().parent.parent
dest = root / '.build' / 'runtime'

def fetch(line):
    expected, name = line.split()
    path = dest / name
    path.parent.mkdir(parents=True, exist_ok=True)
    def matches(data):
        return hashlib.sha1(f'blob {len(data)}\0'.encode() + data).hexdigest() == expected
    if path.is_file() and matches(path.read_bytes()):
        return
    for origin in ['https://raw.githubusercontent.com/EsotericSoftware/spine-runtimes/',
                   'https://cdn.jsdelivr.net/gh/EsotericSoftware/spine-runtimes@']:
        result = subprocess.run(['curl','-fsSL','--max-time','22','--retry','1',
                                 origin + revision + '/' + name], stdout=subprocess.PIPE)
        if result.returncode == 0 and matches(result.stdout):
            path.write_bytes(result.stdout)
            return
    raise RuntimeError(f'Could not fetch or verify {name}')

with ThreadPoolExecutor(10) as pool:
    list(pool.map(fetch, (root / 'Scripts/spine.lock').read_text().splitlines()))
