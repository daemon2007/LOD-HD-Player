"""Render the release's actual pack scripts for isolated Windows tests."""
from pathlib import Path
import sys
import test_folder

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import build_player_v034 as builder

output = Path(sys.argv[1])
test_folder.check(output)
output.mkdir(parents=True)
for name, data in builder.pack_files().items():
    (output / name).write_bytes(data)
for name in builder.previous.LAUNCHERS:
    (output / name).write_bytes((builder.TOOL / name).read_bytes())
