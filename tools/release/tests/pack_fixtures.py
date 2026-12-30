"""Create tiny outer ZIP64 archives with nested ZIPs and unsafe name fixtures."""
import io
import random
import sys
import zipfile
from pathlib import Path

import test_folder

root = Path(sys.argv[1])
test_folder.check(root)
inner = io.BytesIO()
with zipfile.ZipFile(inner, 'w') as z:
    z.writestr('keep-closed', b'area')
(root / 'inner.zip').write_bytes(inner.getvalue())
zipfile.ZIP64_LIMIT = 1024
with zipfile.ZipFile(root / 'LOD-4K-Pack.zip', 'x') as z:
    z.writestr('mods/fixture.jar', random.Random(2).randbytes(2 << 20))
    z.writestr('Disc1-4K/area.zip', inner.getvalue())
    z.writestr('Discs2-4-4K/area.zip', inner.getvalue())
    z.writestr('ArenaHD/Sky/000.png', b'art')
for i, name in enumerate(('mods/../../escape', '/mods/escape', 'C:/escape', 'mods/..\\escape', 'mods/file:stream')):
    with zipfile.ZipFile(root / f'bad{i}.zip', 'x') as z:
        z.writestr('mods/first', b'x')
        z.writestr(name, b'y')
